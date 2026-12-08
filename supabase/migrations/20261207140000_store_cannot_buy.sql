-- A store only sells; it can't buy. Only a person (فرد) can place an order.
-- place_order is the same as in the admin migration, with one new check.

create or replace function public.place_order(branch_id bigint, items jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  new_order_id bigint;
  item record;
  product record;
begin
  -- a blocked account can't order
  if is_blocked(auth.uid()) then
    raise exception 'blocked';
  end if;
  -- NEW: a store can't buy, only sell
  if exists (select 1 from profiles
             where profiles.id = auth.uid() and profiles.is_business) then
    raise exception 'store_cannot_buy';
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
