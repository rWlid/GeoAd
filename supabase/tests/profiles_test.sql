-- Checks the profile locks on the demo accounts: customer نورة (0534445566)
-- and seller أبو فهد (0551234567), plus a brand-new account made here
-- with a random phone number nobody uses.
-- Run the whole file at once in the SQL Editor, after the
-- lock_profile_type_and_phone migration.
-- Everything is undone at the end (rollback), so it changes nothing.
-- All checks passed = it ends with no error. A failed check stops with
-- "CHECK FAILED: ..." saying which one.
begin;

-- Acts as one user: auth.uid() and auth.jwt() read this setting.
create function pg_temp.act_as(who uuid, phone text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object(
    'sub', who, 'role', 'authenticated', 'email', phone || '@phone.geoad.app')::text, true);
$$;

-- Stops everything when a check is false.
create function pg_temp.check(ok boolean, what text) returns void
language plpgsql as $$
begin
  if ok is not true then
    raise exception 'CHECK FAILED: %', what;
  end if;
end $$;

-- Runs a statement as a signed-in app user; it must fail with an error
-- containing [expected].
create function pg_temp.must_fail(statement text, expected text) returns void
language plpgsql as $$
begin
  set local role authenticated;
  execute statement;
  raise exception 'did not fail';
exception when others then
  if position(expected in sqlerrm) = 0 then
    raise exception 'CHECK FAILED: % gave "%", expected "%"',
      statement, sqlerrm, expected;
  end if;
end $$;

-- Runs a statement as a signed-in app user; it must work.
create function pg_temp.must_work(statement text) returns void
language plpgsql as $$
begin
  set local role authenticated;
  execute statement;
  reset role;
end $$;

do $$
declare
  noura uuid := (select profiles.id from profiles where profiles.phone = '0534445566');
  seller uuid := (select profiles.id from profiles where profiles.phone = '0551234567');
  newcomer uuid := gen_random_uuid();
  fresh text; -- a phone number no account uses yet
  other text; -- and a second one
begin
  loop
    fresh := '05' || lpad((floor(random() * 1e8))::bigint::text, 8, '0');
    other := '05' || lpad((floor(random() * 1e8))::bigint::text, 8, '0');
    exit when fresh <> other and not exists (
      select 1 from auth.users where auth.users.email in
        (fresh || '@phone.geoad.app', other || '@phone.geoad.app'))
      and not exists (select 1 from profiles where profiles.phone in (fresh, other));
  end loop;

  perform pg_temp.check(noura is not null and seller is not null,
    'the demo accounts exist');

  -- 1. A customer can't make themselves a store ------------------------------
  perform pg_temp.act_as(noura, '0534445566');
  perform pg_temp.must_fail(
    'update profiles set is_business = true where id = auth.uid()',
    'account_type_locked');
  -- not by emptying the name first either
  perform pg_temp.must_fail(
    'update profiles set name = '''' where id = auth.uid()',
    'name_required');
  -- and so still can't add a branch or an ad
  perform pg_temp.must_fail(
    'insert into locations (owner, name, type) values (auth.uid(), ''x'', ''mobile'')',
    'row-level security');
  perform pg_temp.must_fail(
    'insert into ads (owner, title, is_active) values (auth.uid(), ''xx'', true)',
    'row-level security');

  -- 2. A store can't make itself a customer either ----------------------------
  perform pg_temp.act_as(seller, '0551234567');
  perform pg_temp.must_fail(
    'update profiles set is_business = false where id = auth.uid()',
    'account_type_locked');

  -- 3. Nobody changes their phone or email ------------------------------------
  perform pg_temp.act_as(noura, '0534445566');
  perform pg_temp.must_fail(
    'update profiles set phone = ''0599999999'' where id = auth.uid()',
    'permission denied');
  perform pg_temp.must_fail(
    'update profiles set email = ''x@x.x'' where id = auth.uid()',
    'permission denied');

  -- 4. What stays allowed: editing my name, store name and logo ---------------
  perform pg_temp.must_work(
    'update profiles set name = ''نورة م'' where id = auth.uid()');
  perform pg_temp.act_as(seller, '0551234567');
  perform pg_temp.must_work(
    'update profiles set business_name = ''متجر تجربة'', business_logo = null where id = auth.uid()');

  -- 5. A new account: its own phone only, a customer until onboarding ---------
  insert into auth.users (id, email) values (newcomer, fresh || '@phone.geoad.app');
  perform pg_temp.act_as(newcomer, fresh);
  -- someone else's number: refused
  perform pg_temp.must_fail(
    format('insert into profiles (id, phone) values (%L, %L)', newcomer, other),
    'row-level security');
  -- a store straight away, skipping onboarding: refused
  perform pg_temp.must_fail(
    format('insert into profiles (id, phone, is_business) values (%L, %L, true)', newcomer, fresh),
    'row-level security');
  -- what the sign-in screen does: works
  perform pg_temp.must_work(
    format('insert into profiles (id, phone, email) values (%L, %L, %L)',
           newcomer, fresh, fresh || '@phone.geoad.app'));

  -- onboarding picks "store" while the name is still empty: allowed, once
  perform pg_temp.must_work(
    'update profiles set name = ''جديد'', is_business = true, business_name = ''متجر جديد'' where id = auth.uid()');
  perform pg_temp.check(
    (select is_business from profiles where id = newcomer),
    'onboarding can still choose store');
  perform pg_temp.must_fail(
    'update profiles set is_business = false where id = auth.uid()',
    'account_type_locked');

  raise notice 'all profile checks passed';
end $$;

rollback;
