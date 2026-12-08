-- "راسل المشتري": the seller of an order opens the chat with its buyer.
-- Only whoever runs the order's branch (branch_runner). The chat with that
-- buyer is reused; a request from the buyer is accepted by opening it; a
-- new chat starts open (the seller writes first, no request needed) and
-- empty. Returns the chat id. A blocked chat stays blocked.
create function public.open_order_chat(p_order bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
  the_chat chats%rowtype;
  new_chat_id bigint;
begin
  if is_blocked(auth.uid()) then
    raise exception 'blocked';
  end if;
  select * into the_order from orders where orders.id = p_order;
  if not found or branch_runner(the_order.location_id) is distinct from auth.uid() then
    raise exception 'not_allowed';
  end if;
  -- the buyer deleted the account
  if the_order.customer is null then
    raise exception 'no_customer';
  end if;

  select * into the_chat from chats
  where chats.customer = the_order.customer and chats.seller = auth.uid();
  if found then
    if the_chat.status = 'request' then
      perform accept_chat(the_chat.id);
    end if;
    return the_chat.id;
  end if;

  -- the names as start_chat copies them
  insert into chats (customer, seller, customer_name, store_name, status)
  values (
    the_order.customer,
    auth.uid(),
    (select coalesce(nullif(trim(profiles.name), ''), 'مشتري')
     from profiles where profiles.id = the_order.customer),
    (select coalesce(nullif(trim(profiles.business_name), ''), nullif(trim(profiles.name), ''), 'متجر')
            || case when auth.uid() <> locations.owner then ' – ' || locations.name else '' end
     from profiles, locations
     where locations.id = the_order.location_id and profiles.id = locations.owner),
    'open'
  )
  returning id into new_chat_id;
  return new_chat_id;
end $$;
revoke execute on function public.open_order_chat(bigint) from public, anon;
grant execute on function public.open_order_chat(bigint) to authenticated;
