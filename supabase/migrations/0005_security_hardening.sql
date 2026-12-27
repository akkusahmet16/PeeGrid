begin;

create table private.cancelled_log_ids (
    log_id uuid not null,
    user_id uuid not null references public.profiles(id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (log_id, user_id)
);
create index cancelled_log_ids_user_idx on private.cancelled_log_ids(user_id);
alter table private.cancelled_log_ids enable row level security;
revoke all on private.cancelled_log_ids from public, anon, authenticated;

create or replace function private.caller() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
    u uuid := (select auth.uid());
begin
    if u is null or not exists (select 1 from auth.users where id = u) then
        raise exception 'unauthenticated' using errcode = '42501';
    end if;
    return u;
end;
$$;

create or replace function private.close_window(mid uuid) returns boolean
language plpgsql set search_path = '' as $$
begin
    update public.sharing_windows
        set ended_at = greatest(case when started_at < now() then now() else clock_timestamp() end,
                                started_at + interval '1 microsecond')
        where membership_id = mid and ended_at is null;
    return found;
end;
$$;

create or replace function public.delete_pee_log(p_log_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    existing public.pee_logs;
begin
    perform 1 from public.profiles where id = u for no key update;
    if not found or p_log_id is null then raise exception 'forbidden'; end if;
    select * into existing from public.pee_logs where id = p_log_id for update;
    if not found then
        -- The profile lock serializes this fence with the same user's delayed submit.
        insert into private.cancelled_log_ids(log_id, user_id) values (p_log_id, u) on conflict do nothing;
        return;
    end if;
    if existing.user_id <> u then raise exception 'forbidden'; end if;
    if existing.deleted_at_utc is not null then return; end if;
    perform 1 from public.grids g join public.log_shares s on s.grid_id = g.id
        where s.log_id = p_log_id order by g.id for update of g;
    update public.pee_logs set deleted_at_utc = now() where id = p_log_id;
    delete from private.skipped_targets where log_id = p_log_id;
    with removed as (delete from public.log_shares where log_id = p_log_id returning grid_id)
    update public.grids set version = version + 1 where id in (select grid_id from removed);
end;
$$;

create or replace function public.submit_pee_log(
    p_log_id uuid, p_occurred_at_utc timestamptz,
    p_local_year int, p_local_month int, p_local_day int, p_local_weekday int,
    p_local_hour int, p_local_minute int, p_time_zone_identifier text,
    p_utc_offset_seconds int, p_is_manual boolean, p_target_membership_ids uuid[] default '{}'
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    v_expected_local timestamp;
    v_utc_minute_epoch bigint;
    v_weekly_index int;
    existing public.pee_logs;
    duplicate_id uuid;
    retry boolean;
    mid uuid;
    m public.memberships;
    outcome text;
    opened boolean;
    outcomes jsonb := '[]';
    personal_scope text := 'personal:' || u::text;
begin
    if p_log_id is null or p_is_manual is null or p_occurred_at_utc is null or not isfinite(p_occurred_at_utc) then
        raise exception 'invalid_timestamp';
    end if;
    if p_occurred_at_utc > now() then raise exception 'future_timestamp'; end if;
    if coalesce(array_length(p_target_membership_ids, 1), 0) > 100 or cardinality(p_target_membership_ids) > 100 then
        raise exception 'too_many_targets';
    end if;
    v_utc_minute_epoch := floor(extract(epoch from p_occurred_at_utc) / 60.0)::bigint;
    perform 1 from public.profiles where id = u for no key update;
    if not found then raise exception 'forbidden'; end if;
    if exists (select from private.cancelled_log_ids where log_id = p_log_id and user_id = u) then
        raise exception 'log_id_deleted';
    end if;
    select * into existing from public.pee_logs where id = p_log_id for update;
    retry := found;
    if retry then
        if existing.user_id <> u then raise exception 'forbidden'; end if;
        if existing.deleted_at_utc is not null then raise exception 'log_id_deleted'; end if;
    else
        if (p_local_year between 1900 and 2100 and p_local_month between 1 and 12 and p_local_day between 1 and 31
            and p_local_weekday between 0 and 6 and p_local_hour between 0 and 23
            and p_local_minute between 0 and 59
            and char_length(p_time_zone_identifier) between 1 and 64
            and p_time_zone_identifier !~ '[[:cntrl:]]'
            and p_utc_offset_seconds between -50400 and 50400) is not true then
            raise exception 'invalid_local_components';
        end if;
        begin
            perform make_date(p_local_year, p_local_month, p_local_day);
            v_expected_local := (p_occurred_at_utc at time zone 'UTC') + make_interval(secs => p_utc_offset_seconds);
        exception when datetime_field_overflow then
            raise exception 'invalid_local_components';
        end;
        if extract(year from v_expected_local) <> p_local_year
            or extract(month from v_expected_local) <> p_local_month
            or extract(day from v_expected_local) <> p_local_day
            or extract(isodow from v_expected_local)::int - 1 <> p_local_weekday
            or extract(hour from v_expected_local) <> p_local_hour
            or extract(minute from v_expected_local) <> p_local_minute then
            raise exception 'invalid_local_components';
        end if;
        select id into duplicate_id from public.pee_logs where user_id = u
            and utc_minute_epoch = v_utc_minute_epoch and deleted_at_utc is null for update;
        if found then
            return jsonb_build_object('log_id',p_log_id,'personal_recorded',false,
                'duplicate_of_existing_log_id',duplicate_id,'target_outcomes','[]'::jsonb);
        end if;
        insert into public.pee_logs(id,user_id,occurred_at_utc,utc_minute_epoch,
            local_year,local_month,local_day,local_weekday,local_hour,local_minute,
            time_zone_identifier,utc_offset_seconds,is_manual)
        values (p_log_id,u,p_occurred_at_utc,v_utc_minute_epoch,
            p_local_year,p_local_month,p_local_day,p_local_weekday,p_local_hour,p_local_minute,
            p_time_zone_identifier,p_utc_offset_seconds,p_is_manual)
        on conflict (id) do nothing;
        -- Only another account can have raced our profile lock for this UUID.
        if not found then raise exception 'forbidden'; end if;
        v_weekly_index := p_local_weekday * 1440 + p_local_hour * 60 + p_local_minute;
        if not exists (select from public.celebrations where scope_key = personal_scope and code = 'a02') then
            perform private.celebrate(personal_scope,
                count(distinct local_hour * 60 + local_minute),
                count(distinct local_weekday * 1440 + local_hour * 60 + local_minute))
            from public.pee_logs where user_id = u and deleted_at_utc is null;
        end if;
    end if;

    -- Replay surviving outcomes even if a retry changes or omits its targets.
    -- Ended memberships have no receipts, and can never be reattached.
    if retry then
        select coalesce(p_target_membership_ids,'{}') || array(
            select membership_id from public.log_shares where log_id = p_log_id
            union select membership_id from private.skipped_targets where log_id = p_log_id
            order by 1)
        into p_target_membership_ids;
    end if;
    perform 1 from public.grids g join public.memberships a on a.grid_id = g.id
        where a.user_id = u and a.status = 'active' and a.id = any(p_target_membership_ids)
        order by g.id for update of g;
    for mid in
        select t.id from unnest(p_target_membership_ids) with ordinality t(id,pos)
        where t.id is not null group by t.id order by min(t.pos)
    loop
        opened := false;
        select * into m from public.memberships where id = mid and user_id = u for update;
        if not found or m.status <> 'active' then
            outcome := 'skipped_inactive_membership';
        elsif retry then
            if exists (select from public.log_shares where log_id = p_log_id and membership_id = mid) then
                outcome := 'already_shared';
            else
                select status into outcome from private.skipped_targets
                    where log_id = p_log_id and membership_id = mid;
                if not found then continue; end if; -- a new target on a replay
            end if;
        elsif not exists (select from public.sharing_windows where membership_id = mid and ended_at is null) then
            outcome := 'skipped_sharing_disabled';
        elsif not exists (select from public.sharing_windows where membership_id = mid
            and started_at <= p_occurred_at_utc and (ended_at is null or p_occurred_at_utc < ended_at)) then
            outcome := 'skipped_outside_sharing_window';
        else
            opened := not exists (select from public.log_shares
                                  where grid_id = m.grid_id and weekly_index = v_weekly_index)
                  and not exists (select from public.retained_counts
                                  where grid_id = m.grid_id and weekly_index = v_weekly_index);
            insert into public.log_shares(log_id,grid_id,membership_id,user_id,weekly_index)
                values (p_log_id,m.grid_id,mid,u,v_weekly_index)
                on conflict (log_id,grid_id) do nothing;
            if found then
                outcome := 'shared';
                update public.grids set version = version + 1 where id = m.grid_id;
            else
                outcome := 'already_shared';
                opened := false;
            end if;
        end if;
        if not retry and outcome in ('skipped_sharing_disabled','skipped_outside_sharing_window') then
            insert into private.skipped_targets(log_id,membership_id,status) values (p_log_id,mid,outcome);
        end if;
        -- Swift's gridID is nonoptional. Never disclose a foreign grid ID.
        outcomes := outcomes || jsonb_build_object('membership_id',mid,
            'grid_id',coalesce(m.grid_id,'00000000-0000-0000-0000-000000000000'::uuid),
            'status',outcome,'opened_new_weekly_cell',opened);
    end loop;
    return jsonb_build_object('log_id',p_log_id,'personal_recorded',true,
        'duplicate_of_existing_log_id',null,'target_outcomes',outcomes);
end;
$$;

create or replace function public.create_grid(p_name text,p_invitee_ids uuid[] default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    gid uuid;
    peer uuid;
begin
    if p_name ~ '[[:cntrl:]]' then raise exception 'invalid_grid_name'; end if;
    if coalesce(array_length(p_invitee_ids, 1), 0) > 50 or cardinality(p_invitee_ids) > 50 then
        raise exception 'too_many_invitees';
    end if;
    p_name := btrim(p_name, E' \t\n\r\f');
    if p_name is null or char_length(p_name) not between 1 and 40 then
        raise exception 'invalid_grid_name';
    end if;
    insert into public.grids(name,owner_id) values (p_name,u) returning id into gid;
    perform private.join_grid(gid,u,'owner');
    for peer in select distinct v from unnest(p_invitee_ids) v order by v loop
        perform public.invite_friend_to_grid(gid,peer);
    end loop;
    return private.grid_summary(gid);
end;
$$;

create or replace function public.block_user(p_user_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    if p_user_id is null or p_user_id = u then raise exception 'forbidden'; end if;
    -- Serialize with transfers' profile locks even if there is no friendship row to lock.
    perform 1 from public.profiles where id in (u,p_user_id) order by id for update;
    if not exists (select from public.profiles where id = p_user_id) then raise exception 'forbidden'; end if;
    insert into public.friendships as f(user_low_id,user_high_id,requester_id,status,blocked_by_id)
        values (least(u,p_user_id),greatest(u,p_user_id),u,'blocked',u)
        on conflict (user_low_id,user_high_id) do update
        set status = 'blocked', blocked_by_id = u, updated_at = now()
        where f.blocked_by_id is null or f.blocked_by_id = u;
    if not found then raise exception 'forbidden'; end if;
    perform private.cancel_pair_invites(u,p_user_id);
    update public.ownership_transfer_requests set status = 'cancelled', resolved_at = now()
        where status = 'pending' and ((from_user_id = u and to_user_id = p_user_id)
            or (from_user_id = p_user_id and to_user_id = u));
end;
$$;

create or replace function public.request_grid_ownership_transfer(p_grid_id uuid, p_new_owner_user_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    r public.ownership_transfer_requests;
    member_count integer;
begin
    if p_new_owner_user_id is null or p_new_owner_user_id = u then raise exception 'forbidden'; end if;
    perform 1 from public.profiles where id in (u,p_new_owner_user_id) order by id for key share;
    perform 1 from public.friendships where user_low_id = least(u,p_new_owner_user_id)
        and user_high_id = greatest(u,p_new_owner_user_id) and status = 'blocked' for share;
    if found then raise exception 'forbidden'; end if;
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

create or replace function public.respond_grid_ownership_transfer(p_transfer_id uuid, p_accept boolean) returns void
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
    if p_accept then
        perform 1 from public.friendships where user_low_id = least(r.from_user_id,u)
            and user_high_id = greatest(r.from_user_id,u) and status = 'blocked' for share;
        if found then raise exception 'forbidden'; end if;
    end if;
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

create or replace function public.list_my_ownership_transfers() returns jsonb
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
          and not exists (select from public.friendships f where f.status = 'blocked'
              and f.user_low_id = least(r.from_user_id,r.to_user_id)
              and f.user_high_id = greatest(r.from_user_id,r.to_user_id))
    );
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
    delete from private.cancelled_log_ids where user_id = u;
    delete from public.pee_logs where user_id = u;
    delete from public.friendships where u in (user_low_id,user_high_id);
    delete from public.grid_invites where u in (inviter_id,invitee_id);
    delete from public.celebrations where scope_key = 'personal:' || u::text;
    delete from public.ownership_transfer_requests where u in (from_user_id, to_user_id);
    delete from public.profiles where id = u;
end;
$$;

revoke execute on function private.caller() from public, anon, authenticated;
revoke execute on function public.block_user(uuid) from public, anon, authenticated;
grant execute on function public.block_user(uuid) to authenticated;
revoke execute on function public.create_grid(text, uuid[]) from public, anon, authenticated;
grant execute on function public.create_grid(text, uuid[]) to authenticated;
revoke execute on function private.close_window(uuid) from public, anon, authenticated;
revoke execute on function public.submit_pee_log(uuid, timestamptz, int, int, int, int, int, int, text, int, boolean, uuid[]) from public, anon, authenticated;
grant execute on function public.submit_pee_log(uuid, timestamptz, int, int, int, int, int, int, text, int, boolean, uuid[]) to authenticated;
revoke execute on function public.delete_pee_log(uuid) from public, anon, authenticated;
grant execute on function public.delete_pee_log(uuid) to authenticated;
revoke execute on function public.delete_my_account_data() from public, anon, authenticated;
grant execute on function public.delete_my_account_data() to authenticated;
revoke execute on function public.list_my_ownership_transfers() from public, anon, authenticated;
grant execute on function public.list_my_ownership_transfers() to authenticated;
revoke execute on function public.request_grid_ownership_transfer(uuid, uuid) from public, anon, authenticated;
grant execute on function public.request_grid_ownership_transfer(uuid, uuid) to authenticated;
revoke execute on function public.respond_grid_ownership_transfer(uuid, boolean) from public, anon, authenticated;
grant execute on function public.respond_grid_ownership_transfer(uuid, boolean) to authenticated;
revoke execute on function public.transfer_grid_ownership(uuid, uuid) from public, anon, authenticated;

commit;
