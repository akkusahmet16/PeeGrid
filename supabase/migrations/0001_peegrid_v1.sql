-- PeeGrid v1. Run as the migration owner (which owns the tables and RPCs).
-- Keep private outside PostgREST's exposed schemas.
begin;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
create schema if not exists extensions;
create extension if not exists btree_gist with schema extensions;

create table public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    username text not null unique check (username collate "C" ~ '^[a-z0-9_]{3,24}$'),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table public.friendships (
    id uuid primary key default gen_random_uuid(),
    user_low_id uuid not null references public.profiles on delete cascade,
    user_high_id uuid not null references public.profiles on delete cascade,
    requester_id uuid not null references public.profiles on delete cascade,
    status text not null check (status in ('pending','accepted','blocked')),
    blocked_by_id uuid references public.profiles on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (user_low_id, user_high_id),
    check (user_low_id < user_high_id),
    check (requester_id in (user_low_id, user_high_id)),
    check (blocked_by_id in (user_low_id, user_high_id)),
    check ((status = 'blocked') = (blocked_by_id is not null))
);
create index friendships_high on public.friendships(user_high_id);
create index friendships_requester on public.friendships(requester_id);
create index friendships_blocker on public.friendships(blocked_by_id);

create table public.grids (
    id uuid primary key default gen_random_uuid(),
    name text not null check (char_length(trim(name)) between 1 and 40),
    owner_id uuid not null references public.profiles on delete restrict,
    version bigint not null default 1 check (version >= 1),
    created_at timestamptz not null default now()
);
create index grids_owner on public.grids(owner_id);

create table public.memberships (
    id uuid primary key default gen_random_uuid(),
    grid_id uuid not null references public.grids on delete cascade,
    user_id uuid not null references public.profiles on delete cascade,
    role text not null check (role in ('owner','member')),
    status text not null check (status in ('active','left','removed')),
    joined_at timestamptz not null default now(),
    ended_at timestamptz,
    check ((status = 'active') = (ended_at is null)),
    unique (id, grid_id, user_id)
);
create index memberships_grid on public.memberships(grid_id);
create index memberships_user on public.memberships(user_id, status, grid_id);
create unique index memberships_active on public.memberships(grid_id, user_id) where status = 'active';
create unique index memberships_owner on public.memberships(grid_id) where status = 'active' and role = 'owner';

create table public.grid_invites (
    id uuid primary key default gen_random_uuid(),
    grid_id uuid not null references public.grids on delete cascade,
    inviter_id uuid not null references public.profiles on delete cascade,
    invitee_id uuid not null references public.profiles on delete cascade,
    status text not null check (status in ('pending','accepted','declined','cancelled')),
    created_at timestamptz not null default now(),
    responded_at timestamptz,
    check (inviter_id <> invitee_id)
);
create index invites_grid on public.grid_invites(grid_id);
create index invites_inviter on public.grid_invites(inviter_id);
create index invites_invitee on public.grid_invites(invitee_id);
create unique index invites_pending on public.grid_invites(grid_id, invitee_id) where status = 'pending';

create table public.sharing_windows (
    id uuid primary key default gen_random_uuid(),
    membership_id uuid not null references public.memberships on delete cascade,
    started_at timestamptz not null,
    ended_at timestamptz,
    check (ended_at is null or ended_at > started_at),
    exclude using gist (membership_id with =, tstzrange(started_at, ended_at, '[)') with &&)
);
create index windows_membership on public.sharing_windows(membership_id, started_at);
create unique index windows_open on public.sharing_windows(membership_id) where ended_at is null;

create table public.pee_logs (
    id uuid primary key,
    user_id uuid not null references public.profiles on delete cascade,
    occurred_at_utc timestamptz not null,
    utc_minute_epoch bigint not null,
    local_year int not null,
    local_month int not null check (local_month between 1 and 12),
    local_day int not null check (local_day between 1 and 31),
    local_weekday int not null check (local_weekday between 0 and 6),
    local_hour int not null check (local_hour between 0 and 23),
    local_minute int not null check (local_minute between 0 and 59),
    time_zone_identifier text not null,
    utc_offset_seconds int not null,
    is_manual boolean not null default false,
    deleted_at_utc timestamptz,
    created_at timestamptz not null default now(),
    unique (id, user_id)
);
create index logs_user on public.pee_logs(user_id);
create unique index logs_active_minute on public.pee_logs(user_id, utc_minute_epoch)
    where deleted_at_utc is null;
create index logs_active_local on public.pee_logs(user_id, local_weekday, local_hour, local_minute)
    where deleted_at_utc is null;

create table public.log_shares (
    id uuid primary key default gen_random_uuid(),
    log_id uuid not null references public.pee_logs on delete cascade,
    grid_id uuid not null references public.grids on delete cascade,
    membership_id uuid not null references public.memberships on delete cascade,
    user_id uuid not null references public.profiles on delete cascade,
    weekly_index int not null check (weekly_index between 0 and 10079),
    created_at timestamptz not null default now(),
    unique (log_id, grid_id),
    foreign key (log_id, user_id) references public.pee_logs(id, user_id) on delete cascade,
    foreign key (membership_id, grid_id, user_id)
        references public.memberships(id, grid_id, user_id) on delete cascade
);
create index shares_grid_cell on public.log_shares(grid_id, weekly_index);
create index shares_membership on public.log_shares(membership_id);
create index shares_user on public.log_shares(user_id);

create table public.retained_counts (
    grid_id uuid not null references public.grids on delete cascade,
    weekly_index int not null check (weekly_index between 0 and 10079),
    count int not null check (count > 0),
    primary key (grid_id, weekly_index)
);

create table public.celebrations (
    scope_key text not null,
    code text not null check (code in ('a01','a02')),
    first_completed_at timestamptz not null default now(),
    primary key (scope_key, code)
);

-- Only skipped targets need extra retry state. Never record foreign IDs or
-- duplicate successful shares here. Erase before ending a membership.
create table private.skipped_targets (
    log_id uuid not null references public.pee_logs on delete cascade,
    membership_id uuid not null references public.memberships on delete cascade,
    status text not null check (status in ('skipped_sharing_disabled','skipped_outside_sharing_window')),
    primary key (log_id, membership_id)
);
create index skipped_membership on private.skipped_targets(membership_id);
alter table private.skipped_targets enable row level security;
revoke all on private.skipped_targets from public, anon, authenticated;

alter table public.profiles enable row level security;
alter table public.friendships enable row level security;
alter table public.grids enable row level security;
alter table public.memberships enable row level security;
alter table public.grid_invites enable row level security;
alter table public.sharing_windows enable row level security;
alter table public.pee_logs enable row level security;
alter table public.log_shares enable row level security;
alter table public.retained_counts enable row level security;
alter table public.celebrations enable row level security;

-- RPC-only writes, including profile changes. No direct group activity reads.
revoke all on public.profiles, public.friendships, public.grids, public.memberships,
    public.grid_invites, public.sharing_windows, public.pee_logs, public.log_shares,
    public.retained_counts, public.celebrations from public, anon, authenticated;
grant usage on schema public to authenticated;
grant select on public.profiles, public.memberships, public.pee_logs, public.retained_counts to authenticated;
create policy own_profile on public.profiles for select to authenticated
    using (id = (select auth.uid()));
create policy own_memberships on public.memberships for select to authenticated
    using (user_id = (select auth.uid()) and status = 'active');
create policy personal_logs on public.pee_logs for select to authenticated
    using (user_id = (select auth.uid()));
-- Policies run as the reader, who intentionally lacks EXECUTE on private helpers.
create policy active_member_totals on public.retained_counts for select to authenticated
    using (grid_id in (select m.grid_id from public.memberships m
                       where m.user_id = (select auth.uid()) and m.status = 'active'));

create function private.is_active_grid_member(p_grid_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
    select (select auth.uid()) is not null and exists (
        select from public.memberships where grid_id = p_grid_id
            and user_id = (select auth.uid()) and status = 'active')
$$;
revoke execute on function private.is_active_grid_member(uuid) from public, anon, authenticated;

create function private.is_grid_owner(p_grid_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
    select (select auth.uid()) is not null and exists (
        select from public.grids where id = p_grid_id and owner_id = (select auth.uid()))
$$;
revoke execute on function private.is_grid_owner(uuid) from public, anon, authenticated;

create function private.caller() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
    u uuid := (select auth.uid());
begin
    if u is null then raise exception 'unauthenticated' using errcode = '42501'; end if;
    return u;
end;
$$;

create function public.upsert_my_profile(p_username text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    n text := lower(trim(p_username) collate "C");
begin
    if n is null or n collate "C" !~ '^[a-z0-9_]{3,24}$' then raise exception 'invalid_username'; end if;
    insert into public.profiles(id, username) values (u, n)
        on conflict (id) do update set username = excluded.username, updated_at = now();
    return jsonb_build_object('id', u, 'username', n);
exception when unique_violation then raise exception 'username_taken';
end;
$$;

create function public.lookup_profile_by_username(p_username text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    return (select jsonb_build_object('id', p.id, 'username', p.username)
        from public.profiles p where p.username = lower(trim(p_username) collate "C")
        and not exists (select from public.friendships f
            where f.user_low_id = least(p.id,u) and f.user_high_id = greatest(p.id,u)
              and f.blocked_by_id = p.id));
end;
$$;

create function private.friend_record(f public.friendships, u uuid) returns jsonb
language sql stable set search_path = '' as $$
    select jsonb_build_object(
        'id', f.id, 'peer_user_id', p.id, 'peer_username', p.username,
        'status', case when f.status = 'accepted' then 'accepted'
                       when f.status = 'blocked' then 'blocked_by_me'
                       when f.requester_id = u then 'pending_outgoing' else 'pending_incoming' end,
        'shared_grid_ids', array(select a.grid_id from public.memberships a
            join public.memberships b using (grid_id)
            where a.user_id = u and b.user_id = p.id and a.status = 'active' and b.status = 'active'
            order by a.grid_id))
    from public.profiles p where p.id = case when u = f.user_low_id then f.user_high_id else f.user_low_id end
$$;

create function public.list_my_friendships() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    return (select coalesce(jsonb_agg(private.friend_record(f,u) order by f.id), '[]')
        from public.friendships f where u in (f.user_low_id, f.user_high_id)
        and (f.blocked_by_id is null or f.blocked_by_id = u));
end;
$$;

create function public.send_friend_request(p_username text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    peer uuid := (public.lookup_profile_by_username(p_username)->>'id')::uuid;
    f public.friendships;
begin
    if peer is null then raise exception 'not_found'; end if;
    if peer = u then raise exception 'forbidden'; end if;
    perform 1 from public.profiles where id in (u,peer) order by id for key share;
    insert into public.friendships(user_low_id,user_high_id,requester_id,status)
        values (least(u,peer),greatest(u,peer),u,'pending')
        on conflict (user_low_id,user_high_id) do nothing returning * into f;
    if not found then
        select * into f from public.friendships where user_low_id = least(u,peer)
            and user_high_id = greatest(u,peer) for update;
        if not found or f.status = 'blocked' then raise exception 'forbidden'; end if;
    end if;
    return private.friend_record(f,u);
end;
$$;

create function public.respond_friend_request(p_friendship_id uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    perform 1 from public.friendships where id = p_friendship_id and status = 'pending'
        and u in (user_low_id,user_high_id) and requester_id <> u for update;
    if not found or p_accept is null then raise exception 'forbidden'; end if;
    if p_accept then
        update public.friendships set status = 'accepted', updated_at = now() where id = p_friendship_id;
    else
        delete from public.friendships where id = p_friendship_id;
    end if;
end;
$$;

create function private.cancel_pair_invites(a uuid, b uuid) returns void
language sql set search_path = '' as $$
    update public.grid_invites set status = 'cancelled', responded_at = now()
    where status = 'pending' and ((inviter_id = a and invitee_id = b) or (inviter_id = b and invitee_id = a))
$$;

create function public.remove_friend(p_friendship_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    f public.friendships;
begin
    delete from public.friendships where id = p_friendship_id
        and u in (user_low_id,user_high_id) and status <> 'blocked' returning * into f;
    if not found then raise exception 'forbidden'; end if;
    perform private.cancel_pair_invites(f.user_low_id, f.user_high_id);
end;
$$;

create function public.block_user(p_user_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    if p_user_id is null or p_user_id = u then raise exception 'forbidden'; end if;
    perform 1 from public.profiles where id in (u,p_user_id) order by id for key share;
    if not exists (select from public.profiles where id = p_user_id) then raise exception 'forbidden'; end if;
    insert into public.friendships as f(user_low_id,user_high_id,requester_id,status,blocked_by_id)
        values (least(u,p_user_id),greatest(u,p_user_id),u,'blocked',u)
        on conflict (user_low_id,user_high_id) do update
        set status = 'blocked', blocked_by_id = u, updated_at = now()
        where f.blocked_by_id is null or f.blocked_by_id = u;
    if not found then raise exception 'forbidden'; end if;
    perform private.cancel_pair_invites(u,p_user_id);
end;
$$;

create function public.unblock_user(p_user_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    delete from public.friendships where user_low_id = least(u,p_user_id)
        and user_high_id = greatest(u,p_user_id) and blocked_by_id = u;
    if not found then raise exception 'forbidden'; end if;
end;
$$;

-- The unique set of occupied weekly cells drives both progress counters.
create function private.grid_summary(gid uuid) returns jsonb
language sql stable set search_path = '' as $$
    with cells as (
        select weekly_index from public.log_shares where grid_id = gid
        union
        select weekly_index from public.retained_counts where grid_id = gid
    ), totals as (
        select count(distinct weekly_index % 1440) as daily, count(*) as weekly from cells
    )
    select jsonb_build_object(
        'id',g.id, 'name',g.name, 'owner_id',g.owner_id, 'version',g.version,
        'my_membership_id',m.id, 'my_role',m.role,
        'is_sharing_enabled',exists (select from public.sharing_windows
                                      where membership_id = m.id and ended_at is null),
        'member_count',(select count(*) from public.memberships where grid_id = gid and status = 'active'),
        'daily_filled_count',daily, 'weekly_filled_count',weekly,
        'daily_progress_percent',round(100.0 * daily / 1440, 2),
        'weekly_progress_percent',round(100.0 * weekly / 10080, 2))
    from public.grids g join public.memberships m on m.grid_id = g.id cross join totals
    where g.id = gid and m.user_id = (select auth.uid()) and m.status = 'active'
$$;

create function public.list_my_grids() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    return (select coalesce(jsonb_agg(private.grid_summary(g.id) order by g.name,g.id),'[]')
        from public.memberships m join public.grids g on g.id = m.grid_id
        where m.user_id = u and m.status = 'active');
end;
$$;

create function private.invite_record(i public.grid_invites) returns jsonb
language sql stable set search_path = '' as $$
    select jsonb_build_object(
        'id',i.id, 'grid_id',i.grid_id, 'grid_name',g.name, 'inviter_username',p.username,
        'created_at',i.created_at, 'member_usernames',array(
            select a.username from public.memberships m join public.profiles a on a.id = m.user_id
            where m.grid_id = i.grid_id and m.status = 'active' order by a.username))
    from public.grids g join public.profiles p on p.id = i.inviter_id where g.id = i.grid_id
$$;

create function public.list_my_invites() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    return (select coalesce(jsonb_agg(private.invite_record(i) order by i.created_at,i.id),'[]')
        from public.grid_invites i where i.invitee_id = u and i.status = 'pending');
end;
$$;

-- Serialize invitations and responses against blocking and friend removal.
create function private.require_friends(a uuid,b uuid) returns void
language plpgsql set search_path = '' as $$
begin
    perform 1 from public.friendships where user_low_id = least(a,b)
        and user_high_id = greatest(a,b) and status = 'accepted' for share;
    if not found then raise exception 'forbidden'; end if;
end;
$$;

create function public.invite_friend_to_grid(p_grid_id uuid,p_invitee_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    i public.grid_invites;
begin
    perform 1 from public.profiles where id in (u,p_invitee_id) order by id for key share;
    perform private.require_friends(u,p_invitee_id);
    perform 1 from public.grids where id = p_grid_id and owner_id = u for update;
    if not found then raise exception 'forbidden'; end if;
    if exists (select from public.memberships where grid_id = p_grid_id and user_id = p_invitee_id
               and status = 'active') then raise exception 'already_member_or_invited'; end if;
    insert into public.grid_invites(grid_id,inviter_id,invitee_id,status)
        values (p_grid_id,u,p_invitee_id,'pending') on conflict do nothing returning * into i;
    if not found then raise exception 'already_member_or_invited'; end if;
    return private.invite_record(i);
end;
$$;

create function private.join_grid(gid uuid,u uuid,member_role text) returns void
language plpgsql set search_path = '' as $$
declare
    mid uuid;
begin
    insert into public.memberships(grid_id,user_id,role,status)
        values (gid,u,member_role,'active') returning id into mid;
    insert into public.sharing_windows(membership_id,started_at) values (mid,now());
end;
$$;

create function public.create_grid(p_name text,p_invitee_ids uuid[] default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    gid uuid;
    peer uuid;
begin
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

create function public.respond_grid_invite(p_invite_id uuid,p_accept boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    i public.grid_invites;
begin
    select * into i from public.grid_invites where id = p_invite_id and invitee_id = u and status = 'pending';
    if not found or p_accept is null then raise exception 'forbidden'; end if;
    perform 1 from public.profiles where id = u for key share;
    perform private.require_friends(u,i.inviter_id);
    perform 1 from public.grids where id = i.grid_id and owner_id = i.inviter_id for update;
    if not found then raise exception 'forbidden'; end if;
    perform 1 from public.grid_invites where id = i.id and status = 'pending' for update;
    if not found then raise exception 'forbidden'; end if;
    update public.grid_invites set status = case when p_accept then 'accepted' else 'declined' end,
        responded_at = now() where id = i.id;
    if not p_accept then return null; end if;
    perform private.join_grid(i.grid_id,u,'member');
    update public.grids set version = version + 1 where id = i.grid_id;
    return private.grid_summary(i.grid_id);
end;
$$;

-- The membership is locked by the caller. A window opened and closed
-- at the same transaction timestamp represents the empty set.
create function private.close_window(mid uuid) returns boolean
language plpgsql set search_path = '' as $$
begin
    delete from public.sharing_windows where membership_id = mid and ended_at is null and started_at = now();
    if found then return true; end if;
    update public.sharing_windows
        set ended_at = case when started_at < now() then now() else clock_timestamp() end
        where membership_id = mid and ended_at is null;
    return found;
end;
$$;

create function public.set_sharing_enabled(p_membership_id uuid,p_enabled boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    gid uuid;
begin
    select g.id into gid from public.grids g join public.memberships m on m.grid_id = g.id
        where m.id = p_membership_id and m.user_id = u and m.status = 'active' for update of g;
    perform 1 from public.memberships where id = p_membership_id and grid_id = gid
        and status = 'active' for update;
    if not found or p_enabled is null then raise exception 'forbidden'; end if;
    if p_enabled then
        if exists (select from public.sharing_windows where membership_id = p_membership_id
                   and ended_at is null) then return; end if;
        insert into public.sharing_windows(membership_id,started_at)
            select p_membership_id,greatest(now(),max(ended_at)) from public.sharing_windows
            where membership_id = p_membership_id;
    elsif not private.close_window(p_membership_id) then
        return;
    end if;
    update public.grids set version = version + 1 where id = gid;
end;
$$;

create function public.leave_or_remove_membership(p_membership_id uuid) returns void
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
    update public.grids set version = version + 1 where id = m.grid_id;
end;
$$;

create function public.transfer_grid_ownership(p_grid_id uuid,p_new_owner_user_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    perform 1 from public.profiles where id = p_new_owner_user_id for key share;
    perform 1 from public.grids where id = p_grid_id and owner_id = u for update;
    if not found or u = p_new_owner_user_id then raise exception 'forbidden'; end if;
    perform 1 from public.memberships where grid_id = p_grid_id and user_id = p_new_owner_user_id
        and status = 'active' for update;
    if not found then raise exception 'forbidden'; end if;
    update public.memberships set role = 'member' where grid_id = p_grid_id and status = 'active' and user_id = u;
    update public.memberships set role = 'owner' where grid_id = p_grid_id and status = 'active'
        and user_id = p_new_owner_user_id;
    update public.grids set owner_id = p_new_owner_user_id, version = version + 1 where id = p_grid_id;
    update public.grid_invites set status = 'cancelled', responded_at = now()
        where grid_id = p_grid_id and status = 'pending';
end;
$$;

create function public.delete_grid_as_sole_owner(p_grid_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
begin
    perform 1 from public.grids where id = p_grid_id and owner_id = u for update;
    if not found then raise exception 'forbidden'; end if;
    if (select count(*) from public.memberships where grid_id = p_grid_id and status = 'active') <> 1
        then raise exception 'owner_must_transfer_or_delete'; end if;
    delete from public.celebrations where scope_key = 'grid:' || p_grid_id::text;
    delete from public.grids where id = p_grid_id;
end;
$$;

create function private.celebrate(scope text,daily bigint,weekly bigint) returns void
language sql set search_path = '' as $$
    insert into public.celebrations(scope_key,code)
        select scope,'a01' where daily = 1440
        union all select scope,'a02' where weekly = 10080
        on conflict do nothing
$$;

create function public.get_grid_snapshot(p_grid_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    summary jsonb;
    flags jsonb;
    scope text := 'grid:' || p_grid_id::text;
begin
    if not private.is_active_grid_member(p_grid_id) then raise exception 'forbidden'; end if;
    -- Keep summary, sparse counts and first-completion writes on the same version.
    perform 1 from public.grids where id = p_grid_id for share;
    summary := private.grid_summary(p_grid_id);
    if summary is null then raise exception 'forbidden'; end if;
    perform private.celebrate(scope,(summary->>'daily_filled_count')::int,(summary->>'weekly_filled_count')::int);
    flags := jsonb_build_object(
        'has_celebrated_a01',exists (select from public.celebrations where scope_key = scope and code = 'a01'),
        'has_celebrated_a02',exists (select from public.celebrations where scope_key = scope and code = 'a02'));
    return flags || jsonb_build_object(
        'summary',summary,
        'members',(select jsonb_agg(jsonb_build_object('membership_id',m.id,'user_id',m.user_id,
            'username',p.username,'role',m.role,'joined_at',m.joined_at) order by p.username)
            from public.memberships m join public.profiles p on p.id = m.user_id
            where m.grid_id = p_grid_id and m.status = 'active'),
        'active_weekly_counts',(select coalesce(jsonb_object_agg(c.weekly_index,c.n),'{}')
            from (select weekly_index,count(*) n from public.log_shares
                  where grid_id = p_grid_id group by weekly_index) c),
        'retained_weekly_counts',(select coalesce(jsonb_object_agg(r.weekly_index,r.count),'{}')
            from public.retained_counts r where r.grid_id = p_grid_id));
end;
$$;

create function public.get_grid_minute_details(p_grid_id uuid,p_weekly_index int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    retained int;
begin
    if not private.is_active_grid_member(p_grid_id) then raise exception 'forbidden'; end if;
    if p_weekly_index is null or p_weekly_index not between 0 and 10079 then
        raise exception 'invalid_weekly_index';
    end if;
    retained := coalesce((select r.count from public.retained_counts r
                          where r.grid_id = p_grid_id and r.weekly_index = p_weekly_index),0);
    return (select jsonb_build_object(
        'grid_id',p_grid_id, 'weekly_index',p_weekly_index,
        'contributors',coalesce(jsonb_agg(to_jsonb(c) order by c.username),'[]'),
        'retained_former_members_count',retained, 'total_count',retained + coalesce(sum(c.count),0))
        from (select s.user_id,p.username,count(*) as count
              from public.log_shares s join public.profiles p on p.id = s.user_id
              where s.grid_id = p_grid_id and s.weekly_index = p_weekly_index
              group by s.user_id,p.username) c);
end;
$$;

-- Mutations on a user's logs serialize on that profile, including the
-- absent-row case. Lock all affected grids in UUID order before memberships.
create function public.submit_pee_log(
    p_log_id uuid, p_occurred_at_utc timestamptz,
    p_local_year int, p_local_month int, p_local_day int, p_local_weekday int,
    p_local_hour int, p_local_minute int, p_time_zone_identifier text,
    p_utc_offset_seconds int, p_is_manual boolean, p_target_membership_ids uuid[] default '{}'
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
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
    if p_occurred_at_utc > now() then raise exception 'future_timestamp'; end if;
    if not isfinite(p_occurred_at_utc) or p_occurred_at_utc is null then raise exception 'invalid_timestamp'; end if;
    v_utc_minute_epoch := floor(extract(epoch from p_occurred_at_utc) / 60.0)::bigint;
    perform 1 from public.profiles where id = u for no key update;
    if not found then raise exception 'forbidden'; end if;
    select * into existing from public.pee_logs where id = p_log_id for update;
    retry := found;
    if retry then
        if existing.user_id <> u then raise exception 'forbidden'; end if;
        if existing.deleted_at_utc is not null then raise exception 'log_id_deleted'; end if;
    else
        select id into duplicate_id from public.pee_logs where user_id = u
            and utc_minute_epoch = v_utc_minute_epoch and deleted_at_utc is null for update;
        if found then
            return jsonb_build_object('log_id',p_log_id,'personal_recorded',false,
                'duplicate_of_existing_log_id',duplicate_id,'target_outcomes','[]'::jsonb);
        end if;
        if (p_local_month between 1 and 12 and p_local_day between 1 and 31
            and p_local_weekday between 0 and 6 and p_local_hour between 0 and 23
            and p_local_minute between 0 and 59) is not true then
            raise exception 'invalid_local_components';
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

create function public.delete_pee_log(p_log_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    deleted timestamptz;
begin
    perform 1 from public.profiles where id = u for no key update;
    select deleted_at_utc into deleted from public.pee_logs where id = p_log_id and user_id = u for update;
    if not found then raise exception 'forbidden'; end if;
    if deleted is not null then return; end if;
    perform 1 from public.grids g join public.log_shares s on s.grid_id = g.id
        where s.log_id = p_log_id order by g.id for update of g;
    update public.pee_logs set deleted_at_utc = now() where id = p_log_id;
    delete from private.skipped_targets where log_id = p_log_id;
    with removed as (delete from public.log_shares where log_id = p_log_id returning grid_id)
    update public.grids set version = version + 1 where id in (select grid_id from removed);
end;
$$;

-- Application data only. Auth identity deletion belongs to the trusted auth service.
create function public.delete_my_account_data() returns void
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
    delete from public.profiles where id = u;
end;
$$;

-- Target only PeeGrid functions. Supabase installations may have different
-- default privileges, including direct grants to anon.

revoke execute on function private.caller() from public, anon, authenticated;
revoke execute on function public.upsert_my_profile(text) from public, anon, authenticated;
grant execute on function public.upsert_my_profile(text) to authenticated;
revoke execute on function public.lookup_profile_by_username(text) from public, anon, authenticated;
grant execute on function public.lookup_profile_by_username(text) to authenticated;
revoke execute on function private.friend_record(public.friendships, uuid) from public, anon, authenticated;
revoke execute on function public.list_my_friendships() from public, anon, authenticated;
grant execute on function public.list_my_friendships() to authenticated;
revoke execute on function public.send_friend_request(text) from public, anon, authenticated;
grant execute on function public.send_friend_request(text) to authenticated;
revoke execute on function public.respond_friend_request(uuid, boolean) from public, anon, authenticated;
grant execute on function public.respond_friend_request(uuid, boolean) to authenticated;
revoke execute on function private.cancel_pair_invites(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.remove_friend(uuid) from public, anon, authenticated;
grant execute on function public.remove_friend(uuid) to authenticated;
revoke execute on function public.block_user(uuid) from public, anon, authenticated;
grant execute on function public.block_user(uuid) to authenticated;
revoke execute on function public.unblock_user(uuid) from public, anon, authenticated;
grant execute on function public.unblock_user(uuid) to authenticated;
revoke execute on function private.grid_summary(uuid) from public, anon, authenticated;
revoke execute on function public.list_my_grids() from public, anon, authenticated;
grant execute on function public.list_my_grids() to authenticated;
revoke execute on function private.invite_record(public.grid_invites) from public, anon, authenticated;
revoke execute on function public.list_my_invites() from public, anon, authenticated;
grant execute on function public.list_my_invites() to authenticated;
revoke execute on function private.require_friends(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.invite_friend_to_grid(uuid, uuid) from public, anon, authenticated;
grant execute on function public.invite_friend_to_grid(uuid, uuid) to authenticated;
revoke execute on function private.join_grid(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.create_grid(text, uuid[]) from public, anon, authenticated;
grant execute on function public.create_grid(text, uuid[]) to authenticated;
revoke execute on function public.respond_grid_invite(uuid, boolean) from public, anon, authenticated;
grant execute on function public.respond_grid_invite(uuid, boolean) to authenticated;
revoke execute on function private.close_window(uuid) from public, anon, authenticated;
revoke execute on function public.set_sharing_enabled(uuid, boolean) from public, anon, authenticated;
grant execute on function public.set_sharing_enabled(uuid, boolean) to authenticated;
revoke execute on function public.leave_or_remove_membership(uuid) from public, anon, authenticated;
grant execute on function public.leave_or_remove_membership(uuid) to authenticated;
revoke execute on function public.transfer_grid_ownership(uuid, uuid) from public, anon, authenticated;
grant execute on function public.transfer_grid_ownership(uuid, uuid) to authenticated;
revoke execute on function public.delete_grid_as_sole_owner(uuid) from public, anon, authenticated;
grant execute on function public.delete_grid_as_sole_owner(uuid) to authenticated;
revoke execute on function private.celebrate(text, bigint, bigint) from public, anon, authenticated;
revoke execute on function public.get_grid_snapshot(uuid) from public, anon, authenticated;
grant execute on function public.get_grid_snapshot(uuid) to authenticated;
revoke execute on function public.get_grid_minute_details(uuid, int) from public, anon, authenticated;
grant execute on function public.get_grid_minute_details(uuid, int) to authenticated;
revoke execute on function public.submit_pee_log(uuid, timestamptz, int, int, int, int, int, int, text, int, boolean, uuid[]) from public, anon, authenticated;
grant execute on function public.submit_pee_log(uuid, timestamptz, int, int, int, int, int, int, text, int, boolean, uuid[]) to authenticated;
revoke execute on function public.delete_pee_log(uuid) from public, anon, authenticated;
grant execute on function public.delete_pee_log(uuid) to authenticated;
revoke execute on function public.delete_my_account_data() from public, anon, authenticated;
grant execute on function public.delete_my_account_data() to authenticated;

commit;
