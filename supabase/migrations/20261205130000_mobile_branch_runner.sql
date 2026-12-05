-- Every branch is run by the person whose phone is on it (phone for a
-- fixed branch, driver_phone for a mobile one): they accept its orders,
-- confirm the handover and answer its messages. The store owner still
-- alone adds branches, products, stock and ads (those rules are not
-- touched here), and sees the sales stats.

-- 1. Who runs a branch ------------------------------------------------------
-- The account with the branch's phone; if no account has that phone yet,
-- the owner, so orders never get stuck with nobody to answer them.
-- (A mobile branch has only driver_phone, a fixed one only phone.)
create function public.branch_runner(p_branch bigint)
returns uuid language sql stable security definer set search_path = public as $$
  select coalesce(
    (select profiles.id from profiles, locations
     where locations.id = p_branch
       and profiles.phone = coalesce(locations.driver_phone, locations.phone)
     limit 1),
    (select locations.owner from locations where locations.id = p_branch));
$$;
revoke execute on function public.branch_runner from public, anon;
grant execute on function public.branch_runner to authenticated;

-- 2. Reading: the branch runner instead of the branch owner -----------------

drop policy "customer or branch owner read orders" on public.orders;
create policy "customer or branch runner read orders"
on public.orders for select to authenticated
using (
  orders.customer = auth.uid()
  or branch_runner(orders.location_id) = auth.uid()
);

drop policy "customer or branch owner read order items" on public.order_items;
create policy "customer or branch runner read order items"
on public.order_items for select to authenticated
using (
  exists (select 1 from orders
          where orders.id = order_items.order_id
            and (orders.customer = auth.uid()
                 or branch_runner(orders.location_id) = auth.uid()))
);

drop policy "branch owner reads reviews of their orders" on public.reviews;
create policy "branch runner reads reviews of their orders"
on public.reviews for select to authenticated
using (
  exists (select 1 from orders
          where orders.id = reviews.order_id
            and branch_runner(orders.location_id) = auth.uid())
);

drop policy "branch owner reads review items of their orders" on public.review_items;
create policy "branch runner reads review items of their orders"
on public.review_items for select to authenticated
using (
  exists (select 1 from orders
          where orders.id = review_items.order_id
            and branch_runner(orders.location_id) = auth.uid())
);

drop policy "customer, branch owner or admin read disputes" on public.disputes;
create policy "customer, branch runner or admin read disputes"
on public.disputes for select to authenticated
using (
  is_admin()
  or exists (select 1 from orders
             where orders.id = disputes.order_id
               and (orders.customer = auth.uid()
                    or branch_runner(orders.location_id) = auth.uid()))
);

-- the dispute chat: the admin, the customer and the branch runner
create or replace function public.in_dispute_chat(p_dispute bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select is_admin() or exists (
    select 1 from disputes, orders
    where disputes.id = p_dispute
      and orders.id = disputes.order_id
      and (orders.customer = auth.uid()
           or branch_runner(orders.location_id) = auth.uid()));
$$;

-- 3. Orders: alerts, accept/reject and handover go to the runner ------------

create or replace function public.notify_both(the_order_id bigint, the_kind text)
returns void language sql security definer set search_path = public as $$
  insert into notifications (user_id, order_id, kind)
  select orders.customer, orders.id, the_kind
  from orders where orders.id = the_order_id
  union all
  select branch_runner(orders.location_id), orders.id, the_kind
  from orders where orders.id = the_order_id;
$$;

-- Same as before; only the first check changed (owner → runner).
create or replace function public.respond_order(the_order_id bigint, accept boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
begin
  select * into the_order from orders where orders.id = the_order_id for update;
  -- only the person who runs the branch
  if branch_runner(the_order.location_id) is distinct from auth.uid() then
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

-- Same as before; only the first check changed (owner → runner).
create or replace function public.confirm_handover(the_order_id bigint, the_code text)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
begin
  select * into the_order from orders where orders.id = the_order_id for update;
  -- only the person who runs the branch
  if branch_runner(the_order.location_id) is distinct from auth.uid() then
    raise exception 'not_allowed';
  end if;
  -- not while a dispute is open (only the admin moves the money then)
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

-- 4. Messages: a chat starts from a branch and goes to its runner -----------
-- The other chat functions only check chats.customer and chats.seller, so
-- they work as they are: the runner is the chat's seller.

drop function public.start_chat(uuid, text);
create function public.start_chat(p_branch bigint, p_body text)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  clean_body text := coalesce(trim(p_body), '');
  the_seller uuid := branch_runner(p_branch);
  new_chat_id bigint;
begin
  -- a blocked account can't write
  if is_blocked(auth.uid()) then
    raise exception 'blocked';
  end if;
  -- the branch is gone
  if the_seller is null then
    raise exception 'not_seller';
  end if;
  -- not my own store or the branch I run
  if the_seller = auth.uid() then
    raise exception 'own_store';
  end if;
  -- one chat per pair (the app then opens the existing one)
  if exists (select 1 from chats
             where chats.customer = auth.uid() and chats.seller = the_seller) then
    raise exception 'chat_exists';
  end if;
  -- not empty (the table refuses more than 500 characters)
  if clean_body = '' then
    raise exception 'empty_message';
  end if;

  -- the chat, as a request, with both names copied now.
  -- When someone other than the owner answers, the branch name shows too:
  -- "جوالات النخبة – فرع العليا"
  insert into chats (customer, seller, customer_name, store_name)
  values (
    auth.uid(),
    the_seller,
    (select coalesce(nullif(trim(profiles.name), ''), 'مشتري')
     from profiles where profiles.id = auth.uid()),
    (select coalesce(nullif(trim(profiles.business_name), ''), 'متجر')
            || case when the_seller <> locations.owner then ' – ' || locations.name else '' end
     from profiles, locations
     where locations.id = p_branch and profiles.id = locations.owner)
  )
  returning id into new_chat_id;
  -- the first message (unread, so the seller is notified)
  insert into messages (chat_id, sender, body)
  values (new_chat_id, auth.uid(), clean_body);
  return new_chat_id;
end $$;
revoke execute on function public.start_chat from public, anon;
grant execute on function public.start_chat to authenticated;
