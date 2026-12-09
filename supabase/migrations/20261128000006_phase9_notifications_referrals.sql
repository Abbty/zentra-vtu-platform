-- =====================================================================
-- Zentra — Phase 9 migration: notifications + referral rewards
-- =====================================================================
-- Two features go live here, both driven by database triggers so no
-- event can be missed by a forgetful caller:
--
-- 1. NOTIFICATIONS — rows appear in public.notifications when:
--      * a wallet is credited (funding / admin credit / referral
--        reward)          -> AFTER INSERT trigger on wallet_ledger
--      * a purchase succeeds or fails
--                           -> AFTER UPDATE trigger on transactions
--      * a new account is created (welcome message)
--                           -> AFTER INSERT trigger on profiles
--    Refund credits do NOT notify on their own: the failed-purchase
--    notification already tells the user they were refunded.
--
-- 2. REFERRAL REWARDS — when a referred user completes their FIRST
--    successful purchase, the referrer is paid the amount in
--    system_settings.referral_reward_amount (default ₦100):
--      * a referral_rewards row (status 'paid') records it,
--      * engine_credit_wallet pays it with the idempotent reference
--        'REFREWARD-<referred user id>' so it can never pay twice,
--      * the ledger trigger above turns the credit into a
--        notification for the referrer.
--    Paying on first PURCHASE (not on signup) is deliberate: it makes
--    fake-signup farming worthless.
--
-- All functions are security definer (they run with the owner's
-- rights) because the writers here are other server functions and
-- triggers, not end users. Clients still cannot insert notifications
-- or rewards: no grants or policies for that are added.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Helper: insert one notification.
-- ---------------------------------------------------------------------
create or replace function public.notify_user(
  p_user_id uuid,
  p_title text,
  p_body text,
  p_type text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notifications (user_id, title, body, type)
  values (p_user_id, p_title, p_body, p_type);
end;
$$;

revoke execute on function public.notify_user(uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function public.notify_user(uuid, text, text, text)
  to service_role;

-- ---------------------------------------------------------------------
-- 1a. Wallet-credit notifications (from the ledger).
-- ---------------------------------------------------------------------
create or replace function public.trg_fn_notify_on_ledger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_amount text := '₦' || trim(to_char(new.amount, 'FM999,999,990.00'));
begin
  if new.type = 'credit' then
    if new.source = 'funding' then
      perform public.notify_user(
        new.user_id,
        'Wallet funded',
        'Your Zentra wallet was credited with ' || v_amount || '.',
        'funding'
      );
    elsif new.source = 'referral_reward' then
      perform public.notify_user(
        new.user_id,
        'Referral reward',
        'You earned ' || v_amount ||
          ' because a friend you invited made their first purchase.',
        'promo'
      );
    elsif new.source = 'admin_adjustment' then
      perform public.notify_user(
        new.user_id,
        'Wallet credited',
        'Your Zentra wallet was credited with ' || v_amount || '.',
        'funding'
      );
    end if;
    -- 'refund' credits intentionally skip: the failed-purchase
    -- notification (below) already covers them.
  end if;
  return new;
end;
$$;

drop trigger if exists trg_notify_on_ledger on public.wallet_ledger;
create trigger trg_notify_on_ledger
  after insert on public.wallet_ledger
  for each row execute function public.trg_fn_notify_on_ledger();

-- ---------------------------------------------------------------------
-- 1b. Purchase outcome notifications (from transaction status).
-- ---------------------------------------------------------------------
create or replace function public.trg_fn_notify_on_transaction()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_amount text := '₦' || trim(to_char(new.amount, 'FM999,999,990.00'));
  v_what   text := coalesce(new.description, new.service_type);
begin
  if new.status = 'successful' then
    perform public.notify_user(
      new.user_id,
      'Purchase successful',
      v_what || ' — ' || v_amount || ' completed successfully.',
      'transaction'
    );
  elsif new.status = 'failed' then
    perform public.notify_user(
      new.user_id,
      'Purchase failed',
      v_what || ' — ' || v_amount ||
        ' could not be completed. Your wallet was refunded.',
      'transaction'
    );
  end if;
  return new;
end;
$$;

drop trigger if exists trg_notify_on_transaction on public.transactions;
create trigger trg_notify_on_transaction
  after update on public.transactions
  for each row
  when (old.status is distinct from new.status
        and new.status in ('successful', 'failed'))
  execute function public.trg_fn_notify_on_transaction();

-- ---------------------------------------------------------------------
-- 1c. Welcome notification for new accounts.
-- ---------------------------------------------------------------------
create or replace function public.trg_fn_welcome_notification()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.notify_user(
    new.id,
    'Welcome to Zentra',
    'Your account is ready. Fund your wallet to buy airtime, data '
      || 'and more — everything digital, one place.',
    'system'
  );
  return new;
end;
$$;

drop trigger if exists trg_welcome_notification on public.profiles;
create trigger trg_welcome_notification
  after insert on public.profiles
  for each row execute function public.trg_fn_welcome_notification();

-- ---------------------------------------------------------------------
-- 2. Referral reward on the referred user's first successful purchase.
-- ---------------------------------------------------------------------
create or replace function public.trg_fn_referral_reward()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_referral_id uuid;
  v_referrer_id uuid;
  v_amount      numeric;
  v_setting     jsonb;
begin
  -- Who referred this buyer? (referrals.referred_id is unique.)
  select r.id, r.referrer_id
    into v_referral_id, v_referrer_id
  from public.referrals r
  where r.referred_id = new.user_id;

  if v_referrer_id is null then
    return new;  -- not a referred user
  end if;

  -- Already rewarded for this referral? Never pay twice.
  if exists (
    select 1 from public.referral_rewards
    where referral_id = v_referral_id
  ) then
    return new;
  end if;

  -- First successful purchase only: no OTHER successful transaction
  -- may exist for this buyer.
  if exists (
    select 1 from public.transactions t
    where t.user_id = new.user_id
      and t.status = 'successful'
      and t.id <> new.id
  ) then
    return new;
  end if;

  -- Reward amount from settings (jsonb number), default ₦100.
  select value into v_setting
  from public.system_settings
  where key = 'referral_reward_amount';
  v_amount := coalesce(nullif(v_setting #>> '{}', '')::numeric, 100);
  if v_amount <= 0 then
    return new;  -- rewards switched off
  end if;

  insert into public.referral_rewards (referral_id, user_id, amount, status)
  values (v_referral_id, v_referrer_id, v_amount, 'paid');

  -- Pay into the referrer's wallet through the engine. The reference
  -- is unique per referred user, so even a re-run cannot double-pay.
  -- (The ledger trigger turns this credit into a notification.)
  perform public.engine_credit_wallet(
    v_referrer_id,
    v_amount,
    'REFREWARD-' || new.user_id::text,
    'referral_reward',
    'Referral reward — your invited friend made a first purchase'
  );

  return new;
end;
$$;

drop trigger if exists trg_referral_reward on public.transactions;
create trigger trg_referral_reward
  after update on public.transactions
  for each row
  when (old.status is distinct from new.status
        and new.status = 'successful')
  execute function public.trg_fn_referral_reward();
