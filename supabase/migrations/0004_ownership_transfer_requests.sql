begin;

create table public.ownership_transfer_requests (
    id uuid primary key default gen_random_uuid(),
    grid_id uuid not null references public.grids(id) on delete cascade,
    from_user_id uuid not null references public.profiles(id) on delete cascade,
    to_user_id uuid not null references public.profiles(id) on delete cascade,
    status text not null default 'pending' check (status in ('pending','accepted','declined','cancelled')),
    created_at timestamptz not null default now(),
    resolved_at timestamptz,
    check (from_user_id <> to_user_id)
);
create unique index ownership_transfer_requests_one_pending_per_grid
    on public.ownership_transfer_requests(grid_id) where status = 'pending';
create index ownership_transfer_requests_grid_id_idx on public.ownership_transfer_requests(grid_id);
create index ownership_transfer_requests_from_user_id_idx on public.ownership_transfer_requests(from_user_id);
create index ownership_transfer_requests_to_user_id_idx on public.ownership_transfer_requests(to_user_id);

alter table public.ownership_transfer_requests enable row level security;
revoke all on public.ownership_transfer_requests from public, anon, authenticated;
revoke execute on function public.transfer_grid_ownership(uuid, uuid) from public, anon, authenticated;

create or replace function public.leave_or_remove_membership(p_membership_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    m public.memberships;
begin
    perform 1 from public.grids g join public.memberships a on a.grid_id = g.id
        where a.id = p_membership_id and (a.user_id = u or g.owner_id = u) for update of g;
    if not found then raise exception 'forbidden'; end if;
    select * into m from public.memberships where id = p_membership_id for update;
    if not found or (m.user_id <> u and not private.is_grid_owner(m.grid_id)) then
        raise exception 'forbidden';
    end if;
    if m.status <> 'active' then return; end if;
    if m.role = 'owner' then raise exception 'owner_must_transfer_or_delete'; end if;

    insert into public.retained_counts as r(grid_id,weekly_index,count)
        select m.grid_id,s.weekly_index,count(*)::int from public.log_shares s
        where s.membership_id = m.id group by s.weekly_index
        on conflict (grid_id,weekly_index) do update set count = r.count + excluded.count;
    delete from public.log_shares where membership_id = m.id;
    delete from private.skipped_targets where membership_id = m.id;
    perform private.close_window(m.id);
    update public.memberships set status = case when m.user_id = u then 'left' else 'removed' end,
        ended_at = now() where id = m.id;
    update public.ownership_transfer_requests set status = 'cancelled', resolved_at = now()
        where grid_id = m.grid_id and status = 'pending' and (from_user_id = m.user_id or to_user_id = m.user_id);
    update public.grids set version = version + 1 where id = m.grid_id;
end;
$$;

create or replace function public.delete_my_account_data() returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    m public.memberships;
begin
    perform 1 from public.profiles where id = u for update;
    if not found then return; end if;
    perform 1 from public.friendships where u in (user_low_id,user_high_id) order by id for update;
    perform 1 from public.grids g join public.memberships a on a.grid_id = g.id
        where a.user_id = u and a.status = 'active' order by g.id for update of g;
    if exists (select from public.grids g join public.memberships a on a.grid_id = g.id
        where g.owner_id = u and a.user_id <> u and a.status = 'active') then
        raise exception 'owner_must_transfer_or_delete';
    end if;
    for m in select * from public.memberships where user_id = u and status = 'active' order by grid_id loop
        if m.role = 'owner' then
            perform public.delete_grid_as_sole_owner(m.grid_id);
        else
            perform public.leave_or_remove_membership(m.id);
        end if;
    end loop;
    delete from public.pee_logs where user_id = u;
    delete from public.friendships where u in (user_low_id,user_high_id);
    delete from public.grid_invites where u in (inviter_id,invitee_id);
    delete from public.celebrations where scope_key = 'personal:' || u::text;
    delete from public.ownership_transfer_requests where u in (from_user_id, to_user_id);
    delete from public.profiles where id = u;
end;
$$;

create function private.ownership_transfer_record(r public.ownership_transfer_requests) returns jsonb
language sql stable set search_path = '' as $$
    select jsonb_build_object(
        'id',r.id, 'grid_id',r.grid_id, 'grid_name',g.name,
        'from_user_id',r.from_user_id, 'from_username',p_from.username,
        'to_user_id',r.to_user_id, 'to_username',p_to.username, 'created_at',r.created_at)
    from public.grids g
    join public.profiles p_from on p_from.id = r.from_user_id
    join public.profiles p_to on p_to.id = r.to_user_id
    where g.id = r.grid_id
$$;
revoke execute on function private.ownership_transfer_record(public.ownership_transfer_requests)
    from public, anon, authenticated;

create function public.list_my_ownership_transfers() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    return (
        select coalesce(jsonb_agg(private.ownership_transfer_record(r) order by r.created_at desc, r.id asc), '[]'::jsonb)
        from public.ownership_transfer_requests r
        join public.grids g on g.id = r.grid_id and g.owner_id = r.from_user_id
        join public.memberships a on a.grid_id = r.grid_id and a.user_id = r.from_user_id and a.status = 'active'
        join public.memberships b on b.grid_id = r.grid_id and b.user_id = r.to_user_id and b.status = 'active'
        where r.status = 'pending' and u in (r.from_user_id, r.to_user_id)
    );
end;
$$;

create function public.request_grid_ownership_transfer(p_grid_id uuid, p_new_owner_user_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    r public.ownership_transfer_requests;
    member_count integer;
begin
    if p_new_owner_user_id is null or p_new_owner_user_id = u then raise exception 'forbidden'; end if;
    perform 1 from public.profiles where id in (u,p_new_owner_user_id) order by id for key share;
    perform 1 from public.grids where id = p_grid_id and owner_id = u for update;
    if not found then raise exception 'forbidden'; end if;
    perform 1 from public.memberships where grid_id = p_grid_id and status = 'active'
        and user_id in (u,p_new_owner_user_id) order by id for update;
    get diagnostics member_count = row_count;
    if member_count <> 2 then raise exception 'forbidden'; end if;

    update public.ownership_transfer_requests set status = 'cancelled', resolved_at = now()
        where grid_id = p_grid_id and status = 'pending';
    insert into public.ownership_transfer_requests(grid_id,from_user_id,to_user_id)
        values (p_grid_id,u,p_new_owner_user_id) returning * into r;
    return private.ownership_transfer_record(r);
end;
$$;

create function public.cancel_grid_ownership_transfer(p_transfer_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    r public.ownership_transfer_requests;
begin
    select * into r from public.ownership_transfer_requests where id = p_transfer_id and from_user_id = u;
    if not found then raise exception 'forbidden'; end if;
    perform 1 from public.grids where id = r.grid_id for update;
    select * into r from public.ownership_transfer_requests where id = p_transfer_id and from_user_id = u for update;
    if not found then raise exception 'forbidden'; end if;
    if r.status <> 'pending' then return; end if;
    update public.ownership_transfer_requests set status = 'cancelled', resolved_at = now() where id = r.id;
end;
$$;

create function public.respond_grid_ownership_transfer(p_transfer_id uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    r public.ownership_transfer_requests;
    g public.grids;
    member_count integer;
begin
    -- Discover immutable IDs without locking the request ahead of its grid.
    select * into r from public.ownership_transfer_requests where id = p_transfer_id and to_user_id = u;
    if not found or p_accept is null then raise exception 'forbidden'; end if;
    perform 1 from public.profiles where id in (r.from_user_id,u) order by id for key share;
    select * into g from public.grids where id = r.grid_id for update;
    if not found then raise exception 'forbidden'; end if;
    perform 1 from public.memberships where grid_id = g.id and status = 'active'
        and user_id in (r.from_user_id,u) order by id for update;
    get diagnostics member_count = row_count;
    select * into r from public.ownership_transfer_requests
        where id = p_transfer_id and grid_id = g.id and to_user_id = u and status = 'pending' for update;
    if not found then raise exception 'forbidden'; end if;

    if not p_accept then
        update public.ownership_transfer_requests set status = 'declined', resolved_at = now() where id = r.id;
        return;
    end if;
    if g.owner_id <> r.from_user_id or member_count <> 2 then raise exception 'forbidden'; end if;

    -- Demote first to preserve the unique active owner index.
    update public.memberships set role = 'member'
        where grid_id = g.id and user_id = r.from_user_id and status = 'active';
    update public.memberships set role = 'owner'
        where grid_id = g.id and user_id = u and status = 'active';
    update public.grids set owner_id = u, version = version + 1 where id = g.id;
    update public.grid_invites set status = 'cancelled', responded_at = now()
        where grid_id = g.id and status = 'pending';
    update public.ownership_transfer_requests set status = 'accepted', resolved_at = now() where id = r.id;
end;
$$;

revoke execute on function public.list_my_ownership_transfers() from public, anon, authenticated;
grant execute on function public.list_my_ownership_transfers() to authenticated;
revoke execute on function public.request_grid_ownership_transfer(uuid, uuid) from public, anon, authenticated;
grant execute on function public.request_grid_ownership_transfer(uuid, uuid) to authenticated;
revoke execute on function public.cancel_grid_ownership_transfer(uuid) from public, anon, authenticated;
grant execute on function public.cancel_grid_ownership_transfer(uuid) to authenticated;
revoke execute on function public.respond_grid_ownership_transfer(uuid, boolean) from public, anon, authenticated;
grant execute on function public.respond_grid_ownership_transfer(uuid, boolean) to authenticated;

commit;
