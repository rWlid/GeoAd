-- Mute: each side can mute a chat for themself. A muted chat still
-- gets messages, but the app shows no banner and no badge for it.
-- Like the rest of messages, the app can't write chats; the only way to
-- change these two columns is set_chat_muted().

alter table public.chats
  add column customer_muted boolean not null default false,
  add column seller_muted boolean not null default false;

-- Either side: mutes or unmutes the chat, for themself only.
create function public.set_chat_muted(p_chat bigint, p_mute boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- I am the customer: my column
  update chats set customer_muted = p_mute
  where chats.id = p_chat and chats.customer = auth.uid();
  -- I am the seller: my column
  update chats set seller_muted = p_mute
  where chats.id = p_chat and chats.seller = auth.uid();
end $$;

revoke execute on function public.set_chat_muted(bigint, boolean) from public, anon;
grant execute on function public.set_chat_muted(bigint, boolean) to authenticated;
