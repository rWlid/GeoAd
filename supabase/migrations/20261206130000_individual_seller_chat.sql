-- Chats with an individual seller.
-- Customers could already message him (start_chat goes through the branch),
-- but the chat showed "متجر" because he has no business name.

-- 1) Remove the old start_chat(uuid, text). It was dropped on 2026-12-05,
--    and the app calls start_chat(p_branch bigint, p_body text) only.
drop function if exists public.start_chat(uuid, text);

-- 2) Same as 20261205130000_mobile_branch_runner.sql, one change marked CHANGED.
create or replace function public.start_chat(p_branch bigint, p_body text)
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
    -- CHANGED: an individual has no business name, so use his own name
    (select coalesce(nullif(trim(profiles.business_name), ''), nullif(trim(profiles.name), ''), 'متجر')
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
