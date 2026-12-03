-- Admin area: one admin account that sees reports and all orders, blocks
-- users, hides ads and decides disputes.
-- Like orders and messages, the app can only READ the new tables. Every
-- change goes through a small function that checks is_admin() itself, so
-- a hidden button in the app is never the only lock.

-- 1. Tables ----------------------------------------------------------------

-- Who is an admin. A table, not a profiles column: users can update their
-- own profiles row, so a column could be switched on by anyone.
create table public.admins (
  user_id uuid primary key references public.profiles(id) on delete cascade
);

-- Blocked accounts. A table for the same reason as admins.
create table public.blocked_users (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  blocked_at timestamptz not null default now()
);

-- Ads the admin hid. A table, not an ads column: the seller can update
-- every column of their own ad, so they could un-hide it.
create table public.hidden_ads (
  ad_id bigint primary key references public.ads(id) on delete cascade,
  hidden_at timestamptz not null default now()
);

-- A problem the customer reports on a paid order whose money is still
-- held. One per order (unique). While it is open, the money can't move.
create table public.disputes (
  id bigint generated always as identity primary key,
  order_id bigint not null unique
    references public.orders(id) on delete cascade,
  reason text not null
    check (reason in ('not_received', 'different', 'damaged', 'other')),
  note text check (char_length(note) <= 300),
  -- open; refunded = money back to the customer; released = to the seller
  status text not null default 'open'
    check (status in ('open', 'refunded', 'released')),
  admin_note text check (char_length(admin_note) <= 200),
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);

-- The three new notification kinds (the app writes their Arabic text).
alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('placed', 'accepted', 'rejected', 'paid', 'cancelled',
                  'done', 'expired',
                  'disputed', 'dispute_refunded', 'dispute_released'));

-- 2. Small checks used by the policies and functions ----------------------
-- security definer: they read admins, blocked_users and hidden_ads even
-- where the caller can't read those rows.

-- Am I an admin?
create function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where admins.user_id = auth.uid());
$$;

-- Is this user blocked?
create function public.is_blocked(p_user uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from blocked_users where blocked_users.user_id = p_user);
$$;

-- Did the admin hide this ad?
create function public.is_hidden(p_ad bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from hidden_ads where hidden_ads.ad_id = p_ad);
$$;

-- 3. Who can read what (no insert/update/delete policies) ----------------

alter table public.admins enable row level security;
alter table public.blocked_users enable row level security;
alter table public.hidden_ads enable row level security;
alter table public.disputes enable row level security;

-- Each user can only ask "am I an admin?" (the app's gate does this).
create policy "users read their own admin row"
on public.admins for select to authenticated
using (admins.user_id = auth.uid());

create policy "users read their own block, admins read all"
on public.blocked_users for select to authenticated
using (blocked_users.user_id = auth.uid() or is_admin());

-- The seller sees "أخفته الإدارة" on their own ad.
create policy "ad owner or admin read hidden ads"
on public.hidden_ads for select to authenticated
using (
  is_admin()
  or exists (select 1 from ads
             where ads.id = hidden_ads.ad_id and ads.owner = auth.uid())
);

create policy "customer, branch owner or admin read disputes"
on public.disputes for select to authenticated
using (
  is_admin()
  or exists (select 1 from orders, locations
             where orders.id = disputes.order_id
               and locations.id = orders.location_id
               and (orders.customer = auth.uid() or locations.owner = auth.uid()))
);

-- The admin reads every order, its items and every profile (names and
-- phones in the lists). Never order_codes, chats or messages.
create policy "admins read all orders"
on public.orders for select to authenticated using (is_admin());

create policy "admins read all order items"
on public.order_items for select to authenticated using (is_admin());

create policy "admins read all profiles"
on public.profiles for select to authenticated using (is_admin());

-- Ads: my own, or I am the admin, or it isn't hidden and its owner isn't
-- blocked. This alone hides the ad from the map, the store page and the
-- order screen, with no change in the app.
drop policy "signed-in users read ads" on public.ads;
create policy "signed-in users read visible ads"
on public.ads for select to authenticated
using (
  ads.owner = auth.uid()
  or is_admin()
  or (not is_hidden(ads.id) and not is_blocked(ads.owner))
);

-- 4. Admin functions ---------------------------------------------------------
-- Errors are short English words the app turns into Arabic.

-- The numbers for التقارير, in one row. The admin account isn't counted.
create function public.admin_report()
returns json language plpgsql security definer set search_path = public as $$
begin
  -- admins only
  if not is_admin() then
    raise exception 'not_allowed';
  end if;

  return (
    select json_build_object(
      'users_all', user_counts.all_count,
      'users_stores', user_counts.stores,
      'users_customers', user_counts.customers,
      'users_blocked', user_counts.blocked,
      'ads_all', ad_counts.all_count,
      'ads_active', ad_counts.active,
      'ads_hidden', ad_counts.hidden,
      'orders_all', order_counts.all_count,
      'orders_in_progress', order_counts.in_progress,
      'orders_done', order_counts.done,
      'orders_ended', order_counts.ended,
      'disputes_open', dispute_counts.open_count,
      'money_held', order_counts.held,
      'money_released', order_counts.released,
      'money_refunded', order_counts.refunded
    )
    from
      -- users: stores, customers, blocked
      (select count(*) as all_count,
              count(*) filter (where profiles.is_business) as stores,
              count(*) filter (where not profiles.is_business) as customers,
              count(*) filter (where is_blocked(profiles.id)) as blocked
       from profiles
       where not exists (select 1 from admins
                         where admins.user_id = profiles.id)) as user_counts,
      -- ads: active = on by the seller and not hidden by the admin
      (select count(*) as all_count,
              count(*) filter (where ads.is_active and not is_hidden(ads.id)) as active,
              count(*) filter (where is_hidden(ads.id)) as hidden
       from ads) as ad_counts,
      -- orders by status, and the money by where it is now
      (select count(*) as all_count,
              count(*) filter (where orders.status in ('pending', 'accepted', 'paid')) as in_progress,
              count(*) filter (where orders.status = 'done') as done,
              count(*) filter (where orders.status in ('cancelled', 'rejected', 'expired')) as ended,
              coalesce(sum(orders.total) filter (where orders.escrow = 'held'), 0) as held,
              coalesce(sum(orders.total) filter (where orders.escrow = 'released'), 0) as released,
              coalesce(sum(orders.total) filter (where orders.escrow = 'refunded'), 0) as refunded
       from orders) as order_counts,
      -- open disputes
      (select count(*) as open_count
       from disputes where disputes.status = 'open') as dispute_counts
  );
end $$;

-- Admin: blocks or unblocks a user.
create function public.set_user_blocked(p_user uuid, p_block boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- admins only
  if not is_admin() then
    raise exception 'not_allowed';
  end if;
  -- an admin can't be blocked (not even by themself)
  if exists (select 1 from admins where admins.user_id = p_user) then
    raise exception 'not_allowed';
  end if;

  if p_block then
    insert into blocked_users (user_id) values (p_user) on conflict do nothing;
  else
    delete from blocked_users where blocked_users.user_id = p_user;
  end if;
end $$;

-- Admin: hides or shows an ad.
create function public.set_ad_hidden(p_ad bigint, p_hide boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- admins only
  if not is_admin() then
    raise exception 'not_allowed';
  end if;

  if p_hide then
    insert into hidden_ads (ad_id) values (p_ad) on conflict do nothing;
  else
    delete from hidden_ads where hidden_ads.ad_id = p_ad;
  end if;
end $$;

-- 5. Disputes ----------------------------------------------------------------

-- Puts a paid order's stock back at its branch (services have no count).
-- Used by cancel_order and by a refunded dispute, so it is written once.
create function public.return_stock(p_order bigint)
returns void language sql security definer set search_path = public as $$
  update product_locations
  set quantity = product_locations.quantity + order_items.quantity
  from orders, order_items, products
  where orders.id = p_order
    and order_items.order_id = orders.id
    and products.id = order_items.product_id
    and not products.is_service
    and product_locations.product_id = order_items.product_id
    and product_locations.location_id = orders.location_id;
$$;

-- Customer: reports a problem on a paid order whose money is still held.
create function public.open_dispute(p_order bigint, p_reason text, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
begin
  select * into the_order from orders where orders.id = p_order for update;
  -- only the customer
  if the_order.customer is distinct from auth.uid() then
    raise exception 'not_allowed';
  end if;
  -- one dispute per order
  if exists (select 1 from disputes where disputes.order_id = p_order) then
    raise exception 'dispute_exists';
  end if;
  -- only a paid order whose money is still held
  if the_order.status <> 'paid' or the_order.escrow <> 'held' then
    raise exception 'wrong_status';
  end if;

  -- the dispute (an empty note is saved as nothing)
  insert into disputes (order_id, reason, note)
  values (p_order, p_reason, nullif(trim(p_note), ''));
  perform notify_both(p_order, 'disputed');
end $$;

-- Admin: decides where the held money goes.
-- Refund: back to the customer, order cancelled, stock back.
-- Release: to the seller, order done (same as a normal handover).
create function public.resolve_dispute(p_dispute bigint, p_refund boolean, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_dispute disputes%rowtype;
begin
  -- admins only
  if not is_admin() then
    raise exception 'not_allowed';
  end if;
  select * into the_dispute from disputes where disputes.id = p_dispute for update;
  -- only an open dispute
  if not found or the_dispute.status <> 'open' then
    raise exception 'wrong_status';
  end if;
  -- lock the order, so nothing else changes it at the same moment
  perform 1 from orders where orders.id = the_dispute.order_id for update;

  if p_refund then
    -- money back to the customer, stock back to the branch
    perform return_stock(the_dispute.order_id);
    update orders set status = 'cancelled', escrow = 'refunded'
    where orders.id = the_dispute.order_id;
    update disputes
    set status = 'refunded', admin_note = nullif(trim(p_note), ''), resolved_at = now()
    where disputes.id = p_dispute;
    perform notify_both(the_dispute.order_id, 'dispute_refunded');
  else
    -- money to the seller (this raises their balance, like a handover)
    update orders set status = 'done', escrow = 'released', handed_at = now()
    where orders.id = the_dispute.order_id;
    update disputes
    set status = 'released', admin_note = nullif(trim(p_note), ''), resolved_at = now()
    where disputes.id = p_dispute;
    perform notify_both(the_dispute.order_id, 'dispute_released');
  end if;
end $$;

-- 6. Small changes to existing functions --------------------------------
-- Each one is copied exactly; the new lines are marked "-- NEW".

-- Customer: cancels any time before handover, with an optional note.
-- If paid: refund + stock back.
create or replace function public.cancel_order(the_order_id bigint, note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
begin
  select * into the_order from orders where orders.id = the_order_id for update;
  -- only the customer
  if the_order.customer is distinct from auth.uid() then
    raise exception 'not_allowed';
  end if;
  -- NEW: not while a dispute is open (only the admin moves the money then)
  if exists (select 1 from disputes
             where disputes.order_id = the_order_id and disputes.status = 'open') then
    raise exception 'in_dispute';
  end if;
  -- only an open order (not done, rejected, cancelled or expired)
  if the_order.status not in ('pending', 'accepted', 'paid') then
    raise exception 'wrong_status';
  end if;

  if the_order.status = 'paid' then
    -- NEW: put the stock back (moved into return_stock, same update)
    perform return_stock(the_order_id);
    -- the held money goes back to the customer
    update orders set escrow = 'refunded' where orders.id = the_order_id;
  end if;

  -- cancelled, with the note (an empty note is saved as nothing)
  update orders
  set status = 'cancelled', cancel_note = nullif(trim(note), '')
  where orders.id = the_order_id;

  perform notify_both(the_order_id, 'cancelled');
end $$;

-- Seller: types the customer's code at pickup. Right code = done, and the
-- held money is released to the seller (this is what raises the balance).
create or replace function public.confirm_handover(the_order_id bigint, the_code text)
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
  -- NEW: not while a dispute is open (only the admin moves the money then)
  if exists (select 1 from disputes
             where disputes.order_id = the_order_id and disputes.status = 'open') then
    raise exception 'in_dispute';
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

-- Customer: places an order. items = [{"product_id": 5, "quantity": 2}, ...]
create or replace function public.place_order(branch_id bigint, items jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  new_order_id bigint;
  item record;
  product record;
begin
  -- NEW: a blocked account can't order
  if is_blocked(auth.uid()) then
    raise exception 'blocked';
  end if;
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
    -- NEW: that the admin didn't hide, from an owner who isn't blocked
    select products.id, products.name, products.price, products.is_service
    into product
    from products, ad_products, ads, ad_locations
    where products.id = item.product_id
      and ad_products.product_id = products.id
      and ads.id = ad_products.ad_id and ads.is_active
      and not is_hidden(ads.id) and not is_blocked(ads.owner)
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

-- Customer: starts a chat with a store; the first message is the request.
create or replace function public.start_chat(p_seller uuid, p_body text)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  clean_body text := coalesce(trim(p_body), '');
  new_chat_id bigint;
begin
  -- NEW: a blocked account can't write
  if is_blocked(auth.uid()) then
    raise exception 'blocked';
  end if;
  -- not my own store
  if p_seller = auth.uid() then
    raise exception 'own_store';
  end if;
  -- only a business account can be messaged
  if not exists (select 1 from profiles
                 where profiles.id = p_seller and profiles.is_business) then
    raise exception 'not_seller';
  end if;
  -- one chat per pair (the app then opens the existing one)
  if exists (select 1 from chats
             where chats.customer = auth.uid() and chats.seller = p_seller) then
    raise exception 'chat_exists';
  end if;
  -- not empty (the table refuses more than 500 characters)
  if clean_body = '' then
    raise exception 'empty_message';
  end if;

  -- the chat, as a request, with both names copied now
  insert into chats (customer, seller, customer_name, store_name)
  values (
    auth.uid(),
    p_seller,
    (select coalesce(nullif(trim(profiles.name), ''), 'مشتري')
     from profiles where profiles.id = auth.uid()),
    (select coalesce(nullif(trim(profiles.business_name), ''), 'متجر')
     from profiles where profiles.id = p_seller)
  )
  returning id into new_chat_id;
  -- the first message (unread, so the seller is notified)
  insert into messages (chat_id, sender, body)
  values (new_chat_id, auth.uid(), clean_body);
  return new_chat_id;
end $$;

-- Either side: sends one message in an open chat.
create or replace function public.send_message(p_chat bigint, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_chat chats%rowtype;
  clean_body text := coalesce(trim(p_body), '');
begin
  -- NEW: a blocked account can't write
  if is_blocked(auth.uid()) then
    raise exception 'blocked';
  end if;
  select * into the_chat from chats where chats.id = p_chat;
  -- the other side deleted it
  if not found then
    raise exception 'chat_deleted';
  end if;
  -- only the two people in the chat
  if auth.uid() not in (the_chat.customer, the_chat.seller) then
    raise exception 'not_allowed';
  end if;
  -- a request waits for the seller; a blocked chat takes nothing
  if the_chat.status = 'request' then
    raise exception 'not_accepted';
  end if;
  if the_chat.status = 'blocked' then
    raise exception 'chat_blocked';
  end if;
  -- not empty (the table refuses more than 500 characters)
  if clean_body = '' then
    raise exception 'empty_message';
  end if;

  insert into messages (chat_id, sender, body)
  values (p_chat, auth.uid(), clean_body);
  update chats set last_message_at = now() where chats.id = p_chat;
end $$;

-- 7. Who can call what -----------------------------------------------------
-- (create or replace keeps the grants the five changed functions had.)

-- Signed-in users only. The three checks are needed by the policies; the
-- admin functions check is_admin() themselves.
revoke execute on function
  public.is_admin(),
  public.is_blocked(uuid),
  public.is_hidden(bigint),
  public.admin_report(),
  public.set_user_blocked(uuid, boolean),
  public.set_ad_hidden(bigint, boolean),
  public.open_dispute(bigint, text, text),
  public.resolve_dispute(bigint, boolean, text)
from public, anon;
grant execute on function
  public.is_admin(),
  public.is_blocked(uuid),
  public.is_hidden(bigint),
  public.admin_report(),
  public.set_user_blocked(uuid, boolean),
  public.set_ad_hidden(bigint, boolean),
  public.open_dispute(bigint, text, text),
  public.resolve_dispute(bigint, boolean, text)
to authenticated;

-- Helper: nobody from the app.
revoke execute on function public.return_stock(bigint)
from public, anon, authenticated;
