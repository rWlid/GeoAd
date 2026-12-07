-- Deleting an account, and deleting a branch that frees its number.
--
-- An order is open while it waits (pending, accepted, paid) or its money is
-- still held (also while a dispute is open). Neither delete runs over an
-- open order: it fails with 'open_orders', which the app turns into Arabic.

-- 1. A buyer who deletes the account leaves the store its sales -------------
-- The order stays with no customer, so the store's balance and stats keep it.
alter table public.orders alter column customer drop not null;
alter table public.orders drop constraint orders_customer_fkey;
alter table public.orders add constraint orders_customer_fkey
  foreign key (customer) references public.profiles(id) on delete set null;

-- 2. A deleted branch that has past orders is only marked deleted -------------
-- Its orders keep their branch name. The app hides marked branches.
alter table public.locations add column deleted_at timestamptz;

-- 3. Is an order of this branch still open? -----------------------------------
create function public.branch_has_open_orders(p_branch bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from orders
    where orders.location_id = p_branch
      and (orders.status in ('pending', 'accepted', 'paid') or orders.escrow = 'held'));
$$;
revoke execute on function public.branch_has_open_orders(bigint) from public, anon, authenticated;

-- 4. Releasing a branch's number ---------------------------------------------
-- move_chats: the chats one account answered go to another. A customer can
-- have one chat with each seller, so when the other already has one with
-- that customer, the messages move into it.
create function public.move_chats(p_from uuid, p_to uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  chat record;
  target bigint;
begin
  for chat in select id, customer from chats where seller = p_from loop
    select id into target from chats where seller = p_to and customer = chat.customer;
    if target is null then
      update chats set seller = p_to where id = chat.id;
    else
      update messages set chat_id = target where chat_id = chat.id;
      delete from chats where id = chat.id;
    end if;
  end loop;
end $$;
revoke execute on function public.move_chats(uuid, uuid) from public, anon, authenticated;

-- The account that signed in with the branch's number (see
-- claim_branch_account) gets its name emptied, so on its next opening it
-- fills the onboarding form like any new account and can pick فرد or متجر.
-- Only an account still named after the branch, not a person who had an
-- account of their own before. Its chats for the branch go back to the owner.
-- lock_profile_type lets this one update through.
create or replace function public.lock_profile_type()
returns trigger language plpgsql as $$
begin
  if auth.uid() is null
     or current_setting('geoad.release_runner', true) = 'on' then
    return new; -- the SQL Editor / service role / release_branch_runner
  end if;
  if coalesce(trim(old.name), '') <> '' then
    if coalesce(trim(new.name), '') = '' then
      raise exception 'name_required';
    end if;
    if new.is_business is distinct from old.is_business then
      raise exception 'account_type_locked';
    end if;
  end if;
  return new;
end $$;

create function public.release_branch_runner(p_branch bigint)
returns void language plpgsql security definer set search_path = public as $$
declare
  runner uuid;
  owner_id uuid;
begin
  select profiles.id, locations.owner into runner, owner_id
  from locations
  join profiles owners on owners.id = locations.owner
  join profiles on profiles.phone = coalesce(locations.driver_phone, locations.phone)
  where locations.id = p_branch
    and profiles.id <> locations.owner
    and not profiles.is_business
    and profiles.name = left(coalesce(nullif(trim(owners.business_name), ''),
                                      nullif(trim(owners.name), ''), 'متجر')
                             || ' – ' || locations.name, 40)
  limit 1;
  if runner is null then
    return;
  end if;
  perform move_chats(runner, owner_id);
  perform set_config('geoad.release_runner', 'on', true);
  update profiles set name = '' where profiles.id = runner;
  perform set_config('geoad.release_runner', 'off', true);
end $$;
revoke execute on function public.release_branch_runner(bigint) from public, anon, authenticated;

-- 5. Deleting a branch (حذف الفرع) -------------------------------------------
-- Only its owner, and only with no open order. It frees its number, then:
-- with no orders at all it is deleted; with past orders it is marked
-- deleted, loses its number, ads, products and hours, and its old orders
-- go to the owner.
create function public.delete_branch(p_branch bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from locations
                 where id = p_branch and owner = auth.uid() and deleted_at is null) then
    raise exception 'not_found';
  end if;
  if branch_has_open_orders(p_branch) then
    raise exception 'open_orders';
  end if;
  perform release_branch_runner(p_branch);
  if not exists (select 1 from orders where location_id = p_branch) then
    delete from locations where id = p_branch;
    return;
  end if;
  delete from ad_locations where location_id = p_branch;
  delete from product_locations where location_id = p_branch;
  delete from branch_hours where location_id = p_branch;
  update locations
  set deleted_at = now(), phone = null, driver_phone = null
  where id = p_branch;
end $$;
revoke execute on function public.delete_branch(bigint) from public, anon;
grant execute on function public.delete_branch(bigint) to authenticated;

-- 6. Deleting my account (حذف الحساب) ----------------------------------------
-- Not while an order of mine is open: one I placed, or one of a branch I own
-- or run. Then:
-- - my branches free their numbers, and their past orders go with them;
-- - chats I answered for a store's branch go back to that store;
-- - my orders as a buyer stay with the stores, with no customer;
-- - deleting the sign-in deletes my profile and everything under it, so
--   the number can sign up again as a new account.
create function public.delete_my_account()
returns void language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  my_phone text;
  branch bigint;
begin
  if me is null then
    raise exception 'not_signed_in';
  end if;
  select phone into my_phone from profiles where id = me;
  if exists (
    select 1 from orders
    where (orders.status in ('pending', 'accepted', 'paid') or orders.escrow = 'held')
      and (orders.customer = me
           or orders.location_id in (select id from locations where owner = me)
           or branch_runner(orders.location_id) = me)) then
    raise exception 'open_orders';
  end if;

  -- my branches
  for branch in select id from locations where owner = me loop
    perform release_branch_runner(branch);
  end loop;
  delete from orders where location_id in (select id from locations where owner = me);

  -- a branch I run: its chats go back to its owner
  perform move_chats(me, locations.owner)
  from locations
  where coalesce(locations.driver_phone, locations.phone) = my_phone
    and locations.owner <> me and locations.deleted_at is null
  order by locations.created_at
  limit 1;

  delete from auth.users where id = me;
end $$;
revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
