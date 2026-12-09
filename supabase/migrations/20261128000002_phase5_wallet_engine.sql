-- ============================================================================
-- Zentra — Phase 5 wallet & transaction engine (Supabase / PostgreSQL)
-- File: supabase/migrations/20261128000002_phase5_wallet_engine.sql
--
-- HOW TO RUN: paste this whole file into the Supabase SQL Editor (after
-- the Phase 4 schema) and run it once, top to bottom. Guards
-- (IF NOT EXISTS / CREATE OR REPLACE) make it safe to re-run.
--
-- ARCHITECTURE:
-- * The transactional core lives HERE, in PostgreSQL functions. Each
--   engine function is a single SQL function call, so it executes
--   inside one database transaction: it either completes fully or
--   changes nothing. There is no partial wallet state.
-- * Edge Functions (supabase/functions/) are the authenticated API
--   layer. They verify the caller's JWT and then call these engine
--   functions with the service-role key.
-- * Clients NEVER call the engine functions directly: EXECUTE is
--   revoked from public / anon / authenticated and granted only to
--   service_role. The app's own client can only READ its money rows
--   (Phase 4 RLS) and manage its transaction PIN (section 2 below).
--
-- ENGINE RULES (enforced by every function below):
-- * Idempotency — wallet_ledger.reference and transactions.reference
--   are UNIQUE (Phase 4). Repeating a call with the same reference
--   returns the original outcome ({status:'duplicate', ...}) and
--   changes nothing. A retry can never double-credit or double-debit.
-- * Locking — every money movement first locks the user's wallet row
--   (SELECT ... FOR UPDATE), so concurrent operations on one wallet
--   are serialised and balance_before/balance_after always chain.
-- * No negative balances — debits check the locked balance first and
--   return {status:'insufficient_funds'} WITHOUT any change.
-- * Business outcomes are returned as jsonb ({status: ...}); RAISE is
--   reserved for invalid input (amount <= 0, missing wallet, unknown
--   reference) — caller bugs, not customer situations.
-- * Refunds are credits with a derived unique reference:
--   settle-failure -> <reference>-RF, reversal -> <reference>-RV,
--   both with source 'refund'. Derived references make refunds
--   idempotent for free.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. Transaction PIN storage (hash only — a PIN is never stored in
--    plain text, and the hash never leaves the database: profiles RLS
--    lets a user read their own row, but nothing in the app displays
--    this column, and Phase 10 will column-lock it if needed.)
-- ----------------------------------------------------------------------------
create extension if not exists "pgcrypto"; -- crypt() / gen_salt() (Phase 4 guard, repeated for safety)

alter table public.profiles
  add column if not exists transaction_pin_hash text;

-- ----------------------------------------------------------------------------
-- 2. Transaction PIN functions (called with the user's own JWT)
-- ----------------------------------------------------------------------------

-- set_transaction_pin(p_pin): sets or replaces the CALLER's PIN.
-- Only ever touches auth.uid()'s own profile row.
create or replace function public.set_transaction_pin(p_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'not authenticated';
  end if;
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then
    raise exception 'PIN must be exactly 4 digits';
  end if;

  update public.profiles
  set transaction_pin_hash = crypt(p_pin, gen_salt('bf'))
  where id = v_user_id;

  if not found then
    raise exception 'profile not found for current user';
  end if;

  return jsonb_build_object('ok', true);
end;
$$;

-- has_transaction_pin(): true when the CALLER has set a PIN.
create or replace function public.has_transaction_pin()
returns boolean
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  v_hash text;
begin
  if auth.uid() is null then
    return false;
  end if;
  select transaction_pin_hash into v_hash
  from public.profiles
  where id = auth.uid();
  return v_hash is not null;
end;
$$;

-- verify_transaction_pin(p_user_id, p_pin): INTERNAL, server-side only.
-- Takes an explicit user id because service-role calls have no
-- auth.uid() — the Edge Function passes the id it verified from the
-- caller's JWT. Granted to service_role ONLY (see section 5): if app
-- clients could call this, they could brute-force a 4-digit PIN
-- against the API. Verification must stay behind the Edge Function,
-- where Phase 10 adds rate limiting.
create or replace function public.verify_transaction_pin(
  p_user_id uuid,
  p_pin text
)
returns boolean
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  v_hash text;
begin
  if p_pin is null then
    return false;
  end if;
  select transaction_pin_hash into v_hash
  from public.profiles
  where id = p_user_id;
  if v_hash is null then
    return false;
  end if;
  return v_hash = crypt(p_pin, v_hash);
end;
$$;

-- ----------------------------------------------------------------------------
-- 3. Engine: plain wallet credit / debit
-- ----------------------------------------------------------------------------

-- engine_credit_wallet: idempotent credit.
-- Used by: payment webhooks (Phase 6, source 'funding'), admin funding
-- (source 'admin_adjustment'), referral rewards (Phase 9) and refunds
-- (source 'refund', called by the settle/reverse functions below).
create or replace function public.engine_credit_wallet(
  p_user_id uuid,
  p_amount numeric,
  p_reference text,
  p_source text,
  p_description text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing      public.wallet_ledger%rowtype;
  v_balance_before numeric;
  v_balance_after  numeric;
begin
  -- Invalid input = caller bug: raise.
  if p_amount is null or p_amount <= 0 then
    raise exception 'amount must be greater than zero';
  end if;
  if p_reference is null or btrim(p_reference) = '' then
    raise exception 'reference is required';
  end if;

  -- Idempotency: this reference already moved money — report the
  -- original outcome and change nothing.
  select * into v_existing
  from public.wallet_ledger
  where reference = p_reference;

  if found then
    if v_existing.user_id <> p_user_id then
      raise exception 'reference % already used by another wallet', p_reference;
    end if;
    return jsonb_build_object(
      'status', 'duplicate',
      'reference', p_reference,
      'balance_after', v_existing.balance_after
    );
  end if;

  -- Lock the wallet row: concurrent movements on this wallet queue
  -- behind us, so balance_before/after always chain correctly.
  select balance into v_balance_before
  from public.user_wallets
  where user_id = p_user_id
  for update;

  if not found then
    raise exception 'wallet not found for user %', p_user_id;
  end if;

  v_balance_after := v_balance_before + p_amount;

  -- The unique constraint on reference is the second line of defence:
  -- if a concurrent call with the same reference slipped past the
  -- check above, this insert fails and the whole call rolls back.
  insert into public.wallet_ledger (
    user_id, type, amount, balance_before, balance_after,
    reference, source, description
  ) values (
    p_user_id, 'credit', p_amount, v_balance_before, v_balance_after,
    p_reference, p_source, p_description
  );

  update public.user_wallets
  set balance = v_balance_after
  where user_id = p_user_id;

  return jsonb_build_object(
    'status', 'credited',
    'reference', p_reference,
    'balance_before', v_balance_before,
    'balance_after', v_balance_after
  );
end;
$$;

-- engine_debit_wallet: idempotent debit with an insufficient-funds
-- guard. Same shape as the credit; used for non-purchase debits.
-- (Purchases use engine_purchase_debit below, which also maintains
-- the transactions row.)
create or replace function public.engine_debit_wallet(
  p_user_id uuid,
  p_amount numeric,
  p_reference text,
  p_source text,
  p_description text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing       public.wallet_ledger%rowtype;
  v_balance_before numeric;
  v_balance_after  numeric;
begin
  if p_amount is null or p_amount <= 0 then
    raise exception 'amount must be greater than zero';
  end if;
  if p_reference is null or btrim(p_reference) = '' then
    raise exception 'reference is required';
  end if;

  select * into v_existing
  from public.wallet_ledger
  where reference = p_reference;

  if found then
    if v_existing.user_id <> p_user_id then
      raise exception 'reference % already used by another wallet', p_reference;
    end if;
    return jsonb_build_object(
      'status', 'duplicate',
      'reference', p_reference,
      'balance_after', v_existing.balance_after
    );
  end if;

  select balance into v_balance_before
  from public.user_wallets
  where user_id = p_user_id
  for update;

  if not found then
    raise exception 'wallet not found for user %', p_user_id;
  end if;

  -- Business outcome, not an error: return cleanly, change nothing.
  if v_balance_before < p_amount then
    return jsonb_build_object(
      'status', 'insufficient_funds',
      'reference', p_reference,
      'balance', v_balance_before
    );
  end if;

  v_balance_after := v_balance_before - p_amount;

  insert into public.wallet_ledger (
    user_id, type, amount, balance_before, balance_after,
    reference, source, description
  ) values (
    p_user_id, 'debit', p_amount, v_balance_before, v_balance_after,
    p_reference, p_source, p_description
  );

  update public.user_wallets
  set balance = v_balance_after
  where user_id = p_user_id;

  return jsonb_build_object(
    'status', 'debited',
    'reference', p_reference,
    'balance_before', v_balance_before,
    'balance_after', v_balance_after
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 4. Engine: purchase lifecycle (debit -> settle / reverse)
-- ----------------------------------------------------------------------------

-- engine_purchase_debit: atomically create the transaction (pending)
-- and debit the wallet. On insufficient funds the transaction is
-- still recorded — as 'failed' — but NO ledger entry is written and
-- the balance is untouched: the customer was never charged.
create or replace function public.engine_purchase_debit(
  p_user_id uuid,
  p_amount numeric,
  p_reference text,
  p_service_type text,
  p_beneficiary text,
  p_network text,
  p_description text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing_tx    public.transactions%rowtype;
  v_balance_before numeric;
  v_balance_after  numeric;
  v_source         text;
  v_tx_id          uuid;
begin
  if p_amount is null or p_amount <= 0 then
    raise exception 'amount must be greater than zero';
  end if;
  if p_reference is null or btrim(p_reference) = '' then
    raise exception 'reference is required';
  end if;
  if p_service_type not in ('airtime', 'data', 'electricity', 'cable', 'exam', 'funding', 'other') then
    raise exception 'invalid service_type %', p_service_type;
  end if;

  -- Idempotency at the transaction level: a retry with the same
  -- reference reports the existing transaction, whatever its state.
  select * into v_existing_tx
  from public.transactions
  where reference = p_reference;

  if found then
    if v_existing_tx.user_id <> p_user_id then
      raise exception 'reference % already used by another user', p_reference;
    end if;
    return jsonb_build_object(
      'status', 'duplicate',
      'reference', p_reference,
      'transaction_status', v_existing_tx.status
    );
  end if;

  -- Lock the wallet before deciding anything about money.
  select balance into v_balance_before
  from public.user_wallets
  where user_id = p_user_id
  for update;

  if not found then
    raise exception 'wallet not found for user %', p_user_id;
  end if;

  -- Ledger source naming follows the Phase 4 convention.
  v_source := case p_service_type
    when 'airtime' then 'airtime_purchase'
    when 'data' then 'data_purchase'
    else p_service_type
  end;

  insert into public.transactions (
    user_id, reference, service_type, amount, status,
    beneficiary, network, description
  ) values (
    p_user_id, p_reference, p_service_type, p_amount, 'pending',
    p_beneficiary, p_network, p_description
  )
  returning id into v_tx_id;

  if v_balance_before < p_amount then
    -- Record the failed attempt, charge nothing.
    update public.transactions
    set status = 'failed'
    where id = v_tx_id;

    return jsonb_build_object(
      'status', 'insufficient_funds',
      'reference', p_reference,
      'transaction_status', 'failed',
      'balance', v_balance_before
    );
  end if;

  v_balance_after := v_balance_before - p_amount;

  insert into public.wallet_ledger (
    user_id, type, amount, balance_before, balance_after,
    reference, source, description
  ) values (
    p_user_id, 'debit', p_amount, v_balance_before, v_balance_after,
    p_reference, v_source, p_description
  );

  update public.user_wallets
  set balance = v_balance_after
  where user_id = p_user_id;

  return jsonb_build_object(
    'status', 'debited',
    'reference', p_reference,
    'transaction_status', 'pending',
    'balance_before', v_balance_before,
    'balance_after', v_balance_after
  );
end;
$$;

-- engine_settle_purchase: called after the VTU provider answers
-- (Phase 7). Success -> transaction 'successful'. Failure ->
-- transaction 'failed' AND an automatic refund credit, so a customer
-- is never left charged for an undelivered service. Settling an
-- already-settled transaction is a safe no-op (idempotent).
create or replace function public.engine_settle_purchase(
  p_reference text,
  p_success boolean,
  p_provider text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tx     public.transactions%rowtype;
  v_refund jsonb;
begin
  if p_success is null then
    raise exception 'p_success is required';
  end if;

  select * into v_tx
  from public.transactions
  where reference = p_reference
  for update;

  if not found then
    raise exception 'transaction not found for reference %', p_reference;
  end if;

  -- Idempotency: only a 'pending' transaction can settle.
  if v_tx.status <> 'pending' then
    return jsonb_build_object(
      'status', 'already_settled',
      'reference', p_reference,
      'transaction_status', v_tx.status
    );
  end if;

  if p_success then
    update public.transactions
    set status = 'successful',
        provider = coalesce(p_provider, provider)
    where id = v_tx.id;

    return jsonb_build_object(
      'status', 'successful',
      'reference', p_reference,
      'transaction_status', 'successful'
    );
  end if;

  -- Failure: mark failed, then refund in full. The refund goes
  -- through engine_credit_wallet with the derived reference
  -- '<reference>-RF', which makes the refund itself idempotent.
  update public.transactions
  set status = 'failed',
      provider = coalesce(p_provider, provider)
  where id = v_tx.id;

  v_refund := public.engine_credit_wallet(
    v_tx.user_id,
    v_tx.amount,
    p_reference || '-RF',
    'refund',
    'Refund for failed transaction ' || p_reference
  );

  return jsonb_build_object(
    'status', 'refunded',
    'reference', p_reference,
    'transaction_status', 'failed',
    'balance_after', (v_refund ->> 'balance_after')::numeric
  );
end;
$$;

-- engine_reverse_purchase: undo a SUCCESSFUL purchase (e.g. provider
-- later reports the delivery was clawed back, or an admin reverses a
-- mistaken delivery). Marks the transaction 'reversed' and credits
-- the wallet back with derived reference '<reference>-RV'.
create or replace function public.engine_reverse_purchase(
  p_reference text,
  p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tx     public.transactions%rowtype;
  v_refund jsonb;
begin
  select * into v_tx
  from public.transactions
  where reference = p_reference
  for update;

  if not found then
    raise exception 'transaction not found for reference %', p_reference;
  end if;

  -- Idempotency: reversing twice changes nothing the second time.
  if v_tx.status = 'reversed' then
    return jsonb_build_object(
      'status', 'already_reversed',
      'reference', p_reference,
      'transaction_status', 'reversed'
    );
  end if;

  -- Business outcome: only successful purchases can be reversed.
  -- (Pending ones settle; failed ones were already refunded.)
  if v_tx.status <> 'successful' then
    return jsonb_build_object(
      'status', 'not_reversible',
      'reference', p_reference,
      'transaction_status', v_tx.status
    );
  end if;

  update public.transactions
  set status = 'reversed'
  where id = v_tx.id;

  v_refund := public.engine_credit_wallet(
    v_tx.user_id,
    v_tx.amount,
    p_reference || '-RV',
    'refund',
    'Reversal of ' || p_reference ||
      coalesce(': ' || nullif(btrim(p_reason), ''), '')
  );

  return jsonb_build_object(
    'status', 'reversed',
    'reference', p_reference,
    'transaction_status', 'reversed',
    'balance_after', (v_refund ->> 'balance_after')::numeric
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 5. Privileges — the engine is server-only; PIN setup is user-facing.
--    (PostgreSQL grants EXECUTE to PUBLIC by default, so revoke first.)
-- ----------------------------------------------------------------------------
revoke execute on function public.set_transaction_pin(text) from public, anon;
revoke execute on function public.has_transaction_pin() from public, anon;
grant execute on function public.set_transaction_pin(text) to authenticated;
grant execute on function public.has_transaction_pin() to authenticated;

revoke execute on function public.verify_transaction_pin(uuid, text) from public, anon, authenticated;
grant execute on function public.verify_transaction_pin(uuid, text) to service_role;

revoke execute on function public.engine_credit_wallet(uuid, numeric, text, text, text) from public, anon, authenticated;
revoke execute on function public.engine_debit_wallet(uuid, numeric, text, text, text) from public, anon, authenticated;
revoke execute on function public.engine_purchase_debit(uuid, numeric, text, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.engine_settle_purchase(text, boolean, text) from public, anon, authenticated;
revoke execute on function public.engine_reverse_purchase(text, text) from public, anon, authenticated;

grant execute on function public.engine_credit_wallet(uuid, numeric, text, text, text) to service_role;
grant execute on function public.engine_debit_wallet(uuid, numeric, text, text, text) to service_role;
grant execute on function public.engine_purchase_debit(uuid, numeric, text, text, text, text, text) to service_role;
grant execute on function public.engine_settle_purchase(text, boolean, text) to service_role;
grant execute on function public.engine_reverse_purchase(text, text) to service_role;

commit;
