-- =====================================================================
-- Zentra — Phase 13 migration: ₦30 first-purchase bonus
-- =====================================================================
-- Aver chose this over a 1% cashback on 2026-12-09: ₦4 cashback on the
-- ₦395 headline plan is too small to attract anyone, while a one-time
-- ₦30 bonus on the FIRST data purchase is a real headline and costs
-- less over a customer's life than a perpetual percentage.
--
-- Design (same trigger pattern as the Phase 9 referral reward, so the
-- bonus pays on every settlement path — purchase, reconcile and
-- provider-callback — exactly once):
--   * AFTER UPDATE trigger on transactions, firing when a transaction
--     becomes 'successful' and it is a DATA purchase.
--   * It pays only when the buyer has no OTHER successful data
--     transaction — i.e. this is genuinely their first data purchase.
--   * Amount comes from system_settings.first_purchase_bonus_amount
--     (default ₦30); setting it to 0 switches the bonus off.
--   * Payment goes through engine_credit_wallet with the idempotent
--     reference 'FIRSTBONUS-<user id>' and ledger source
--     'first_purchase_bonus', so it can never pay twice.
--   * Data only: airtime sells at face value (zero margin), so a
--     bonus on airtime would be a straight loss.
--   * The ledger notification trigger gains a 'first_purchase_bonus'
--     case so the buyer gets a "First purchase bonus" notification.
-- =====================================================================

-- Setting: bonus amount (₦30). Insert only if absent.
insert into public.system_settings (key, value)
values ('first_purchase_bonus_amount', '30'::jsonb)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------
-- Ledger notifications: add the bonus case (full replacement of the
-- Phase 9 function, identical except the new elsif branch).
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
    elsif new.source = 'first_purchase_bonus' then
      perform public.notify_user(
        new.user_id,
        'First purchase bonus',
        'You earned ' || v_amount ||
          ' as a welcome bonus for your first data purchase on Zentra.',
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
    -- notification already covers them.
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------
-- The bonus trigger function.
-- ---------------------------------------------------------------------
create or replace function public.trg_fn_first_purchase_bonus()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_amount  numeric;
  v_setting jsonb;
begin
  -- Data purchases only (airtime has zero margin).
  if new.service_type <> 'data' then
    return new;
  end if;

  -- First successful DATA purchase only: no other successful data
  -- transaction may exist for this buyer.
  if exists (
    select 1 from public.transactions t
    where t.user_id = new.user_id
      and t.service_type = 'data'
      and t.status = 'successful'
      and t.id <> new.id
  ) then
    return new;
  end if;

  -- Bonus amount from settings (jsonb number), default ₦30.
  select value into v_setting
  from public.system_settings
  where key = 'first_purchase_bonus_amount';
  v_amount := coalesce(nullif(v_setting #>> '{}', '')::numeric, 30);
  if v_amount <= 0 then
    return new;  -- bonus switched off
  end if;

  -- Pay through the engine. The reference is unique per user, so
  -- even a re-run can never pay twice. (The ledger trigger turns
  -- this credit into a notification.)
  perform public.engine_credit_wallet(
    new.user_id,
    v_amount,
    'FIRSTBONUS-' || new.user_id::text,
    'first_purchase_bonus',
    'First purchase bonus — welcome to Zentra'
  );

  return new;
end;
$$;

drop trigger if exists trg_first_purchase_bonus on public.transactions;
create trigger trg_first_purchase_bonus
  after update on public.transactions
  for each row
  when (old.status is distinct from new.status
        and new.status = 'successful')
  execute function public.trg_fn_first_purchase_bonus();
