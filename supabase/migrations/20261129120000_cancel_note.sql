-- Why an order was cancelled: an optional short note the customer writes
-- when cancelling. The seller can read it with the order.
-- (Why an order expired needs no column: pay_by is empty when the seller
-- didn't accept in time, and set when the customer didn't pay in time.)
alter table public.orders
  add column cancel_note text check (char_length(cancel_note) <= 200);

-- cancel_order gets a second, optional parameter: the note.
drop function public.cancel_order(bigint);

-- Customer: cancels any time before handover, with an optional note.
-- If paid: refund + stock back.
create function public.cancel_order(the_order_id bigint, note text default null)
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
    update orders set escrow = 'refunded' where orders.id = the_order_id;
  end if;

  -- cancelled, with the note (an empty note is saved as nothing)
  update orders
  set status = 'cancelled', cancel_note = nullif(trim(note), '')
  where orders.id = the_order_id;

  perform notify_both(the_order_id, 'cancelled');
end $$;

revoke execute on function public.cancel_order(bigint, text) from public, anon;
grant execute on function public.cancel_order(bigint, text) to authenticated;
