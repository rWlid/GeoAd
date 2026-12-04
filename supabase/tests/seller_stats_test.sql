-- Checks seller_stats() on the demo accounts: seller أبو فهد
-- (0551234567) and customer نورة (0534445566, not a store).
-- Run the whole file at once in the SQL Editor, after the seller_stats
-- migration. Everything is undone at the end (rollback), so it changes
-- nothing. All checks passed = it ends with no error. A failed check
-- stops with "CHECK FAILED: ..." saying which one.
begin;

-- Stops everything when a check is false.
create function pg_temp.check(ok boolean, what text) returns void
language plpgsql as $$
begin
  if ok is not true then
    raise exception 'CHECK FAILED: %', what;
  end if;
end $$;

-- A saved seller_stats answer (see "Ask as ..." below).
create function pg_temp.saved(name text) returns json language sql as $$
  select current_setting('test.' || name)::json;
$$;

-- Adds up a json list of numbers, e.g. by_day.
create function pg_temp.total(numbers json) returns numeric language sql as $$
  select coalesce(sum(value::numeric), 0) from json_array_elements_text(numbers);
$$;

-- 1. One completed order where أبو فهد is the CUSTOMER, at another
-- store's branch. RLS lets him read it, but it is not his sale, so the
-- checks below fail if seller_stats counts it.
insert into orders (customer, location_id, status, total, escrow)
select profiles.id, locations.id, 'done', 777, 'released'
from profiles, locations
where profiles.phone = '0551234567'
  and locations.owner <> profiles.id
limit 1;

-- 2. Ask as أبو فهد, through RLS like the app (auth.uid() reads the
-- claims). The answers are saved as settings, read back below.
select set_config('request.jwt.claims',
  (select json_build_object('sub', profiles.id)::text
   from profiles where profiles.phone = '0551234567'), true);
-- one of his branches that has a completed order, for the one-branch check
select set_config('test.branch',
  (select orders.location_id::text from orders, locations, profiles
   where locations.id = orders.location_id
     and profiles.id = locations.owner
     and profiles.phone = '0551234567'
     and orders.status = 'done'
   limit 1), true);
set local role authenticated;
select set_config('test.all_time', seller_stats(null)::text, true),
       set_config('test.week', seller_stats(7)::text, true),
       set_config('test.one_branch',
         seller_stats(null, current_setting('test.branch')::bigint)::text, true);
reset role;

-- 3. Compare with counts by hand over his branches' orders.
select pg_temp.check(
  (pg_temp.saved('all_time')->>'done')::int =
  (select count(*) from orders, locations, profiles
   where locations.id = orders.location_id
     and profiles.id = locations.owner
     and profiles.phone = '0551234567'
     and orders.status = 'done'),
  'done = my branches'' completed orders (my order as a customer left out)');

select pg_temp.check(
  (pg_temp.saved('all_time')->>'sales')::numeric =
  (select coalesce(sum(orders.total), 0) from orders, locations, profiles
   where locations.id = orders.location_id
     and profiles.id = locations.owner
     and profiles.phone = '0551234567'
     and orders.status = 'done'),
  'sales = the money of my branches'' completed orders');

select pg_temp.check(
  (pg_temp.saved('all_time')->>'not_done')::int =
  (select count(*) from orders, locations, profiles
   where locations.id = orders.location_id
     and profiles.id = locations.owner
     and profiles.phone = '0551234567'
     and orders.status in ('rejected', 'cancelled', 'expired')),
  'not_done = my rejected, cancelled and expired orders');

select pg_temp.check(
  pg_temp.saved('all_time')->'top_products'->0->>'name' =
  (select order_items.name from orders, locations, profiles, order_items
   where locations.id = orders.location_id
     and profiles.id = locations.owner
     and profiles.phone = '0551234567'
     and orders.status = 'done'
     and order_items.order_id = orders.id
   group by order_items.name
   order by sum(order_items.quantity) desc,
            sum(order_items.price * order_items.quantity) desc
   limit 1),
  'the top product = the most pieces sold');

select pg_temp.check(
  json_array_length(pg_temp.saved('all_time')->'by_day') = 7
  and pg_temp.total(pg_temp.saved('all_time')->'by_day') =
      (pg_temp.saved('all_time')->>'done')::int,
  'the 7 days add up to done');

select pg_temp.check(
  json_array_length(pg_temp.saved('all_time')->'by_hour') = 24
  and pg_temp.total(pg_temp.saved('all_time')->'by_hour') =
      (pg_temp.saved('all_time')->>'done')::int,
  'the 24 hours add up to done');

select pg_temp.check(
  (select sum((value->>'sales')::numeric)
   from json_array_elements(pg_temp.saved('all_time')->'by_date')) =
  (pg_temp.saved('all_time')->>'sales')::numeric,
  'the days of by_date add up to sales');

select pg_temp.check(
  json_array_length(pg_temp.saved('week')->'by_date') = 7,
  'seller_stats(7) has exactly 7 days');

select pg_temp.check(
  (select sum((value->>'sales')::numeric)
   from json_array_elements(pg_temp.saved('all_time')->'by_branch')) =
  (pg_temp.saved('all_time')->>'sales')::numeric,
  'the branches of by_branch add up to sales');

select pg_temp.check(
  json_array_length(pg_temp.saved('all_time')->'by_branch') =
  (select count(*) from locations, profiles
   where locations.owner = profiles.id and profiles.phone = '0551234567'),
  'by_branch lists every one of my branches, even with 0 sales');

select pg_temp.check(
  (pg_temp.saved('one_branch')->>'done')::int =
  (select count(*) from orders
   where orders.location_id = current_setting('test.branch')::bigint
     and orders.status = 'done')
  and (pg_temp.saved('one_branch')->>'sales')::numeric =
  (select coalesce(sum(orders.total), 0) from orders
   where orders.location_id = current_setting('test.branch')::bigint
     and orders.status = 'done'),
  'seller_stats(null, branch) counts only that branch''s orders');

-- 4. Ask as نورة: she has no branches, so everything is 0 or empty
-- (her own orders as a customer are left out).
select set_config('request.jwt.claims',
  (select json_build_object('sub', profiles.id)::text
   from profiles where profiles.phone = '0534445566'), true);
set local role authenticated;
select set_config('test.customer', seller_stats(null)::text, true);
reset role;

select pg_temp.check(
  (pg_temp.saved('customer')->>'done')::int = 0
  and (pg_temp.saved('customer')->>'sales')::numeric = 0
  and (pg_temp.saved('customer')->>'not_done')::int = 0
  and pg_temp.total(pg_temp.saved('customer')->'by_day') = 0
  and pg_temp.total(pg_temp.saved('customer')->'by_hour') = 0
  and json_array_length(pg_temp.saved('customer')->'by_date') = 0
  and json_array_length(pg_temp.saved('customer')->'top_products') = 0,
  'a customer with no branches gets only zeros');

rollback;
