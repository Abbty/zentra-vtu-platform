-- ============================================================================
-- Zentra — Phase 4 database schema (Supabase / PostgreSQL)
-- File: supabase/migrations/20261128000001_phase4_schema.sql
--
-- HOW TO RUN: paste this whole file into the Supabase SQL Editor of a
-- fresh project and run it once, top to bottom. Guards (IF NOT EXISTS /
-- DROP ... IF EXISTS) make it safe to run in a single execution.
--
-- SECURITY MODEL (read this first):
-- * Row Level Security (RLS) is ON for every table.
-- * Signed-in users can only ever READ their own money rows (wallet,
--   ledger, transactions, payments). There are deliberately NO client
--   INSERT / UPDATE / DELETE policies on money tables.
-- * All wallet writes happen in Phase 5 from Supabase Edge Functions
--   using the service-role key, which bypasses RLS inside trusted
--   server code only. The service-role key must NEVER ship in the app.
-- * Admins are rows in admin_users; the is_admin() helper checks it.
-- * admin_activity_logs is append-only from the client's perspective:
--   admins can read it, nobody can update/delete rows via the client
--   API, and there is no client INSERT policy (server code writes it).
-- * system_settings is readable by signed-in users, so NEVER store
--   secrets there. Secrets live in Edge Function environment variables.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. Extensions
-- ----------------------------------------------------------------------------
-- gen_random_uuid() for primary keys (built into PostgreSQL 13+, the
-- extension call is a safe no-op guard on Supabase).
create extension if not exists "pgcrypto";

-- ----------------------------------------------------------------------------
-- 2. Tables
-- ----------------------------------------------------------------------------

-- profiles: one row per registered user, 1-to-1 with auth.users.
-- Created automatically by the handle_new_user() trigger (section 5).
create table if not exists public.profiles (
  id            uuid primary key references auth.users (id) on delete cascade,
  full_name     text,
  phone         text unique,
  email         text,
  referral_code text unique,
  referred_by   uuid references public.profiles (id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

-- user_wallets: one wallet per user. The wallet's id IS the user_id.
-- balance can never go negative (check) and is only changed by
-- server-side code in Phase 5 — never by the app directly.
create table if not exists public.user_wallets (
  user_id    uuid primary key references public.profiles (id) on delete cascade,
  balance    numeric(14, 2) not null default 0 check (balance >= 0),
  currency   text not null default 'NGN',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- wallet_ledger: the permanent record of EVERY wallet movement.
-- balance_before / balance_after make each entry self-proving: the
-- wallet balance must always equal the latest entry's balance_after.
-- `reference` is unique so the same movement can never be recorded twice.
create table if not exists public.wallet_ledger (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null references public.profiles (id) on delete cascade,
  -- One wallet per user, so user_id is also the wallet reference.
  type           text not null check (type in ('credit', 'debit')),
  amount         numeric(14, 2) not null check (amount > 0),
  balance_before numeric(14, 2) not null,
  balance_after  numeric(14, 2) not null,
  reference      text not null unique,
  source         text, -- 'funding' | 'airtime_purchase' | 'data_purchase' | 'refund' | 'referral_reward' | 'admin_adjustment'
  description    text,
  created_at     timestamptz not null default now()
);

-- transactions: one row per service purchase or funding attempt.
-- Created and updated by server code only (Phase 5+).
create table if not exists public.transactions (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references public.profiles (id) on delete cascade,
  reference    text not null unique, -- e.g. ZTR-20261128-001
  service_type text not null check (
    service_type in ('airtime', 'data', 'electricity', 'cable', 'exam', 'funding', 'other')
  ),
  amount       numeric(14, 2) not null check (amount > 0),
  status       text not null default 'pending' check (
    status in ('pending', 'successful', 'failed', 'reversed')
  ),
  beneficiary  text, -- phone number / meter number / decoder number
  network      text, -- MTN | AIRTEL | GLO | 9MOBILE (where relevant)
  provider     text, -- VTU provider code that handled it (Phase 7)
  description  text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- payment_records: one row per wallet-funding payment attempt at a
-- gateway. A wallet is credited ONLY after the gateway webhook is
-- verified server-side (Phase 6) — never from a frontend message.
create table if not exists public.payment_records (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references public.profiles (id) on delete cascade,
  reference        text not null unique, -- our reference sent to the gateway
  gateway          text not null check (gateway in ('paystack', 'flutterwave')),
  amount           numeric(14, 2) not null check (amount > 0),
  status           text not null default 'pending' check (
    status in ('pending', 'successful', 'failed', 'abandoned')
  ),
  gateway_response jsonb, -- raw verified webhook/verification payload (audit)
  paid_at          timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

-- service_providers: VTU providers we can route through (Phase 7).
-- config holds NON-SECRET settings only (base URLs, timeouts).
-- API keys live in Edge Function secrets — never in this table.
create table if not exists public.service_providers (
  id         uuid primary key default gen_random_uuid(),
  name       text not null unique,
  code       text not null unique, -- e.g. 'vtpass'
  is_active  boolean not null default true,
  config     jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- data_plans: the sellable catalogue. Populated from the real VTU
-- provider in Phase 7 — intentionally NOT seeded with fake prices.
create table if not exists public.data_plans (
  id            uuid primary key default gen_random_uuid(),
  provider_id   uuid references public.service_providers (id) on delete set null,
  network       text not null check (network in ('MTN', 'AIRTEL', 'GLO', '9MOBILE')),
  name          text not null, -- e.g. '1.5GB Corporate Gifting'
  size_mb       integer,
  price         numeric(14, 2) not null check (price >= 0),      -- what the customer pays
  cost_price    numeric(14, 2) check (cost_price >= 0),          -- what Zentra pays the provider
  validity_days integer,
  is_active     boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

-- network_services: the networks Zentra supports (seeded in section 8).
create table if not exists public.network_services (
  id           uuid primary key default gen_random_uuid(),
  code         text not null unique check (code in ('MTN', 'AIRTEL', 'GLO', '9MOBILE')),
  display_name text not null,
  is_active    boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- airtime_transactions: detail row behind a transactions row.
create table if not exists public.airtime_transactions (
  id             uuid primary key default gen_random_uuid(),
  transaction_id uuid not null unique references public.transactions (id) on delete cascade,
  network        text not null,
  phone          text not null,
  amount         numeric(14, 2) not null check (amount > 0),
  created_at     timestamptz not null default now()
);

-- data_transactions: detail row behind a transactions row.
create table if not exists public.data_transactions (
  id             uuid primary key default gen_random_uuid(),
  transaction_id uuid not null unique references public.transactions (id) on delete cascade,
  network        text not null,
  phone          text not null,
  plan_id        uuid references public.data_plans (id) on delete set null,
  plan_name      text, -- snapshot of the plan name at purchase time
  amount         numeric(14, 2) not null check (amount > 0),
  created_at     timestamptz not null default now()
);

-- referrals: who referred whom. One row per referred user, ever.
create table if not exists public.referrals (
  id          uuid primary key default gen_random_uuid(),
  referrer_id uuid not null references public.profiles (id) on delete cascade,
  referred_id uuid not null unique references public.profiles (id) on delete cascade,
  created_at  timestamptz not null default now(),
  check (referrer_id <> referred_id)
);

-- referral_rewards: money owed/paid to a referrer for a referral.
-- Paid into the wallet by server code (Phase 9), which also writes
-- the matching wallet_ledger entry.
create table if not exists public.referral_rewards (
  id          uuid primary key default gen_random_uuid(),
  referral_id uuid references public.referrals (id) on delete set null,
  user_id     uuid not null references public.profiles (id) on delete cascade, -- reward recipient (the referrer)
  amount      numeric(14, 2) not null check (amount >= 0),
  status      text not null default 'pending' check (status in ('pending', 'paid', 'cancelled')),
  created_at  timestamptz not null default now()
);

-- notifications: in-app notifications (push via FCM arrives Phase 9).
-- type is free text; expected values: 'transaction', 'funding',
-- 'promo', 'security', 'system'.
create table if not exists public.notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  title      text not null,
  body       text,
  type       text,
  is_read    boolean not null default false,
  created_at timestamptz not null default now()
);

-- support_tickets: customer support requests.
create table if not exists public.support_tickets (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  subject    text not null,
  message    text not null,
  status     text not null default 'open' check (
    status in ('open', 'in_progress', 'resolved', 'closed')
  ),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- admin_users: who is allowed into the admin dashboard, and as what.
-- A row here is created manually (SQL / future admin tooling) — never
-- by the customer app.
create table if not exists public.admin_users (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  role       text not null default 'admin' check (
    role in ('super_admin', 'admin', 'support', 'finance')
  ),
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- admin_activity_logs: append-only audit trail of admin actions.
-- entity_id is text because entities have different key types
-- (uuids for users, text keys for system_settings, ...).
create table if not exists public.admin_activity_logs (
  id         uuid primary key default gen_random_uuid(),
  admin_id   uuid references public.admin_users (user_id) on delete set null,
  action     text not null, -- e.g. 'wallet.adjust', 'plan.price_update'
  entity     text,          -- e.g. 'user_wallets', 'data_plans'
  entity_id  text,
  details    jsonb,
  created_at timestamptz not null default now()
);

-- system_settings: simple key/value config (jsonb values).
-- Readable by signed-in users — NEVER store secrets here.
create table if not exists public.system_settings (
  key        text primary key,
  value      jsonb not null,
  updated_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 3. Indexes (unique constraints above already create their own indexes;
--    these cover the foreign keys and the columns we filter/sort by)
-- ----------------------------------------------------------------------------
create index if not exists idx_profiles_referred_by
  on public.profiles (referred_by);
create index if not exists idx_wallet_ledger_user_created
  on public.wallet_ledger (user_id, created_at desc);
create index if not exists idx_transactions_user_created
  on public.transactions (user_id, created_at desc);
create index if not exists idx_transactions_status
  on public.transactions (status);
create index if not exists idx_payment_records_user
  on public.payment_records (user_id, created_at desc);
create index if not exists idx_data_plans_network_active
  on public.data_plans (network, is_active);
create index if not exists idx_data_plans_provider
  on public.data_plans (provider_id);
create index if not exists idx_referrals_referrer
  on public.referrals (referrer_id);
create index if not exists idx_referral_rewards_user
  on public.referral_rewards (user_id);
create index if not exists idx_referral_rewards_referral
  on public.referral_rewards (referral_id);
create index if not exists idx_notifications_user_unread
  on public.notifications (user_id, is_read, created_at desc);
create index if not exists idx_support_tickets_user
  on public.support_tickets (user_id, created_at desc);
create index if not exists idx_support_tickets_status
  on public.support_tickets (status);
create index if not exists idx_admin_activity_logs_admin_created
  on public.admin_activity_logs (admin_id, created_at desc);

-- ----------------------------------------------------------------------------
-- 4. updated_at maintenance
-- ----------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_profiles_updated_at on public.profiles;
create trigger trg_profiles_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

drop trigger if exists trg_user_wallets_updated_at on public.user_wallets;
create trigger trg_user_wallets_updated_at
  before update on public.user_wallets
  for each row execute function public.set_updated_at();

drop trigger if exists trg_transactions_updated_at on public.transactions;
create trigger trg_transactions_updated_at
  before update on public.transactions
  for each row execute function public.set_updated_at();

drop trigger if exists trg_payment_records_updated_at on public.payment_records;
create trigger trg_payment_records_updated_at
  before update on public.payment_records
  for each row execute function public.set_updated_at();

drop trigger if exists trg_service_providers_updated_at on public.service_providers;
create trigger trg_service_providers_updated_at
  before update on public.service_providers
  for each row execute function public.set_updated_at();

drop trigger if exists trg_data_plans_updated_at on public.data_plans;
create trigger trg_data_plans_updated_at
  before update on public.data_plans
  for each row execute function public.set_updated_at();

drop trigger if exists trg_network_services_updated_at on public.network_services;
create trigger trg_network_services_updated_at
  before update on public.network_services
  for each row execute function public.set_updated_at();

drop trigger if exists trg_support_tickets_updated_at on public.support_tickets;
create trigger trg_support_tickets_updated_at
  before update on public.support_tickets
  for each row execute function public.set_updated_at();

drop trigger if exists trg_admin_users_updated_at on public.admin_users;
create trigger trg_admin_users_updated_at
  before update on public.admin_users
  for each row execute function public.set_updated_at();

drop trigger if exists trg_system_settings_updated_at on public.system_settings;
create trigger trg_system_settings_updated_at
  before update on public.system_settings
  for each row execute function public.set_updated_at();

-- ----------------------------------------------------------------------------
-- 5. Helper functions used by RLS policies
-- ----------------------------------------------------------------------------

-- is_admin(): true when the signed-in user is an active admin.
-- security definer = it reads admin_users with the function owner's
-- rights, so the check itself is not blocked by RLS (and cannot be
-- faked by the caller — it only ever checks auth.uid()).
create or replace function public.is_admin()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1
    from public.admin_users
    where user_id = auth.uid()
      and is_active = true
  );
$$;

-- owns_transaction(): true when the given transaction belongs to the
-- signed-in user. Used by the airtime/data detail-table policies so
-- they don't need nested RLS lookups.
create or replace function public.owns_transaction(p_transaction_id uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1
    from public.transactions
    where id = p_transaction_id
      and user_id = auth.uid()
  );
$$;

-- ----------------------------------------------------------------------------
-- 6. Signup automation: profile + wallet (+ referral link)
-- ----------------------------------------------------------------------------
-- Runs after Supabase Auth creates a user. Reads the metadata the app
-- sends at sign-up:
--   full_name     -> profiles.full_name
--   phone         -> profiles.phone
--   referral_code -> the REFERRER's code (optional). If it matches an
--                    existing profile, profiles.referred_by is set and
--                    a referrals row is created.
-- Every new user also gets a unique referral code of their own
-- ('ZTR' + 6 characters) and an empty wallet (balance 0).
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_own_code     text;
  v_referrer_id  uuid;
  v_signup_phone text;
begin
  -- Generate a unique referral code for the new user.
  loop
    v_own_code := 'ZTR' || upper(substr(
      md5(random()::text || new.id::text || clock_timestamp()::text), 1, 6));
    exit when not exists (
      select 1 from public.profiles where referral_code = v_own_code
    );
  end loop;

  -- Resolve the referrer, if a valid code was passed in metadata.
  select id into v_referrer_id
  from public.profiles
  where referral_code = nullif(new.raw_user_meta_data ->> 'referral_code', '');

  v_signup_phone := nullif(new.raw_user_meta_data ->> 'phone', '');

  -- Create the profile. If the phone number is already registered to
  -- another profile (unique violation), fall back to creating the
  -- profile without the phone so sign-up never fails because of it —
  -- the user can add/confirm their phone later.
  begin
    insert into public.profiles (id, full_name, phone, email, referral_code, referred_by)
    values (
      new.id,
      nullif(new.raw_user_meta_data ->> 'full_name', ''),
      v_signup_phone,
      new.email,
      v_own_code,
      v_referrer_id
    )
    on conflict (id) do nothing;
  exception
    when unique_violation then
      insert into public.profiles (id, full_name, phone, email, referral_code, referred_by)
      values (
        new.id,
        nullif(new.raw_user_meta_data ->> 'full_name', ''),
        null,
        new.email,
        v_own_code,
        v_referrer_id
      )
      on conflict (id) do nothing;
  end;

  -- Every user starts with an empty wallet.
  insert into public.user_wallets (user_id)
  values (new.id)
  on conflict (user_id) do nothing;

  -- Record the referral relationship (rewards are handled in Phase 9).
  if v_referrer_id is not null then
    insert into public.referrals (referrer_id, referred_id)
    values (v_referrer_id, new.id)
    on conflict (referred_id) do nothing;
  end if;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ----------------------------------------------------------------------------
-- 7. Row Level Security — enable on EVERY table
-- ----------------------------------------------------------------------------
alter table public.profiles            enable row level security;
alter table public.user_wallets        enable row level security;
alter table public.wallet_ledger       enable row level security;
alter table public.transactions        enable row level security;
alter table public.payment_records     enable row level security;
alter table public.airtime_transactions enable row level security;
alter table public.data_transactions   enable row level security;
alter table public.service_providers   enable row level security;
alter table public.data_plans          enable row level security;
alter table public.network_services    enable row level security;
alter table public.referrals           enable row level security;
alter table public.referral_rewards    enable row level security;
alter table public.notifications       enable row level security;
alter table public.support_tickets     enable row level security;
alter table public.admin_users         enable row level security;
alter table public.admin_activity_logs enable row level security;
alter table public.system_settings     enable row level security;

-- ----------------------------------------------------------------------------
-- 8. RLS policies
-- Rule of thumb: with RLS on and no matching policy, access is DENIED.
-- Money tables intentionally have SELECT-only policies for customers.
-- ----------------------------------------------------------------------------

-- profiles: read/update your own row; admins can read all.
drop policy if exists "Users can view their own profile" on public.profiles;
create policy "Users can view their own profile"
  on public.profiles for select to authenticated
  using (auth.uid() = id);

drop policy if exists "Users can update their own profile" on public.profiles;
create policy "Users can update their own profile"
  on public.profiles for update to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

drop policy if exists "Admins can view all profiles" on public.profiles;
create policy "Admins can view all profiles"
  on public.profiles for select to authenticated
  using (public.is_admin());

-- user_wallets: read your own balance. NO client writes, ever.
drop policy if exists "Users can view their own wallet" on public.user_wallets;
create policy "Users can view their own wallet"
  on public.user_wallets for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Admins can view all wallets" on public.user_wallets;
create policy "Admins can view all wallets"
  on public.user_wallets for select to authenticated
  using (public.is_admin());

-- wallet_ledger: read your own entries. NO client writes, ever.
drop policy if exists "Users can view their own ledger" on public.wallet_ledger;
create policy "Users can view their own ledger"
  on public.wallet_ledger for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Admins can view all ledger entries" on public.wallet_ledger;
create policy "Admins can view all ledger entries"
  on public.wallet_ledger for select to authenticated
  using (public.is_admin());

-- transactions: read your own. NO client writes, ever.
drop policy if exists "Users can view their own transactions" on public.transactions;
create policy "Users can view their own transactions"
  on public.transactions for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Admins can view all transactions" on public.transactions;
create policy "Admins can view all transactions"
  on public.transactions for select to authenticated
  using (public.is_admin());

-- payment_records: read your own. NO client writes, ever.
drop policy if exists "Users can view their own payments" on public.payment_records;
create policy "Users can view their own payments"
  on public.payment_records for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Admins can view all payments" on public.payment_records;
create policy "Admins can view all payments"
  on public.payment_records for select to authenticated
  using (public.is_admin());

-- airtime/data detail rows: visible when you own the parent transaction.
drop policy if exists "Users can view their own airtime details" on public.airtime_transactions;
create policy "Users can view their own airtime details"
  on public.airtime_transactions for select to authenticated
  using (public.owns_transaction(transaction_id));

drop policy if exists "Admins can view all airtime details" on public.airtime_transactions;
create policy "Admins can view all airtime details"
  on public.airtime_transactions for select to authenticated
  using (public.is_admin());

drop policy if exists "Users can view their own data details" on public.data_transactions;
create policy "Users can view their own data details"
  on public.data_transactions for select to authenticated
  using (public.owns_transaction(transaction_id));

drop policy if exists "Admins can view all data details" on public.data_transactions;
create policy "Admins can view all data details"
  on public.data_transactions for select to authenticated
  using (public.is_admin());

-- Public-safe catalogue tables: signed-in users see ACTIVE rows only;
-- admins see everything (including inactive rows they manage).
drop policy if exists "Users can view active providers" on public.service_providers;
create policy "Users can view active providers"
  on public.service_providers for select to authenticated
  using (is_active = true);

drop policy if exists "Admins can view all providers" on public.service_providers;
create policy "Admins can view all providers"
  on public.service_providers for select to authenticated
  using (public.is_admin());

drop policy if exists "Users can view active data plans" on public.data_plans;
create policy "Users can view active data plans"
  on public.data_plans for select to authenticated
  using (is_active = true);

drop policy if exists "Admins can view all data plans" on public.data_plans;
create policy "Admins can view all data plans"
  on public.data_plans for select to authenticated
  using (public.is_admin());

drop policy if exists "Users can view active networks" on public.network_services;
create policy "Users can view active networks"
  on public.network_services for select to authenticated
  using (is_active = true);

drop policy if exists "Admins can view all networks" on public.network_services;
create policy "Admins can view all networks"
  on public.network_services for select to authenticated
  using (public.is_admin());

-- referrals: visible to both sides of the relationship.
drop policy if exists "Users can view referrals they are part of" on public.referrals;
create policy "Users can view referrals they are part of"
  on public.referrals for select to authenticated
  using (auth.uid() = referrer_id or auth.uid() = referred_id);

drop policy if exists "Admins can view all referrals" on public.referrals;
create policy "Admins can view all referrals"
  on public.referrals for select to authenticated
  using (public.is_admin());

-- referral_rewards: recipients see their own rewards.
drop policy if exists "Users can view their own rewards" on public.referral_rewards;
create policy "Users can view their own rewards"
  on public.referral_rewards for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Admins can view all rewards" on public.referral_rewards;
create policy "Admins can view all rewards"
  on public.referral_rewards for select to authenticated
  using (public.is_admin());

-- notifications: full self-service on your own rows (read, mark read,
-- delete). Creating notifications is a server-side job.
drop policy if exists "Users can view their own notifications" on public.notifications;
create policy "Users can view their own notifications"
  on public.notifications for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Users can update their own notifications" on public.notifications;
create policy "Users can update their own notifications"
  on public.notifications for update to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "Users can delete their own notifications" on public.notifications;
create policy "Users can delete their own notifications"
  on public.notifications for delete to authenticated
  using (auth.uid() = user_id);

-- support_tickets: users create and manage their own; admins can read
-- all and update status.
drop policy if exists "Users can view their own tickets" on public.support_tickets;
create policy "Users can view their own tickets"
  on public.support_tickets for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Users can create their own tickets" on public.support_tickets;
create policy "Users can create their own tickets"
  on public.support_tickets for insert to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "Users can update their own tickets" on public.support_tickets;
create policy "Users can update their own tickets"
  on public.support_tickets for update to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "Admins can view all tickets" on public.support_tickets;
create policy "Admins can view all tickets"
  on public.support_tickets for select to authenticated
  using (public.is_admin());

drop policy if exists "Admins can update all tickets" on public.support_tickets;
create policy "Admins can update all tickets"
  on public.support_tickets for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- admin_users: you may read your own admin row (so the admin app can
-- check "am I an admin, and what role?"); admins can read all rows.
-- Rows are created/deleted only via SQL or service-role tooling.
drop policy if exists "Users can view their own admin record" on public.admin_users;
create policy "Users can view their own admin record"
  on public.admin_users for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Admins can view all admin users" on public.admin_users;
create policy "Admins can view all admin users"
  on public.admin_users for select to authenticated
  using (public.is_admin());

-- admin_activity_logs: admins can READ the audit trail. There is no
-- INSERT/UPDATE/DELETE policy for any client role — entries are
-- written by server code (service role) and can never be edited or
-- deleted through the API. Append-only by policy.
drop policy if exists "Admins can view activity logs" on public.admin_activity_logs;
create policy "Admins can view activity logs"
  on public.admin_activity_logs for select to authenticated
  using (public.is_admin());

-- system_settings: readable by any signed-in user (public config like
-- the platform name and referral amount — never secrets); only admins
-- can change values through the API.
drop policy if exists "Users can view system settings" on public.system_settings;
create policy "Users can view system settings"
  on public.system_settings for select to authenticated
  using (true);

drop policy if exists "Admins can update system settings" on public.system_settings;
create policy "Admins can update system settings"
  on public.system_settings for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- ----------------------------------------------------------------------------
-- 9. Table privileges (RLS above is the row-level gatekeeper; these
--    grants are the table-level gate. service_role = trusted server
--    code only, it bypasses RLS by design.)
-- ----------------------------------------------------------------------------
grant select, update on public.profiles to authenticated;
grant select on public.user_wallets to authenticated;
grant select on public.wallet_ledger to authenticated;
grant select on public.transactions to authenticated;
grant select on public.payment_records to authenticated;
grant select on public.airtime_transactions to authenticated;
grant select on public.data_transactions to authenticated;
grant select on public.service_providers to authenticated;
grant select on public.data_plans to authenticated;
grant select on public.network_services to authenticated;
grant select on public.referrals to authenticated;
grant select on public.referral_rewards to authenticated;
grant select, update, delete on public.notifications to authenticated;
grant select, insert, update on public.support_tickets to authenticated;
grant select on public.admin_users to authenticated;
grant select on public.admin_activity_logs to authenticated;
grant select, update on public.system_settings to authenticated;

grant all on all tables in schema public to service_role;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.owns_transaction(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 10. Seed data (idempotent — safe to re-run)
-- ----------------------------------------------------------------------------
insert into public.network_services (code, display_name)
values
  ('MTN', 'MTN'),
  ('AIRTEL', 'Airtel'),
  ('GLO', 'Glo'),
  ('9MOBILE', '9mobile')
on conflict (code) do nothing;

insert into public.system_settings (key, value)
values
  ('platform_name', '"Zentra"'::jsonb),
  ('currency', '"NGN"'::jsonb),
  ('referral_reward_amount', '100'::jsonb),
  ('min_funding_amount', '100'::jsonb)
on conflict (key) do nothing;

-- NOTE: data_plans is intentionally left EMPTY. Real plans and prices
-- arrive from the chosen VTU provider in Phase 7 — seeding invented
-- prices here would put fake products in front of real customers.

commit;
