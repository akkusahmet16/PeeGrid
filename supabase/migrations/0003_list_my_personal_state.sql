-- Returns the authenticated caller's active personal logs and A01/A02 celebration latches
-- so re-logging in or using a second device restores full personal history cleanly.
create or replace function public.list_my_personal_state() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
    u uuid := private.caller();
    scope text := 'personal:' || u::text;
begin
    return jsonb_build_object(
        'logs', (
            select coalesce(jsonb_agg(jsonb_build_object(
                'id', l.id,
                'user_id', l.user_id,
                'occurred_at_utc', l.occurred_at_utc,
                'local_year', l.local_year,
                'local_month', l.local_month,
                'local_day', l.local_day,
                'local_weekday', l.local_weekday,
                'local_hour', l.local_hour,
                'local_minute', l.local_minute,
                'time_zone_identifier', l.time_zone_identifier,
                'utc_offset_seconds', l.utc_offset_seconds,
                'is_manual', l.is_manual
            ) order by l.occurred_at_utc desc), '[]'::jsonb)
            from public.pee_logs l
            where l.user_id = u and l.deleted_at_utc is null
        ),
        'has_celebrated_a01', exists (
            select from public.celebrations where scope_key = scope and code = 'a01'
        ),
        'has_celebrated_a02', exists (
            select from public.celebrations where scope_key = scope and code = 'a02'
        )
    );
end;
$$;

revoke execute on function public.list_my_personal_state() from public, anon, authenticated;
grant execute on function public.list_my_personal_state() to authenticated;
