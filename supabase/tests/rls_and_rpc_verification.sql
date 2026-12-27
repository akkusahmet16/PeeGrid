/*
Run only in an isolated test database, as the migration owner with SET ROLE.
On a local Supabase instance, apply the migration and run this file with
psql -X -v ON_ERROR_STOP=1. Fixtures and test helpers roll back together.

Plain PostgreSQL 17 CI bootstrap (from the repository root, no exposed port):

docker run -d --rm --name peegrid-ci -e POSTGRES_PASSWORD=ci postgres:17
until docker exec peegrid-ci pg_isready -U postgres -h 127.0.0.1; do sleep 1; done
docker exec -i peegrid-ci psql -X -v ON_ERROR_STOP=1 -U postgres <<'BOOT'
create role anon nologin;
create role authenticated nologin;
create schema auth;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant usage on schema auth to authenticated, anon;
grant execute on function auth.uid() to authenticated, anon;
BOOT
for migration in supabase/migrations/000{1,2,3,4,5}_*.sql; do
  docker exec -i peegrid-ci psql -X -v ON_ERROR_STOP=1 -U postgres < "$migration" || exit 1
done
docker exec -i peegrid-ci psql -X -v ON_ERROR_STOP=1 -U postgres < supabase/tests/rls_and_rpc_verification.sql
docker stop peegrid-ci
*/

begin;
set local time zone 'UTC';

-- Invoker rights throughout. Use explicit exceptions even with plpgsql.check_asserts off.
create function pg_temp.check_that(ok boolean, label text) returns void language plpgsql as $$
begin
    if ok is not true then raise exception 'FAIL: %', label; end if;
end;
$$;

create function pg_temp.expect_error(stmt text, expected text) returns void language plpgsql as $$
begin
    begin
        execute stmt;
    exception when others then
        if sqlerrm = expected or sqlstate = expected then return; end if;
        raise;
    end;
    raise exception 'FAIL: expected % from %', expected,stmt;
end;
$$;

create function pg_temp.remember(k text, v text) returns void language sql as $$
    select set_config('peegrid.' || k, v, true)::text
$$;
create function pg_temp.id(k text) returns uuid language sql stable as $$
    select current_setting('peegrid.' || k)::uuid
$$;
-- A fixed Monday relative to the test clock, always in the past.
create function pg_temp.event_time() returns timestamptz language sql stable as $$
    select date_trunc('week',now()) - interval '2 weeks' + interval '14 hours 37 minutes'
$$;
create function pg_temp.submit(lid uuid, t timestamptz, targets uuid[]) returns jsonb language sql as $$
    select public.submit_pee_log(lid,t,extract(year from t)::int,extract(month from t)::int,
        extract(day from t)::int,extract(isodow from t)::int - 1,extract(hour from t)::int,
        extract(minute from t)::int,'UTC',0,true,targets)
$$;

select pg_temp.check_that((select count(*) = 11 and bool_and(relrowsecurity)
    from pg_class where relnamespace = 'public'::regnamespace and relname in
    ('profiles','friendships','grids','memberships','grid_invites','sharing_windows',
     'pee_logs','log_shares','retained_counts','celebrations','ownership_transfer_requests')), 'RLS on all eleven tables');
select pg_temp.check_that(not exists (select from pg_policy
    where polrelid = 'public.ownership_transfer_requests'::regclass), 'RPC-only transfers');
select pg_temp.check_that((select array_agg(attname::text order by attnum)
    from pg_attribute where attrelid = 'public.retained_counts'::regclass and attnum > 0 and not attisdropped)
    = array['grid_id','weekly_index','count'], 'anonymous columns only');
select pg_temp.check_that((select count(*) = 26 and bool_and(
    has_function_privilege('authenticated',oid,'execute') and not has_function_privilege('anon',oid,'execute'))
    from pg_proc where pronamespace = 'public'::regnamespace and proname in (
    'upsert_my_profile','lookup_profile_by_username','list_my_friendships','send_friend_request',
    'respond_friend_request','remove_friend','block_user','unblock_user','list_my_grids','list_my_invites',
    'create_grid','invite_friend_to_grid','respond_grid_invite','set_sharing_enabled','leave_or_remove_membership',
    'request_grid_ownership_transfer','list_my_ownership_transfers','cancel_grid_ownership_transfer',
    'respond_grid_ownership_transfer','delete_grid_as_sole_owner','get_grid_snapshot','get_grid_minute_details',
    'submit_pee_log','delete_pee_log','delete_my_account_data','list_my_personal_state')), 'RPC grants');
select pg_temp.check_that(not has_function_privilege('authenticated','private.is_active_grid_member(uuid)','EXECUTE')
    and not has_function_privilege('authenticated','private.is_grid_owner(uuid)','EXECUTE'), 'private helpers');

select pg_temp.check_that((select relrowsecurity from pg_class where oid = 'private.cancelled_log_ids'::regclass)
    and not has_table_privilege('authenticated','private.cancelled_log_ids','SELECT,INSERT,UPDATE,DELETE')
    and not has_table_privilege('anon','private.cancelled_log_ids','SELECT,INSERT,UPDATE,DELETE'),
    'cancellation fence is private');
select pg_temp.check_that(not exists (select from pg_proc where pronamespace = 'private'::regnamespace
    and (has_function_privilege('authenticated',oid,'execute') or has_function_privilege('anon',oid,'execute'))),
    'no private RPC grants');

select pg_temp.remember('alice',gen_random_uuid()::text);
select pg_temp.remember('bob',gen_random_uuid()::text);
select pg_temp.remember('eve',gen_random_uuid()::text);
insert into auth.users(id) values (pg_temp.id('alice')), (pg_temp.id('bob')), (pg_temp.id('eve'));

set local role anon;
select pg_temp.expect_error('select public.list_my_grids()', '42501');
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','',true);
select pg_temp.expect_error('select public.list_my_grids()', 'unauthenticated');
select set_config('request.jwt.claim.sub',pg_temp.id('eve')::text,true);
select public.upsert_my_profile('pgtest_eve');
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select public.upsert_my_profile('pgtest_bob');
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.expect_error($q$select public.upsert_my_profile('a!')$q$, 'invalid_username');
select pg_temp.expect_error($q$select public.upsert_my_profile('PGTEST_BOB')$q$, 'username_taken');
select pg_temp.check_that(public.upsert_my_profile('  PGTEST_ALICE ')->>'username' = 'pgtest_alice','normalization');
select pg_temp.check_that(public.lookup_profile_by_username('PGTEST_BOB')->>'id' = pg_temp.id('bob')::text,
                          'exact lookup');
select pg_temp.expect_error($q$select public.create_grid('fail',array[pg_temp.id('bob')])$q$,'forbidden');
select pg_temp.expect_error($q$select public.create_grid('   ')$q$,'invalid_grid_name');
select pg_temp.expect_error($q$select public.create_grid(E'Grid\n')$q$, 'invalid_grid_name');
select pg_temp.expect_error($q$select public.create_grid('Grid',array_fill(gen_random_uuid(),array[51]))$q$,
                            'too_many_invitees');
select pg_temp.expect_error($q$select pg_temp.submit(gen_random_uuid(),now(),array_fill(gen_random_uuid(),array[101]))$q$,
                            'too_many_targets');
select pg_temp.expect_error($q$select pg_temp.submit(null,now(),'{}')$q$, 'invalid_timestamp');
select pg_temp.expect_error($q$select pg_temp.submit(gen_random_uuid(),null,'{}')$q$, 'invalid_timestamp');
select pg_temp.expect_error($q$select public.submit_pee_log(gen_random_uuid(),'infinity',2024,1,1,0,0,0,'UTC',0,true)$q$,
                            'invalid_timestamp');
select pg_temp.expect_error($q$select public.submit_pee_log(gen_random_uuid(),now(),2024,1,1,0,0,0,'UTC',0,null)$q$,
                            'invalid_timestamp');

-- Jan 1, 2024 was Monday. Change one component at a time.
select pg_temp.expect_error(format(
    $q$select public.submit_pee_log(gen_random_uuid(),'2024-01-01 00:00Z',%L,%L,%L,%L,%L,%L,%L,%L,true)$q$,
    y,m,d,dow,h,mi,tz,off_s), 'invalid_local_components')
from (values
    (2024,2,30,0,0,0,'UTC',0),
    (2024,1,1,1,0,0,'UTC',0),
    (2024,1,1,0,1,0,'UTC',0),
    (2024,1,1,0,0,1,'UTC',0),
    (2024,1,1,0,0,0,E'UT\tC',0),
    (2024,1,1,0,0,0,repeat('x',65),0),
    (2024,1,1,0,0,0,null,0),
    (2024,1,1,0,14,0,'UTC',50401),
    (2024,1,1,0,0,0,'UTC',null),
    (2024,1,1,null,0,0,'UTC',0)
) as forged(y,m,d,dow,h,mi,tz,off_s);

select pg_temp.remember('phantom',gen_random_uuid()::text);
select public.delete_pee_log(pg_temp.id('phantom'));
select public.delete_pee_log(pg_temp.id('phantom'));
select pg_temp.expect_error($q$select pg_temp.submit(pg_temp.id('phantom'),now(),'{}')$q$, 'log_id_deleted');
savepoint peer_upload;
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.check_that(public.submit_pee_log(pg_temp.id('phantom'),'2023-12-31 10:00Z',
    2024,1,1,0,0,0,'Pacific/Kiritimati',50400,true)->>'personal_recorded' = 'true','per-user fence');
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.expect_error($q$select public.delete_pee_log(pg_temp.id('phantom'))$q$,'forbidden');
rollback to savepoint peer_upload;
release savepoint peer_upload;

select pg_temp.check_that(public.list_my_grids() = '[]','atomic invalid invite');
select pg_temp.remember('friend',public.send_friend_request('pgtest_bob')->>'id');
select pg_temp.expect_error($q$select public.respond_friend_request(pg_temp.id('friend'),true)$q$,'forbidden');
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.check_that(public.list_my_friendships() #>> '{0,status}' = 'pending_incoming','recipient');
select public.respond_friend_request(pg_temp.id('friend'),true);
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);

do $$
declare
    a jsonb := public.create_grid('A',array[pg_temp.id('bob')]);
    b jsonb := public.create_grid('B');
    c jsonb := public.create_grid('C');
begin
    perform pg_temp.remember('a',a->>'id');
    perform pg_temp.remember('b',b->>'id');
    perform pg_temp.remember('c',c->>'id');
    perform pg_temp.remember('ma',a->>'my_membership_id');
    perform pg_temp.remember('mb',b->>'my_membership_id');
    perform pg_temp.remember('mc',c->>'my_membership_id');
    perform pg_temp.remember('alice_log',gen_random_uuid()::text);
    perform pg_temp.remember('bob_log',gen_random_uuid()::text);
end;
$$;
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.check_that(public.list_my_invites() #> '{0,member_usernames}' = '["pgtest_alice"]','invite preview');
select pg_temp.remember('inv',public.list_my_invites() #>> '{0,id}');
select pg_temp.remember('bob_ma',public.respond_grid_invite(pg_temp.id('inv'),true)->>'my_membership_id');
select pg_temp.expect_error($q$select public.respond_grid_invite(pg_temp.id('inv'),true)$q$,'forbidden');
select pg_temp.check_that(public.list_my_friendships() #> '{0,shared_grid_ids}' =
    jsonb_build_array(pg_temp.id('a')), 'only common grids');
select pg_temp.expect_error($q$select public.invite_friend_to_grid(pg_temp.id('a'),pg_temp.id('alice'))$q$,'forbidden');

-- Fixture clock: open all windows exactly at the event. Move C's close
-- into the past after exercising the real toggle (now() is transaction-stable).
reset role;
update public.memberships set joined_at = pg_temp.event_time()
    where grid_id in (pg_temp.id('a'),pg_temp.id('b'),pg_temp.id('c'));
update public.sharing_windows set started_at = pg_temp.event_time()
    where membership_id in (pg_temp.id('ma'),pg_temp.id('mb'),pg_temp.id('mc'),pg_temp.id('bob_ma'));
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select public.set_sharing_enabled(pg_temp.id('mc'),false);
select public.set_sharing_enabled(pg_temp.id('mc'),false);
reset role;
update public.sharing_windows set ended_at = pg_temp.event_time() + interval '1 minute'
    where membership_id = pg_temp.id('mc') and ended_at is not null;
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);

-- 04 double tap, duplicate targets, lost response. 05 A+B on, C off.
do $$
declare
    targets uuid[] := array[pg_temp.id('ma'),pg_temp.id('ma'),pg_temp.id('mb'),pg_temp.id('mc')];
    lid uuid := pg_temp.id('alice_log');
    t timestamptz := pg_temp.event_time();
    r jsonb;
    other uuid := gen_random_uuid();
begin
    r := pg_temp.submit(lid,t,targets);
    perform pg_temp.check_that(r->>'personal_recorded' = 'true' and jsonb_array_length(r->'target_outcomes') = 3
        and r #>> '{target_outcomes,0,status}' = 'shared' and r #>> '{target_outcomes,0,opened_new_weekly_cell}' = 'true'
        and r #>> '{target_outcomes,1,status}' = 'shared' and r #>> '{target_outcomes,2,status}' = 'skipped_sharing_disabled',
        '05 personal, A+B only');
    r := pg_temp.submit(other,t + interval '59 seconds',targets);
    perform pg_temp.check_that(r = jsonb_build_object('log_id',other,'personal_recorded',false,
        'duplicate_of_existing_log_id',lid,'target_outcomes','[]'::jsonb),'04 duplicate UTC minute');
    perform public.set_sharing_enabled(pg_temp.id('mc'),true);
    perform public.set_sharing_enabled(pg_temp.id('mc'),true);
    r := pg_temp.submit(lid,t,targets);
    perform pg_temp.check_that(r #>> '{target_outcomes,0,status}' = 'already_shared'
        and r #>> '{target_outcomes,1,status}' = 'already_shared'
        and r #>> '{target_outcomes,2,status}' = 'skipped_sharing_disabled'
        and (select count(*) = 1 from public.pee_logs),'04 immutable replay after re-enable');
    r := pg_temp.submit(lid,t,'{}');
    perform pg_temp.check_that(jsonb_array_length(r->'target_outcomes') = 3
        and r->>'personal_recorded' = 'true','04 replay without original target list');
    perform pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('a'))->'active_weekly_counts' = '{"877":1}'
        and public.get_grid_snapshot(pg_temp.id('b'))->'active_weekly_counts' = '{"877":1}'
        and public.get_grid_snapshot(pg_temp.id('c'))->'active_weekly_counts' = '{}','04/05 single share per grid');
    r := pg_temp.submit(gen_random_uuid(),t + interval '1 minute',array[pg_temp.id('mc')]);
    perform pg_temp.check_that(r #>> '{target_outcomes,0,status}' = 'skipped_outside_sharing_window',
        '05 exclusive end, no disabled-period backfill');
    -- 06 manual event before join and strict future rejection.
    r := pg_temp.submit(gen_random_uuid(),t - interval '1 minute',array[pg_temp.id('ma')]);
    perform pg_temp.check_that(r #>> '{target_outcomes,0,status}' = 'skipped_outside_sharing_window'
        and r->>'personal_recorded' = 'true','06 before membership');
    perform pg_temp.expect_error($q$select pg_temp.submit(gen_random_uuid(),now()+interval '1 microsecond','{}')$q$,
                                 'future_timestamp');
    perform pg_temp.check_that((select count(*) = 3 from public.pee_logs),'06 no future row');
end;
$$;

-- 03 different accounts, same UTC minute. Direct reads stay personal.
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.check_that(not exists (select from public.pee_logs),'RLS prevents peer log reads');
select pg_temp.expect_error($q$select public.delete_pee_log(pg_temp.id('alice_log'))$q$,'forbidden');
select pg_temp.expect_error($q$select pg_temp.submit(pg_temp.id('alice_log'),now(),'{}')$q$,'forbidden');
select pg_temp.expect_error('select * from public.log_shares','42501');
select pg_temp.expect_error('delete from public.pee_logs','42501');
select pg_temp.expect_error('update public.retained_counts set count = 5','42501');
select pg_temp.expect_error($q$select public.set_sharing_enabled(pg_temp.id('ma'),false)$q$,'forbidden');
do $$
declare
    r jsonb := pg_temp.submit(pg_temp.id('bob_log'),pg_temp.event_time(),array[pg_temp.id('bob_ma')]);
    s jsonb := public.get_grid_snapshot(pg_temp.id('a'));
    d jsonb := public.get_grid_minute_details(pg_temp.id('a'),877);
begin
    perform pg_temp.check_that(r #>> '{target_outcomes,0,opened_new_weekly_cell}' = 'false'
        and s->'active_weekly_counts' = '{"877":2}' and s #>> '{summary,weekly_filled_count}' = '1'
        and s #>> '{summary,daily_filled_count}' = '1' and d->>'total_count' = '2'
        and jsonb_array_length(d->'contributors') = 2,'03 one occupied cell with two contributors');
    perform pg_temp.check_that(d #> '{contributors,0}' = jsonb_build_object(
        'user_id',pg_temp.id('alice'),'username','pgtest_alice','count',1),'03 no log metadata');
    perform pg_temp.check_that((select count(*) = 1 and bool_and(user_id = pg_temp.id('bob'))
        from public.pee_logs),'RLS own record only');
end;
$$;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select public.delete_pee_log(pg_temp.id('alice_log'));
select public.delete_pee_log(pg_temp.id('alice_log'));
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('a'))->'active_weekly_counts' = '{"877":1}'
    and public.get_grid_snapshot(pg_temp.id('b'))->'active_weekly_counts' = '{}'
    and public.get_grid_snapshot(pg_temp.id('a')) #>> '{summary,version}' = '5','03 delete only linked shares once');
select pg_temp.expect_error($q$select pg_temp.submit(pg_temp.id('alice_log'),pg_temp.event_time(),'{}')$q$,
                            'log_id_deleted');

-- 07 two contributions become a single anonymous cell. Repeat the leave.
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.submit(gen_random_uuid(),pg_temp.event_time() + interval '1 week',array[pg_temp.id('bob_ma')]);
select public.leave_or_remove_membership(pg_temp.id('bob_ma'));
select public.leave_or_remove_membership(pg_temp.id('bob_ma'));
select pg_temp.check_that((select count(*) = 2 from public.pee_logs where deleted_at_utc is null),
                          '07 personal history survives');
select pg_temp.check_that(not exists (select from public.retained_counts where grid_id = pg_temp.id('a')),
                          'RLS departed member');
select public.delete_pee_log(pg_temp.id('bob_log'));

-- 08/09 the saved target belongs to an ended membership. Neither an old
-- UUID nor a queued new event can link to that membership again.
create function pg_temp.denied_grid(gid uuid) returns void language plpgsql as $$
begin
    perform pg_temp.expect_error(format('select public.get_grid_snapshot(%L)',gid),'forbidden');
    perform pg_temp.expect_error(format('select public.get_grid_minute_details(%L,877)',gid),'forbidden');
    perform pg_temp.check_that(not exists (select from public.retained_counts where grid_id = gid),
                              '08 retained RLS');
end;
$$;
select pg_temp.denied_grid(pg_temp.id('a'));
select pg_temp.remember('queued',gen_random_uuid()::text);
select pg_temp.check_that(pg_temp.submit(pg_temp.id('queued'),pg_temp.event_time() + interval '2 minutes',
    array[pg_temp.id('bob_ma')]) #>> '{target_outcomes,0,status}' = 'skipped_inactive_membership',
    '09 left before sync');
select set_config('request.jwt.claim.sub',pg_temp.id('eve')::text,true);
select pg_temp.denied_grid(pg_temp.id('a'));
select pg_temp.check_that(not exists (select from public.pee_logs),'08 outsider logs');
select pg_temp.expect_error($q$select public.leave_or_remove_membership(pg_temp.id('ma'))$q$,'forbidden');
select pg_temp.expect_error($q$select public.transfer_grid_ownership(pg_temp.id('a'),pg_temp.id('eve'))$q$,'42501');
select pg_temp.check_that(pg_temp.submit(gen_random_uuid(),pg_temp.event_time(),
    array[pg_temp.id('ma'),gen_random_uuid()])->'target_outcomes' @>
    '[{"grid_id":"00000000-0000-0000-0000-000000000000","status":"skipped_inactive_membership"}]',
    '08 guessed membership reveals no grid');

select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
do $$
declare
    s jsonb := public.get_grid_snapshot(pg_temp.id('a'));
    d jsonb := public.get_grid_minute_details(pg_temp.id('a'),877);
begin
    perform pg_temp.check_that(s->'active_weekly_counts' = '{}' and s->'retained_weekly_counts' = '{"877":2}'
        and s #>> '{summary,weekly_filled_count}' = '1' and s #>> '{summary,version}' = '7'
        and jsonb_array_length(s->'members') = 1 and s::text not like '%pgtest_bob%'
        and d = jsonb_build_object('grid_id',pg_temp.id('a'),'weekly_index',877,
            'contributors','[]'::jsonb,'total_count',2,'retained_former_members_count',2),
        '07 name and dates removed, filled count and intensity preserved');
    perform pg_temp.check_that((select count = 2 from public.retained_counts
        where grid_id = pg_temp.id('a') and weekly_index = 877),'RLS active member');
end;
$$;
select pg_temp.expect_error($q$select public.leave_or_remove_membership(pg_temp.id('ma'))$q$,
    'owner_must_transfer_or_delete');
select pg_temp.expect_error($q$select public.request_grid_ownership_transfer(pg_temp.id('a'),pg_temp.id('bob'))$q$,
    'forbidden');

-- 09 offline undo before dispatch sends no SQL. Exercise the server race
-- where the submit already committed, then undo and replay the old job.
do $$
declare
    lid uuid := gen_random_uuid();
    targets uuid[] := array[pg_temp.id('ma'),pg_temp.id('mb')];
    t timestamptz := pg_temp.event_time() + interval '5 minutes';
begin
    perform pg_temp.submit(lid,t,targets);
    perform public.delete_pee_log(lid);
    perform pg_temp.expect_error(format('select pg_temp.submit(%L,now(),%L)',lid,targets),'log_id_deleted');
    perform pg_temp.check_that(not exists (select from public.pee_logs where id = lid and deleted_at_utc is null)
        and public.get_grid_snapshot(pg_temp.id('a'))->'active_weekly_counts' = '{}'
        and public.get_grid_snapshot(pg_temp.id('b'))->'active_weekly_counts' = '{}'
        and public.get_grid_snapshot(pg_temp.id('a'))->'retained_weekly_counts' = '{"877":2}',
        '09 undo leaves no active personal or shared record');
end;
$$;

-- Rejoin, then owner removal. Historical counts must remain detached.
select pg_temp.remember('inv',public.invite_friend_to_grid(pg_temp.id('a'),pg_temp.id('bob'))->>'id');
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.remember('again',public.respond_grid_invite(pg_temp.id('inv'),true)->>'my_membership_id');
select pg_temp.check_that(pg_temp.id('again') <> pg_temp.id('bob_ma')
    and public.get_grid_snapshot(pg_temp.id('a'))->'active_weekly_counts' = '{}','fresh membership');
select pg_temp.submit(pg_temp.id('queued'),now(),array[pg_temp.id('again')]);
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('a'))->'active_weekly_counts' = '{}',
                          '09 altered target on replay cannot backfill');
-- Give the new membership a real share in a different weekly cell.
reset role;
update public.memberships set joined_at = pg_temp.event_time() + interval '12 hours' where id = pg_temp.id('again');
update public.sharing_windows set started_at = pg_temp.event_time() + interval '12 hours'
    where membership_id = pg_temp.id('again');
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.submit(gen_random_uuid(),pg_temp.event_time() + interval '1 day',array[pg_temp.id('again')]);
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('a')) @>
    '{"summary":{"daily_filled_count":1,"weekly_filled_count":2},"active_weekly_counts":{"2317":1}}',
    'daily projection combines active and retained cells');
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.remember('departing',public.request_grid_ownership_transfer(pg_temp.id('a'),pg_temp.id('bob'))->>'id');
select public.leave_or_remove_membership(pg_temp.id('again'));
select public.leave_or_remove_membership(pg_temp.id('again'));
reset role;
select pg_temp.check_that((select status = 'cancelled' and resolved_at is not null
    from public.ownership_transfer_requests where id = pg_temp.id('departing')), 'removal cancels transfer');
set local role authenticated;
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('a'))->'retained_weekly_counts' = '{"877":2,"2317":1}'
    and public.get_grid_snapshot(pg_temp.id('a'))->'active_weekly_counts' = '{}','08 owner removal retains once');
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.denied_grid(pg_temp.id('a'));
select pg_temp.check_that(pg_temp.submit(gen_random_uuid(),now(),array[pg_temp.id('again')])
    #>> '{target_outcomes,0,status}' = 'skipped_inactive_membership','08 removed member');

-- Block cancels invites, cannot be overridden by the peer. Test decline too.
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.remember('inv',public.invite_friend_to_grid(pg_temp.id('a'),pg_temp.id('bob'))->>'id');
select public.block_user(pg_temp.id('bob'));
select pg_temp.check_that(public.list_my_friendships() #>> '{0,status}' = 'blocked_by_me','blocker view');
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.check_that(public.list_my_friendships() = '[]' and public.list_my_invites() = '[]'
    and public.lookup_profile_by_username('pgtest_alice') is null,'blocked peer view');
select pg_temp.expect_error($q$select public.send_friend_request('pgtest_alice')$q$,'not_found');
select pg_temp.expect_error($q$select public.block_user(pg_temp.id('alice'))$q$,'forbidden');
select pg_temp.expect_error($q$select public.unblock_user(pg_temp.id('alice'))$q$,'forbidden');
select pg_temp.expect_error($q$select public.respond_grid_invite(pg_temp.id('inv'),true)$q$,'forbidden');
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select public.unblock_user(pg_temp.id('bob'));
select pg_temp.remember('friend',public.send_friend_request('pgtest_bob')->>'id');
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select public.respond_friend_request(pg_temp.id('friend'),false);
select pg_temp.remember('friend',public.send_friend_request('pgtest_alice')->>'id');
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select public.respond_friend_request(pg_temp.id('friend'),true);
select pg_temp.remember('decline',public.invite_friend_to_grid(pg_temp.id('b'),pg_temp.id('bob'))->>'id');
select pg_temp.remember('inv',public.invite_friend_to_grid(pg_temp.id('a'),pg_temp.id('bob'))->>'id');
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.check_that(public.respond_grid_invite(pg_temp.id('decline'),false) is null,'decline');
select pg_temp.remember('last',public.respond_grid_invite(pg_temp.id('inv'),true)->>'my_membership_id');
select public.remove_friend(pg_temp.id('friend'));
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('a')) #>> '{summary,member_count}' = '2',
                          'friend removal preserves memberships');
select pg_temp.expect_error($q$select public.delete_grid_as_sole_owner(pg_temp.id('a'))$q$,'forbidden');
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.expect_error($q$select public.leave_or_remove_membership(pg_temp.id('ma'))$q$,
                            'owner_must_transfer_or_delete');
select pg_temp.expect_error($q$select public.delete_grid_as_sole_owner(pg_temp.id('a'))$q$,
                            'owner_must_transfer_or_delete');
select pg_temp.expect_error('select public.delete_my_account_data()','owner_must_transfer_or_delete');
select pg_temp.check_that(jsonb_array_length(public.list_my_grids()) = 3,'owner guard atomic');

-- Neither user needs a friendship row for block protection to apply.
savepoint transfer_block;
select pg_temp.remember('blocked',public.request_grid_ownership_transfer(pg_temp.id('a'),pg_temp.id('bob'))->>'id');
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select public.block_user(pg_temp.id('alice'));
reset role;
select pg_temp.check_that((select status = 'cancelled' and resolved_at is not null
    from public.ownership_transfer_requests where id = pg_temp.id('blocked')), 'block cancels transfer');
-- Simulate a pending request left over from before migration 0005.
update public.ownership_transfer_requests set status = 'pending', resolved_at = null where id = pg_temp.id('blocked');
set local role authenticated;
select pg_temp.check_that(public.list_my_ownership_transfers() = '[]','blocked incoming hidden');
select pg_temp.expect_error($q$select public.respond_grid_ownership_transfer(pg_temp.id('blocked'),true)$q$,'forbidden');
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.check_that(public.list_my_ownership_transfers() = '[]','blocked outgoing hidden');
select pg_temp.expect_error($q$select public.request_grid_ownership_transfer(pg_temp.id('a'),pg_temp.id('bob'))$q$,
                            'forbidden');
rollback to savepoint transfer_block;
release savepoint transfer_block;

savepoint rapid_toggle;
select public.set_sharing_enabled(pg_temp.id('mc'),false);
select public.set_sharing_enabled(pg_temp.id('mc'),true);
select public.set_sharing_enabled(pg_temp.id('mc'),false);
reset role;
select pg_temp.check_that((select count(*) >= 3 and bool_and(ended_at is not null and ended_at > started_at)
    from public.sharing_windows where membership_id = pg_temp.id('mc')), 'rapid toggles preserve positive windows');
rollback to savepoint rapid_toggle;
release savepoint rapid_toggle;

-- Consent is required even when both participants are active.
select pg_temp.expect_error($q$select public.transfer_grid_ownership(pg_temp.id('a'),pg_temp.id('bob'))$q$,'42501');
select pg_temp.remember('offer',public.request_grid_ownership_transfer(pg_temp.id('a'),pg_temp.id('bob'))->>'id');
select pg_temp.check_that(public.list_my_ownership_transfers() @>
    jsonb_build_array(jsonb_build_object('id',pg_temp.id('offer'),'from_user_id',pg_temp.id('alice'),
        'to_user_id',pg_temp.id('bob'),'grid_id',pg_temp.id('a'))), 'outgoing transfer');
select pg_temp.expect_error($q$select public.respond_grid_ownership_transfer(pg_temp.id('offer'),true)$q$,'forbidden');
select pg_temp.expect_error($q$select public.respond_grid_ownership_transfer(pg_temp.id('offer'),false)$q$,'forbidden');
select set_config('request.jwt.claim.sub',pg_temp.id('eve')::text,true);
select pg_temp.check_that(public.list_my_ownership_transfers() = '[]'::jsonb,'outsider cannot see transfers');
select pg_temp.expect_error($q$select public.respond_grid_ownership_transfer(pg_temp.id('offer'),true)$q$,'forbidden');
select pg_temp.expect_error($q$select public.respond_grid_ownership_transfer(pg_temp.id('offer'),false)$q$,'forbidden');
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.check_that(public.list_my_ownership_transfers() #>> '{0,id}' = pg_temp.id('offer')::text,'incoming transfer');
select pg_temp.expect_error($q$select public.cancel_grid_ownership_transfer(pg_temp.id('offer'))$q$,'forbidden');
select pg_temp.expect_error($q$select public.respond_grid_ownership_transfer(pg_temp.id('offer'),null)$q$,'forbidden');
select public.respond_grid_ownership_transfer(pg_temp.id('offer'),false);
select pg_temp.expect_error($q$select public.respond_grid_ownership_transfer(pg_temp.id('offer'),true)$q$,'forbidden');
reset role;
select pg_temp.check_that((select r.status = 'declined' and r.resolved_at is not null and g.owner_id = pg_temp.id('alice')
    from public.ownership_transfer_requests r join public.grids g on g.id = r.grid_id
    where r.id = pg_temp.id('offer')), 'decline preserves ownership');
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.remember('cancelled',public.request_grid_ownership_transfer(pg_temp.id('a'),pg_temp.id('bob'))->>'id');
select public.cancel_grid_ownership_transfer(pg_temp.id('cancelled'));
select public.cancel_grid_ownership_transfer(pg_temp.id('cancelled'));
select pg_temp.check_that(public.list_my_ownership_transfers() = '[]'::jsonb,'sender cancellation');
select pg_temp.remember('replaced',public.request_grid_ownership_transfer(pg_temp.id('a'),pg_temp.id('bob'))->>'id');
select pg_temp.remember('accepted',public.request_grid_ownership_transfer(pg_temp.id('a'),pg_temp.id('bob'))->>'id');
reset role;
select pg_temp.check_that((select count(*) = 2 from public.ownership_transfer_requests
    where id in (pg_temp.id('cancelled'),pg_temp.id('replaced')) and status = 'cancelled'
    and resolved_at is not null),'sender cancellation and replacement resolved');
select pg_temp.remember('before_version',version::text) from public.grids where id = pg_temp.id('a');
select pg_temp.remember('outstanding',gen_random_uuid()::text);
insert into public.grid_invites(id,grid_id,inviter_id,invitee_id,status)
    values (pg_temp.id('outstanding'),pg_temp.id('a'),pg_temp.id('alice'),pg_temp.id('eve'),'pending');
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select public.respond_grid_ownership_transfer(pg_temp.id('accepted'),true);
select pg_temp.check_that(public.list_my_ownership_transfers() = '[]'::jsonb,'accepted request hidden');
reset role;
select pg_temp.check_that((select owner_id = pg_temp.id('bob')
    and version = current_setting('peegrid.before_version')::bigint + 1 from public.grids where id = pg_temp.id('a'))
    and (select role = 'owner' from public.memberships where id = pg_temp.id('last'))
    and (select role = 'member' from public.memberships where id = pg_temp.id('ma'))
    and (select status = 'cancelled' and responded_at is not null from public.grid_invites where id = pg_temp.id('outstanding'))
    and (select status = 'accepted' and resolved_at is not null from public.ownership_transfer_requests
         where id = pg_temp.id('accepted')), 'accept swaps roles, increments version and cancels invites');
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('a')) #>> '{summary,my_role}' = 'member',
                          'old owner demoted');
select pg_temp.check_that(pg_temp.submit(gen_random_uuid(),pg_temp.event_time() + interval '1 week',
    array[pg_temp.id('ma')]) #>> '{target_outcomes,0,opened_new_weekly_cell}' = 'false',
    'retained cell is already occupied');
-- Restore the active membership afterward to also exercise account-driven anonymization.
savepoint former_owner_leave;
select public.leave_or_remove_membership(pg_temp.id('ma'));
select pg_temp.denied_grid(pg_temp.id('a'));
rollback to savepoint former_owner_leave;
release savepoint former_owner_leave;
select public.send_friend_request('pgtest_eve');

-- Exercise both exact completion thresholds, drop below them, and refill.
reset role;
insert into public.retained_counts select pg_temp.id('b'),i,1 from generate_series(0,1439) i;
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('b')) @>
    '{"has_celebrated_a01":true,"has_celebrated_a02":false,"summary":{"daily_progress_percent":100,"weekly_progress_percent":14.29}}',
    'A01 only');
reset role;
insert into public.retained_counts select pg_temp.id('b'),i,1 from generate_series(1440,10079) i;
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('b')) @>
    '{"has_celebrated_a01":true,"has_celebrated_a02":true,"summary":{"weekly_filled_count":10080}}','A02');
reset role;
update public.celebrations set first_completed_at = pg_temp.event_time() where scope_key = 'grid:' || pg_temp.id('b');
delete from public.retained_counts where grid_id = pg_temp.id('b') and weekly_index % 1440 = 0;
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('b')) @>
    '{"has_celebrated_a01":true,"has_celebrated_a02":true,"summary":{"daily_filled_count":1439}}','history persists');
reset role;
insert into public.retained_counts select pg_temp.id('b'),i,1 from generate_series(0,10079,1440) i;
insert into public.celebrations(scope_key,code) values ('personal:' || pg_temp.id('alice'),'a01');
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('b'))->>'has_celebrated_a02' = 'true','refill');
reset role;
select pg_temp.check_that((select count(*) = 2 and bool_and(first_completed_at = pg_temp.event_time())
    from public.celebrations where scope_key = 'grid:' || pg_temp.id('b')),'no repeat celebrations');

-- Delete B/C as sole owner, retain Alice's share anonymously in Bob's A.
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select public.delete_my_account_data();
select pg_temp.denied_grid(pg_temp.id('a'));
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select pg_temp.check_that(public.get_grid_snapshot(pg_temp.id('a')) @>
    '{"summary":{"my_role":"owner","member_count":1},"retained_weekly_counts":{"877":3},"active_weekly_counts":{}}'
    and public.get_grid_minute_details(pg_temp.id('a'),877)->'contributors' = '[]','account anonymization');
reset role;
select pg_temp.check_that(
    not exists (select from public.profiles where id = pg_temp.id('alice'))
    and not exists (select from private.cancelled_log_ids where user_id = pg_temp.id('alice'))
    and not exists (select from public.pee_logs where user_id = pg_temp.id('alice'))
    and not exists (select from public.memberships where user_id = pg_temp.id('alice'))
    and not exists (select from public.grids where id in (pg_temp.id('b'),pg_temp.id('c')))
    and not exists (select from public.friendships where pg_temp.id('alice') in (user_low_id,user_high_id))
    and not exists (select from public.ownership_transfer_requests where pg_temp.id('alice') in (from_user_id,to_user_id))
    and not exists (select from public.grid_invites where pg_temp.id('alice') in (inviter_id,invitee_id))
    and not exists (select from public.celebrations where scope_key in
        ('personal:' || pg_temp.id('alice'),'grid:' || pg_temp.id('b')))
    and exists (select from public.pee_logs where user_id = pg_temp.id('bob')), 'account cleanup and peer isolation');
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('bob')::text,true);
select public.delete_grid_as_sole_owner(pg_temp.id('a'));
reset role;
select pg_temp.check_that(not exists (select from public.grids where id = pg_temp.id('a'))
    and not exists (select from public.retained_counts where grid_id = pg_temp.id('a'))
    and not exists (select from public.memberships where grid_id = pg_temp.id('a'))
    and not exists (select from public.sharing_windows where membership_id = pg_temp.id('last')),
    'sole owner cascade');

-- Keep the signed subject while removing its Auth identity.
delete from auth.users where id = pg_temp.id('alice');
set local role authenticated;
select set_config('request.jwt.claim.sub',pg_temp.id('alice')::text,true);
select pg_temp.expect_error($q$select public.lookup_profile_by_username('pgtest_bob')$q$, 'unauthenticated');
select pg_temp.expect_error('select public.list_my_grids()', '42501');
reset role;

select 'PeeGrid 03-09, RLS, friendships, ownership, celebrations and account deletion passed' as result;
rollback;
