-- ============================================================================
-- Zentra — Phase 5 wallet engine TEST SCRIPT
-- File: tests/wallet_engine_test.sql
--
-- HOW TO RUN:
--   1. Apply the Phase 5 migration first
--      (supabase/migrations/20261128000002_phase5_wallet_engine.sql).
--   2. Create the engine test user via the Auth API / app sign-up with
--      the email:  abdullahiabduljalal90+zentraengine@gmail.com
--      (the Phase 4 signup trigger creates its profile + ₦0 wallet).
--   3. Paste THIS file into the Supabase SQL Editor and run it.
--      The editor runs as postgres, which may execute the
--      service-role-only engine functions — exactly like the Edge
--      Functions do with the service-role key.
--
-- IMPORTANT:
--   * Do NOT wrap this script in BEGIN/COMMIT. Each engine call is
--     its own atomic transaction; the insufficient-funds step must be
--     free to return without aborting later steps.
--   * Run it ONCE against a FRESH test user. The references are
--     fixed (TEST-*), so a second run exercises the idempotency
--     paths instead ('duplicate' / 'already_settled') and the
--     expected balances below no longer apply.
--   * Every step SELECTs the engine's jsonb result — compare each
--     output with the EXPECTED note above it.
-- ============================================================================

-- The test user, looked up by email in every step below:
--   (select id from auth.users
--     where email = 'abdullahiabduljalal90+zentraengine@gmail.com')

-- Sanity: the test user and its empty wallet must exist.
-- EXPECTED: one row, balance 0.00.
select u.email, w.balance, w.currency
from auth.users u
join public.user_wallets w on w.user_id = u.id
where u.email = 'abdullahiabduljalal90+zentraengine@gmail.com';

-- ----------------------------------------------------------------------------
-- STEP 1 — Credit ₦1,000 (ref TEST-CR-001)
-- EXPECTED: {"status":"credited", "balance_before":0.00, "balance_after":1000.00}
-- ----------------------------------------------------------------------------
select public.engine_credit_wallet(
  (select id from auth.users where email = 'abdullahiabduljalal90+zentraengine@gmail.com'),
  1000, 'TEST-CR-001', 'funding', 'Phase 5 engine test credit'
) as step_1_credit;

-- ----------------------------------------------------------------------------
-- STEP 2 — SAME credit again (idempotency)
-- EXPECTED: {"status":"duplicate", "balance_after":1000.00} — no double credit.
-- ----------------------------------------------------------------------------
select public.engine_credit_wallet(
  (select id from auth.users where email = 'abdullahiabduljalal90+zentraengine@gmail.com'),
  1000, 'TEST-CR-001', 'funding', 'Phase 5 engine test credit'
) as step_2_credit_duplicate;

-- ----------------------------------------------------------------------------
-- STEP 3 — Debit ₦400 (ref TEST-DB-001)
-- EXPECTED: {"status":"debited", "balance_before":1000.00, "balance_after":600.00}
-- ----------------------------------------------------------------------------
select public.engine_debit_wallet(
  (select id from auth.users where email = 'abdullahiabduljalal90+zentraengine@gmail.com'),
  400, 'TEST-DB-001', 'other', 'Phase 5 engine test debit'
) as step_3_debit;

-- ----------------------------------------------------------------------------
-- STEP 4 — Debit ₦9,999 the wallet does not have (ref TEST-DB-002)
-- EXPECTED: {"status":"insufficient_funds", "balance":600.00}
--           and NO ledger row for TEST-DB-002 (checked in step 4b).
-- ----------------------------------------------------------------------------
select public.engine_debit_wallet(
  (select id from auth.users where email = 'abdullahiabduljalal90+zentraengine@gmail.com'),
  9999, 'TEST-DB-002', 'other', 'Phase 5 engine test overdraft attempt'
) as step_4_debit_insufficient;

-- STEP 4b — EXPECTED: 0 rows for TEST-DB-002.
select count(*) as step_4b_ledger_rows_for_test_db_002
from public.wallet_ledger
where reference = 'TEST-DB-002';

-- ----------------------------------------------------------------------------
-- STEP 5 — Purchase debit ₦200 airtime (ref TEST-PUR-001)
-- EXPECTED: {"status":"debited", "transaction_status":"pending",
--            "balance_before":600.00, "balance_after":400.00}
-- ----------------------------------------------------------------------------
select public.engine_purchase_debit(
  (select id from auth.users where email = 'abdullahiabduljalal90+zentraengine@gmail.com'),
  200, 'TEST-PUR-001', 'airtime', '08030001111', 'MTN',
  'Phase 5 engine test airtime purchase'
) as step_5_purchase_debit;

-- ----------------------------------------------------------------------------
-- STEP 6 — Settle TEST-PUR-001 as FAILED (provider 'test')
-- EXPECTED: {"status":"refunded", "transaction_status":"failed",
--            "balance_after":600.00}
--           + a refund ledger row with reference TEST-PUR-001-RF.
-- ----------------------------------------------------------------------------
select public.engine_settle_purchase(
  'TEST-PUR-001', false, 'test'
) as step_6_settle_failed_refunds;

-- ----------------------------------------------------------------------------
-- STEP 7 — Settle TEST-PUR-001 AGAIN (idempotency)
-- EXPECTED: {"status":"already_settled", "transaction_status":"failed"}
--           Balance must stay 600.00 — no second refund.
-- ----------------------------------------------------------------------------
select public.engine_settle_purchase(
  'TEST-PUR-001', false, 'test'
) as step_7_settle_again;

-- ----------------------------------------------------------------------------
-- STEP 8 — Purchase ₦100 (ref TEST-PUR-002) and settle SUCCESSFUL
-- EXPECTED: debit {"status":"debited", "balance_after":500.00}
--           settle {"status":"successful", "transaction_status":"successful"}
--           Balance stays 500.00 after a successful settle.
-- ----------------------------------------------------------------------------
select public.engine_purchase_debit(
  (select id from auth.users where email = 'abdullahiabduljalal90+zentraengine@gmail.com'),
  100, 'TEST-PUR-002', 'airtime', '08030001111', 'MTN',
  'Phase 5 engine test successful purchase'
) as step_8a_purchase_debit;

select public.engine_settle_purchase(
  'TEST-PUR-002', true, 'test'
) as step_8b_settle_success;

-- ----------------------------------------------------------------------------
-- STEP 9 — Reverse the successful TEST-PUR-002
-- EXPECTED: {"status":"reversed", "transaction_status":"reversed",
--            "balance_after":600.00}
--           + a refund ledger row with reference TEST-PUR-002-RV.
-- ----------------------------------------------------------------------------
select public.engine_reverse_purchase(
  'TEST-PUR-002', 'Phase 5 engine test reversal'
) as step_9_reverse;

-- ============================================================================
-- FINAL VERIFICATION — read these three outputs carefully.
-- ============================================================================

-- FINAL 1 — Wallet balance. EXPECTED: 600.00 NGN.
select w.balance as final_balance_expected_600, w.currency
from public.user_wallets w
join auth.users u on u.id = w.user_id
where u.email = 'abdullahiabduljalal90+zentraengine@gmail.com';

-- FINAL 2 — Every ledger row for the test user, oldest first.
-- EXPECTED (6 rows, balance chain 0 -> 1000 -> 600 -> 400 -> 600 -> 500 -> 600):
--   credit 1000.00  TEST-CR-001      balance_after 1000.00
--   debit   400.00  TEST-DB-001      balance_after  600.00
--   debit   200.00  TEST-PUR-001     balance_after  400.00
--   credit  200.00  TEST-PUR-001-RF  balance_after  600.00  (source 'refund')
--   debit   100.00  TEST-PUR-002     balance_after  500.00
--   credit  100.00  TEST-PUR-002-RV  balance_after  600.00  (source 'refund')
-- (No row for TEST-DB-002 — the overdraft attempt left no trace in
-- the ledger, only its returned jsonb.)
select type, amount, balance_before, balance_after, reference, source, created_at
from public.wallet_ledger
where user_id = (select id from auth.users where email = 'abdullahiabduljalal90+zentraengine@gmail.com')
order by created_at, reference;

-- FINAL 3 — The two purchase transactions.
-- EXPECTED: TEST-PUR-001 status 'failed'  (settled as failed + refunded)
--           TEST-PUR-002 status 'reversed' (succeeded, then reversed)
select reference, service_type, amount, status, provider, created_at, updated_at
from public.transactions
where user_id = (select id from auth.users where email = 'abdullahiabduljalal90+zentraengine@gmail.com')
order by created_at;
