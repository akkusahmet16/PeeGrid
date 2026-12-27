-- Covering indexes for composite foreign keys on public.log_shares
-- Resolves Supabase performance advisor 0001_unindexed_foreign_keys
create index if not exists shares_log_user on public.log_shares(log_id, user_id);
create index if not exists shares_membership_grid_user on public.log_shares(membership_id, grid_id, user_id);
