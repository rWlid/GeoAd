-- Ordering: one order = one branch of one store, pickup only.
-- The app can only READ these tables. Every change goes through the
-- functions below, so the rules (5-minute deadlines, stock, escrow,
-- handover code) can never be skipped.

-- 1. Tables ----------------------------------------------------------------

create table public.orders (
  id bigint generated always as identity primary key,
  customer uuid not null default auth.uid()
    references public.profiles(id) on delete cascade,
  -- restrict: a branch that has orders can't be deleted, so no order
  -- (and no held money) can disappear
  location_id bigint not null
    references public.locations(id) on delete restrict,
  status text not null default 'pending' check (status in
    ('pending', 'accepted', 'paid', 'done', 'rejected', 'cancelled', 'expired')),
  total numeric not null check (total >= 0),
  -- where the money is: none (not paid yet), held (GeoAd keeps it),
  -- released (given to the seller), refunded (back to the customer)
  escrow text not null default 'none'
    check (escrow in ('none', 'held', 'released', 'refunded')),
  created_at timestamptz not null default now(),
  accept_by timestamptz not null default now() + interval '5 minutes',
  pay_by timestamptz, -- set when the seller accepts
  paid_at timestamptz,
  handed_at timestamptz
);

create table public.order_items (
  order_id bigint not null references public.orders(id) on delete cascade,
  -- no link to products on purpose: name and price are copied at order
  -- time, so editing or deleting the product never changes this order
  product_id bigint not null,
  name text not null,
  price numeric not null,
  quantity int not null check (quantity > 0),
  primary key (order_id, product_id)
);

-- The handover code is in its own table so that ONLY the customer can
-- read it. Why the customer holds the code: the code is the key that
-- releases the money to the seller, so the seller must not have it. The
-- customer gives it only when the order is in their hand, and the seller
-- typing it proves the customer was there in person.
create table public.order_codes (
  order_id bigint primary key references public.orders(id) on delete cascade,
  code text not null check (code ~ '^[0-9]{4}$')
);

-- One row per message. Only the kind is stored; the app builds the
-- Arabic text, so all wording lives in one Dart function.
create table public.notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  order_id bigint not null references public.orders(id) on delete cascade,
  kind text not null check (kind in
    ('placed', 'accepted', 'rejected', 'paid', 'cancelled', 'done', 'expired')),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index on public.orders (location_id);
create index on public.orders (customer);
create index on public.notifications (user_id);

-- 2. Who can read what (no insert/update/delete policies) ----------------

alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.order_codes enable row level security;
alter table public.notifications enable row level security;

create policy "customer or branch owner read orders"
on public.orders for select to authenticated
using (
  orders.customer = auth.uid()
  or exists (select 1 from locations
             where locations.id = orders.location_id
               and locations.owner = auth.uid())
);

create policy "customer or branch owner read order items"
on public.order_items for select to authenticated
using (
  exists (select 1 from orders, locations
          where orders.id = order_items.order_id
            and locations.id = orders.location_id
            and (orders.customer = auth.uid() or locations.owner = auth.uid()))
);

-- The customer only. The seller never reads this table.
create policy "customer reads the handover code"
on public.order_codes for select to authenticated
using (
  exists (select 1 from orders
          where orders.id = order_codes.order_id
            and orders.customer = auth.uid())
);

create policy "users read their notifications"
on public.notifications for select to authenticated
using (notifications.user_id = auth.uid());

create policy "users mark their notifications read"
on public.notifications for update to authenticated
using (notifications.user_id = auth.uid())
with check (notifications.user_id = auth.uid());

-- The app may change only is_read, no other column.
revoke update on public.notifications from authenticated, anon;
grant update (is_read) on public.notifications to authenticated;

-- 3. Functions -------------------------------------------------------------
-- Each one locks the order row first ("for update"), so two actions on
-- the same order (e.g. cancel and accept) can't happen at the same moment.
-- Errors are short English words the app turns into Arabic.

-- Sends one step's message to both sides: the customer and the branch owner.
create function public.notify_both(the_order_id bigint, the_kind text)
returns void language sql security definer set search_path = public as $$
  insert into notifications (user_id, order_id, kind)
  select orders.customer, orders.id, the_kind
  from orders where orders.id = the_order_id
  union all
  select locations.owner, orders.id, the_kind
  from orders, locations
  where orders.id = the_order_id and locations.id = orders.location_id;
$$;

-- Customer: places an order. items = [{"product_id": 5, "quantity": 2}, ...]
create function public.place_order(branch_id bigint, items jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  new_order_id bigint;
  item record;
  product record;
begin
  -- not from my own store
  if exists (select 1 from locations
             where locations.id = branch_id and locations.owner = auth.uid()) then
    raise exception 'own_store';
  end if;
  -- at least one product
  if jsonb_array_length(items) = 0 then
    raise exception 'empty_order';
  end if;

  -- the order first; the total is filled in after the items
  insert into orders (customer, location_id, total)
  values (auth.uid(), branch_id, 0)
  returning id into new_order_id;

  for item in
    select * from jsonb_to_recordset(items) as wanted(product_id bigint, quantity int)
  loop
    -- the product must be in an active offer at this branch
    select products.id, products.name, products.price, products.is_service
    into product
    from products, ad_products, ads, ad_locations
    where products.id = item.product_id
      and ad_products.product_id = products.id
      and ads.id = ad_products.ad_id and ads.is_active
      and ad_locations.ad_id = ads.id and ad_locations.location_id = branch_id
    limit 1;
    if not found then
      raise exception 'not_available';
    end if;

    -- enough stock at this branch (a service has no count)
    if not product.is_service and not exists (
      select 1 from product_locations
      where product_locations.product_id = product.id
        and product_locations.location_id = branch_id
        and product_locations.quantity >= item.quantity) then
      raise exception 'out_of_stock';
    end if;

    -- copy name and price, so later product edits don't change this order
    insert into order_items (order_id, product_id, name, price, quantity)
    values (new_order_id, product.id, product.name, product.price, item.quantity);
  end loop;

  update orders
  set total = (select sum(order_items.price * order_items.quantity)
               from order_items where order_items.order_id = new_order_id)
  where orders.id = new_order_id;

  perform notify_both(new_order_id, 'placed');
  return new_order_id;
end $$;

-- Seller: accepts or rejects a new order, within its 5 minutes.
create function public.respond_order(the_order_id bigint, accept boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
begin
  select * into the_order from orders where orders.id = the_order_id for update;
  -- only the branch owner
  if not exists (select 1 from locations
                 where locations.id = the_order.location_id
                   and locations.owner = auth.uid()) then
    raise exception 'not_allowed';
  end if;
  -- too late (even if the clock job hasn't run yet)
  if the_order.status = 'expired'
     or (the_order.status = 'pending' and now() > the_order.accept_by) then
    raise exception 'expired';
  end if;
  -- only a new order
  if the_order.status <> 'pending' then
    raise exception 'wrong_status';
  end if;

  if accept then
    -- accepted: the customer now has 5 minutes to pay
    update orders set status = 'accepted', pay_by = now() + interval '5 minutes'
    where orders.id = the_order_id;
    perform notify_both(the_order_id, 'accepted');
  else
    update orders set status = 'rejected' where orders.id = the_order_id;
    perform notify_both(the_order_id, 'rejected');
  end if;
end $$;

-- Customer: pays (simulated). Takes the stock and holds the money.
create function public.pay_order(the_order_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
  item record;
begin
  select * into the_order from orders where orders.id = the_order_id for update;
  -- only the customer
  if the_order.customer is distinct from auth.uid() then
    raise exception 'not_allowed';
  end if;
  -- too late (even if the clock job hasn't run yet)
  if the_order.status = 'expired'
     or (the_order.status = 'accepted' and now() > the_order.pay_by) then
    raise exception 'expired';
  end if;
  -- only an accepted order
  if the_order.status <> 'accepted' then
    raise exception 'wrong_status';
  end if;

  -- take the stock now, one product at a time (services have no count).
  -- "quantity >= wanted" means the stock can never go below 0.
  for item in
    select order_items.product_id, order_items.quantity
    from order_items, products
    where order_items.order_id = the_order_id
      and products.id = order_items.product_id
      and not products.is_service
  loop
    update product_locations
    set quantity = product_locations.quantity - item.quantity
    where product_locations.product_id = item.product_id
      and product_locations.location_id = the_order.location_id
      and product_locations.quantity >= item.quantity;
    -- not enough left: stop. The whole function is one transaction,
    -- so every stock change above is undone too.
    if not found then
      raise exception 'out_of_stock';
    end if;
  end loop;

  -- the money is now held by GeoAd, not given to the seller
  update orders set status = 'paid', escrow = 'held', paid_at = now()
  where orders.id = the_order_id;
  -- the 4-digit handover code, readable by the customer only
  insert into order_codes (order_id, code)
  values (the_order_id, lpad(floor(random() * 10000)::int::text, 4, '0'));

  perform notify_both(the_order_id, 'paid');
end $$;

-- Customer: cancels any time before handover. If paid: refund + stock back.
create function public.cancel_order(the_order_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
begin
  select * into the_order from orders where orders.id = the_order_id for update;
  -- only the customer
  if the_order.customer is distinct from auth.uid() then
    raise exception 'not_allowed';
  end if;
  -- only an open order (not done, rejected, cancelled or expired)
  if the_order.status not in ('pending', 'accepted', 'paid') then
    raise exception 'wrong_status';
  end if;

  if the_order.status = 'paid' then
    -- put the stock back (services have no count)
    update product_locations
    set quantity = product_locations.quantity + order_items.quantity
    from order_items, products
    where order_items.order_id = the_order_id
      and products.id = order_items.product_id
      and not products.is_service
      and product_locations.product_id = order_items.product_id
      and product_locations.location_id = the_order.location_id;
    -- the held money goes back to the customer
    update orders set status = 'cancelled', escrow = 'refunded'
    where orders.id = the_order_id;
  else
    update orders set status = 'cancelled' where orders.id = the_order_id;
  end if;

  perform notify_both(the_order_id, 'cancelled');
end $$;

-- Seller: types the customer's code at pickup. Right code = done, and the
-- held money is released to the seller (this is what raises the balance).
create function public.confirm_handover(the_order_id bigint, the_code text)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
begin
  select * into the_order from orders where orders.id = the_order_id for update;
  -- only the branch owner
  if not exists (select 1 from locations
                 where locations.id = the_order.location_id
                   and locations.owner = auth.uid()) then
    raise exception 'not_allowed';
  end if;
  -- only a paid order
  if the_order.status <> 'paid' then
    raise exception 'wrong_status';
  end if;
  -- the code must match the customer's code
  if not exists (select 1 from order_codes
                 where order_codes.order_id = the_order_id
                   and order_codes.code = the_code) then
    raise exception 'wrong_code';
  end if;

  update orders set status = 'done', escrow = 'released', handed_at = now()
  where orders.id = the_order_id;
  perform notify_both(the_order_id, 'done');
end $$;

-- The clock job: closes every order whose seller didn't accept, or whose
-- customer didn't pay, within 5 minutes, and tells both sides.
create function public.expire_late_orders()
returns void language plpgsql security definer set search_path = public as $$
declare
  late_id bigint;
begin
  for late_id in
    update orders set status = 'expired'
    where (orders.status = 'pending' and now() > orders.accept_by)
       or (orders.status = 'accepted' and now() > orders.pay_by)
    returning orders.id
  loop
    perform notify_both(late_id, 'expired');
  end loop;
end $$;

-- 4. Who can call what -----------------------------------------------------

-- The five steps: signed-in users only.
revoke execute on function
  public.place_order(bigint, jsonb),
  public.respond_order(bigint, boolean),
  public.pay_order(bigint),
  public.cancel_order(bigint),
  public.confirm_handover(bigint, text)
from public, anon;
grant execute on function
  public.place_order(bigint, jsonb),
  public.respond_order(bigint, boolean),
  public.pay_order(bigint),
  public.cancel_order(bigint),
  public.confirm_handover(bigint, text)
to authenticated;

-- Helpers: nobody from the app.
revoke execute on function
  public.notify_both(bigint, text),
  public.expire_late_orders()
from public, anon, authenticated;

-- 5. The clock job (pg_cron) -----------------------------------------------
-- Every 30 seconds the database runs expire_late_orders(), like a shop
-- closing the till at a fixed time.
create extension if not exists pg_cron;
select cron.schedule('expire-late-orders', '30 seconds',
                     'select public.expire_late_orders()');
