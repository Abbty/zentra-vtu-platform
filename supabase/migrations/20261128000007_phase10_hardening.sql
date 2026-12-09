-- =====================================================================
-- Zentra — Phase 10 migration: security hardening
-- =====================================================================
-- 1. pin_attempts: the audit trail behind the purchase function's
--    PIN brute-force lockout (5 failures in 15 minutes locks buying
--    briefly). A 4-digit PIN has only 10,000 combinations, so
--    unlimited online guessing must be impossible. Only the service
--    role (Edge Functions) can read or write this table — RLS is on
--    and there are deliberately NO policies for anon/authenticated.
--
-- 2. profiles column lock: Phase 4 granted table-level SELECT on
--    profiles to authenticated, which includes transaction_pin_hash.
--    A bcrypt hash of a 4-digit PIN is crackable offline in seconds,
--    so the hash must never leave the server. Replace the table-wide
--    grant with a column list that excludes it. (The purchase
--    function reads the hash with the service role — unaffected.
--    RLS policies are row filters and are unchanged.)
-- =====================================================================

create table if not exists public.pin_attempts (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  success    boolean not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_pin_attempts_user_created
  on public.pin_attempts (user_id, created_at desc);

alter table public.pin_attempts enable row level security;

revoke all on public.pin_attempts from anon, authenticated;
grant select, insert, delete on public.pin_attempts to service_role;

-- ---------------------------------------------------------------------

revoke select on public.profiles from authenticated;
grant select (
  id, full_name, phone, email, referral_code, referred_by,
  created_at, updated_at
) on public.profiles to authenticated;
