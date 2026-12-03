-- Checks the admin rules on the demo accounts: seller أبو فهد
-- (0551234567), customer نورة (0534445566) and the admin (0500000000).
-- Run the whole file at once in the SQL Editor, after the admin migration.
-- Everything is undone at the end (rollback), so it changes nothing.
-- All checks passed = it ends with no error. A failed check stops with
-- "CHECK FAILED: ..." saying which one.
begin;

-- Acts as one user: auth.uid() reads this setting.
create function pg_temp.act_as(who uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', who)::text, true);
$$;

-- Stops everything when a check is false.
create function pg_temp.check(ok boolean, what text) returns void
language plpgsql as $$
begin
  if ok is not true then
    raise exception 'CHECK FAILED: %', what;
  end if;
end $$;

-- Runs a statement that must fail with this error word.
create function pg_temp.must_fail(statement text, expected text) returns void
language plpgsql as $$
begin
  execute statement;
  raise exception 'did not fail';
exception when others then
  if sqlerrm <> expected then
    raise exception 'CHECK FAILED: % gave "%", expected "%"',
      statement, sqlerrm, expected;
  end if;
end $$;

-- Does [who] see this ad? Reads as a signed-in app user, so the ads read
-- policy applies (the SQL Editor's own user would see every row).
create function pg_temp.sees_ad(who uuid, the_ad bigint) returns boolean
language plpgsql as $$
declare
  seen boolean;
begin
  perform pg_temp.act_as(who);
  set local role authenticated;
  seen := exists (select 1 from public.ads where ads.id = the_ad);
  reset role;
  return seen;
end $$;

-- Places one of [the_product] at [the_branch], has the seller accept it
-- and the customer pay it. Returns the paid order.
create function pg_temp.paid_order(the_customer uuid, the_seller uuid,
                                   the_branch bigint, the_product bigint)
returns bigint language plpgsql as $$
declare
  the_order bigint;
begin
  perform pg_temp.act_as(the_customer);
  the_order := place_order(the_branch, jsonb_build_array(
    jsonb_build_object('product_id', the_product, 'quantity', 1)));
  perform pg_temp.act_as(the_seller);
  perform respond_order(the_order, true);
  perform pg_temp.act_as(the_customer);
  perform pay_order(the_order);
  return the_order;
end $$;

do $$
declare
  the_seller uuid := (select profiles.id from profiles
                      where profiles.phone like '%551234567');
  the_customer uuid := (select profiles.id from profiles
                        where profiles.phone like '%534445566');
  the_admin uuid := (select profiles.id from profiles
                     where profiles.phone = '0500000000');
  the_branch bigint;
  the_product bigint;
  the_ad bigint;
  the_order bigint;
  the_dispute bigint;
  the_code text;
  stock_before int;
  report json;
begin
  perform pg_temp.check(
    the_seller is not null and the_customer is not null and the_admin is not null,
    'demo accounts found (sign in once with 0500000000)');
  -- the admin row, in case the seed hasn't run yet (undone by the rollback)
  insert into admins (user_id) values (the_admin) on conflict do nothing;
  -- start clean for these two
  delete from blocked_users
  where blocked_users.user_id in (the_seller, the_customer);

  -- a product of the seller with 2+ in stock, in an active ad at that branch
  select product_locations.location_id, products.id, ads.id
  into the_branch, the_product, the_ad
  from product_locations, products, ad_products, ads, ad_locations
  where products.id = product_locations.product_id
    and not products.is_service
    and product_locations.quantity >= 2
    and ad_products.product_id = products.id
    and ads.id = ad_products.ad_id
    and ads.is_active
    and ads.owner = the_seller
    and ad_locations.ad_id = ads.id
    and ad_locations.location_id = product_locations.location_id
  limit 1;
  perform pg_temp.check(the_product is not null,
                        'the seller has a product (2+ in stock) in an active ad');
  delete from hidden_ads where hidden_ads.ad_id = the_ad;

  -- 1. a normal user can't call any admin function ------------------------
  perform pg_temp.act_as(the_customer);
  perform pg_temp.must_fail('select admin_report()', 'not_allowed');
  perform pg_temp.must_fail(
    format('select set_user_blocked(%L, true)', the_seller), 'not_allowed');
  perform pg_temp.must_fail(
    format('select set_ad_hidden(%s, true)', the_ad), 'not_allowed');
  perform pg_temp.must_fail('select resolve_dispute(0, true, null)', 'not_allowed');

  -- 2. the admin gets the numbers, and can't block an admin ---------------
  perform pg_temp.act_as(the_admin);
  report := admin_report();
  perform pg_temp.check(
    (report->>'users_all')::int > 0 and (report->>'money_held') is not null,
    'admin_report returns numbers');
  perform pg_temp.must_fail(
    format('select set_user_blocked(%L, true)', the_admin), 'not_allowed');

  -- 3. a blocked seller's ads: hidden from others, not from them or admin --
  perform set_user_blocked(the_seller, true);
  perform pg_temp.check(not pg_temp.sees_ad(the_customer, the_ad),
                        'a blocked seller''s ad is hidden from customers');
  perform pg_temp.check(pg_temp.sees_ad(the_seller, the_ad),
                        'a blocked seller still sees their own ad');
  perform pg_temp.check(pg_temp.sees_ad(the_admin, the_ad),
                        'the admin sees a blocked seller''s ad');
  perform pg_temp.act_as(the_admin);
  perform set_user_blocked(the_seller, false);
  perform pg_temp.check(pg_temp.sees_ad(the_customer, the_ad),
                        'unblocking shows the ad again');

  -- 4. a blocked customer can't order or write -----------------------------
  perform pg_temp.act_as(the_admin);
  perform set_user_blocked(the_customer, true);
  perform pg_temp.act_as(the_customer);
  perform pg_temp.must_fail(
    format('select place_order(%s, %L)', the_branch,
           jsonb_build_array(jsonb_build_object('product_id', the_product, 'quantity', 1))),
    'blocked');
  perform pg_temp.must_fail(
    format('select start_chat(%L, %L)', the_seller, 'hi'), 'blocked');
  perform pg_temp.must_fail('select send_message(0, ''hi'')', 'blocked');
  perform pg_temp.act_as(the_admin);
  perform set_user_blocked(the_customer, false);

  -- 5. a hidden ad: hidden from customers and can't be ordered -------------
  -- the product can be in more than one ad at this branch: hide them all
  perform set_ad_hidden(ad_locations.ad_id, true)
  from ad_products, ad_locations
  where ad_products.product_id = the_product
    and ad_locations.ad_id = ad_products.ad_id
    and ad_locations.location_id = the_branch;
  perform pg_temp.check(not pg_temp.sees_ad(the_customer, the_ad),
                        'a hidden ad is hidden from customers');
  perform pg_temp.check(pg_temp.sees_ad(the_seller, the_ad),
                        'the seller still sees their hidden ad');
  perform pg_temp.act_as(the_customer);
  perform pg_temp.must_fail(
    format('select place_order(%s, %L)', the_branch,
           jsonb_build_array(jsonb_build_object('product_id', the_product, 'quantity', 1))),
    'not_available');
  perform pg_temp.act_as(the_admin);
  perform set_ad_hidden(ad_locations.ad_id, false)
  from ad_products, ad_locations
  where ad_products.product_id = the_product
    and ad_locations.ad_id = ad_products.ad_id
    and ad_locations.location_id = the_branch;

  -- 6. dispute → refund ----------------------------------------------------
  -- not on an order that isn't paid yet
  perform pg_temp.act_as(the_customer);
  the_order := place_order(the_branch, jsonb_build_array(
    jsonb_build_object('product_id', the_product, 'quantity', 1)));
  perform pg_temp.must_fail(
    format('select open_dispute(%s, %L, null)', the_order, 'other'), 'wrong_status');

  -- open it on a paid order
  the_order := pg_temp.paid_order(the_customer, the_seller, the_branch, the_product);
  stock_before := (select product_locations.quantity from product_locations
                   where product_locations.product_id = the_product
                     and product_locations.location_id = the_branch);
  perform open_dispute(the_order, 'not_received', '  لم يصل  ');
  perform pg_temp.check(
    (select count(*) from notifications
     where notifications.order_id = the_order and notifications.kind = 'disputed') = 2,
    'opening a dispute notifies both sides');

  -- a 2nd dispute fails; nobody can move the money while it is open
  perform pg_temp.must_fail(
    format('select open_dispute(%s, %L, null)', the_order, 'other'), 'dispute_exists');
  perform pg_temp.must_fail(
    format('select cancel_order(%s, null)', the_order), 'in_dispute');
  the_code := (select order_codes.code from order_codes
               where order_codes.order_id = the_order);
  perform pg_temp.act_as(the_seller);
  perform pg_temp.must_fail(
    format('select confirm_handover(%s, %L)', the_order, the_code), 'in_dispute');

  -- the admin refunds: cancelled, refunded, stock back, both notified
  perform pg_temp.act_as(the_admin);
  the_dispute := (select disputes.id from disputes
                  where disputes.order_id = the_order);
  perform resolve_dispute(the_dispute, true, 'تمت المراجعة');
  perform pg_temp.check(
    (select orders.status = 'cancelled' and orders.escrow = 'refunded'
     from orders where orders.id = the_order),
    'a refund cancels the order and refunds the money');
  perform pg_temp.check(
    (select product_locations.quantity from product_locations
     where product_locations.product_id = the_product
       and product_locations.location_id = the_branch) = stock_before + 1,
    'a refund puts the stock back');
  perform pg_temp.check(
    (select count(*) from notifications
     where notifications.order_id = the_order
       and notifications.kind = 'dispute_refunded') = 2,
    'a refund notifies both sides');
  perform pg_temp.must_fail(
    format('select resolve_dispute(%s, false, null)', the_dispute), 'wrong_status');

  -- 7. dispute → release ---------------------------------------------------
  the_order := pg_temp.paid_order(the_customer, the_seller, the_branch, the_product);
  perform open_dispute(the_order, 'damaged', null);
  perform pg_temp.act_as(the_admin);
  the_dispute := (select disputes.id from disputes
                  where disputes.order_id = the_order);
  perform resolve_dispute(the_dispute, false, null);
  perform pg_temp.check(
    (select orders.status = 'done' and orders.escrow = 'released'
            and orders.handed_at is not null
     from orders where orders.id = the_order),
    'a release makes the order done and gives the money to the seller');
  perform pg_temp.check(
    (select count(*) from notifications
     where notifications.order_id = the_order
       and notifications.kind = 'dispute_released') = 2,
    'a release notifies both sides');

  -- 8. no dispute on a done order ------------------------------------------
  the_order := pg_temp.paid_order(the_customer, the_seller, the_branch, the_product);
  the_code := (select order_codes.code from order_codes
               where order_codes.order_id = the_order);
  perform pg_temp.act_as(the_seller);
  perform confirm_handover(the_order, the_code);
  perform pg_temp.act_as(the_customer);
  perform pg_temp.must_fail(
    format('select open_dispute(%s, %L, null)', the_order, 'other'), 'wrong_status');

  raise notice 'all admin checks passed';
end $$;

rollback;
