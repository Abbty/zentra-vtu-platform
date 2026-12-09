-- ============================================================================
-- Zentra — Phase 7 fix: PIN functions must find pgcrypto
-- ============================================================================
-- Bug found during Phase 7 live-test preparation (2026-11-28):
-- set_transaction_pin failed through the API with
--   "function gen_salt(unknown) does not exist"
-- Root cause: the Phase 5 functions use unqualified crypt()/gen_salt()
-- with `set search_path = public`, but on Supabase pgcrypto lives in
-- the `extensions` schema. The Phase 5 SQL-editor test passed because
-- that session's search_path included extensions; real API calls
-- (PostgREST) do not. verify_transaction_pin has the same latent bug
-- (crypt), which would have broken every live purchase's PIN check.
--
-- Fix: recreate both functions with schema-qualified calls
-- (extensions.crypt / extensions.gen_salt). Bodies are otherwise
-- identical to Phase 5; CREATE OR REPLACE preserves the grants
-- (set/has -> authenticated, verify -> service_role only).
-- ============================================================================

begin;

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
  set transaction_pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf'))
  where id = v_user_id;

  if not found then
    raise exception 'profile not found for current user';
  end if;

  return jsonb_build_object('ok', true);
end;
$$;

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
  return v_hash = extensions.crypt(p_pin, v_hash);
end;
$$;

commit;
