-- Messages: a chat between one customer and one seller account.
-- The customer's first message is a request; the seller accepts it (or
-- deletes it) before anyone can write more. Either side can block or
-- delete the chat.
-- Like orders, the app can only READ these tables. Every change goes
-- through the six functions below, so the rules can never be skipped.

-- 1. Tables ----------------------------------------------------------------

create table public.chats (
  id bigint generated always as identity primary key,
  customer uuid not null references public.profiles(id) on delete cascade,
  seller uuid not null references public.profiles(id) on delete cascade,
  -- copied when the chat starts (like order_items copies name and price):
  -- the seller can't read the customer's profiles row, and no phone shows
  customer_name text not null,
  store_name text not null,
  -- request = the first message waits for the seller; open; blocked
  status text not null default 'request'
    check (status in ('request', 'open', 'blocked')),
  blocked_by uuid, -- who blocked; set only while blocked
  created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  unique (customer, seller), -- at most one chat per customer and seller
  check (customer <> seller) -- not with myself
);

create table public.messages (
  id bigint generated always as identity primary key,
  -- on delete cascade: deleting the chat row deletes all its messages,
  -- so a delete is for both sides at once
  chat_id bigint not null references public.chats(id) on delete cascade,
  sender uuid not null references public.profiles(id) on delete cascade,
  -- text = a normal message; accepted = the seller's "accepted" event
  -- line (its body is just 'accepted', the app writes the Arabic)
  kind text not null default 'text' check (kind in ('text', 'accepted')),
  body text not null
    check (char_length(body) between 1 and 500 and body = trim(body)),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index on public.messages (chat_id, created_at);

-- 2. Who can read what (no insert/update/delete policies) ----------------

alter table public.chats enable row level security;
alter table public.messages enable row level security;

create policy "the two people read their chats"
on public.chats for select to authenticated
using (chats.customer = auth.uid() or chats.seller = auth.uid());

create policy "the two people read their messages"
on public.messages for select to authenticated
using (
  exists (select 1 from chats
          where chats.id = messages.chat_id
            and (chats.customer = auth.uid() or chats.seller = auth.uid()))
);

-- 3. Functions -------------------------------------------------------------
-- Errors are short English words the app turns into Arabic.

-- Customer: starts a chat with a store; the first message is the request.
create function public.start_chat(p_seller uuid, p_body text)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  clean_body text := coalesce(trim(p_body), '');
  new_chat_id bigint;
begin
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

-- Seller: accepts a request. Both sides can write from now on.
create function public.accept_chat(p_chat bigint)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_chat chats%rowtype;
begin
  select * into the_chat from chats where chats.id = p_chat;
  -- the other side deleted it
  if not found then
    raise exception 'chat_deleted';
  end if;
  -- only the seller
  if the_chat.seller is distinct from auth.uid() then
    raise exception 'not_allowed';
  end if;
  -- only a request
  if the_chat.status <> 'request' then
    raise exception 'wrong_status';
  end if;

  update chats set status = 'open', last_message_at = now()
  where chats.id = p_chat;
  -- the event line, unread, so the customer is notified of the accept
  insert into messages (chat_id, sender, kind, body)
  values (p_chat, auth.uid(), 'accepted', 'accepted');
end $$;

-- Either side: sends one message in an open chat.
create function public.send_message(p_chat bigint, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_chat chats%rowtype;
  clean_body text := coalesce(trim(p_body), '');
begin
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

-- Either side blocks; only the one who blocked can unblock.
create function public.set_chat_blocked(p_chat bigint, p_block boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_chat chats%rowtype;
begin
  select * into the_chat from chats where chats.id = p_chat;
  -- the other side deleted it
  if not found then
    raise exception 'chat_deleted';
  end if;
  -- only the two people in the chat
  if auth.uid() not in (the_chat.customer, the_chat.seller) then
    raise exception 'not_allowed';
  end if;

  if p_block then
    -- not already blocked
    if the_chat.status = 'blocked' then
      raise exception 'wrong_status';
    end if;
    update chats set status = 'blocked', blocked_by = auth.uid()
    where chats.id = p_chat;
  else
    -- only the one who blocked
    if the_chat.blocked_by is distinct from auth.uid() then
      raise exception 'not_allowed';
    end if;
    -- back to open, or to request if the seller never accepted
    update chats
    set blocked_by = null,
        status = case
          when exists (select 1 from messages
                       where messages.chat_id = p_chat
                         and messages.kind = 'accepted') then 'open'
          else 'request'
        end
    where chats.id = p_chat;
  end if;
end $$;

-- Either side: deletes the chat for both (its messages go with it).
-- The seller deleting a request is how a request is declined.
create function public.delete_chat(p_chat bigint)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_chat chats%rowtype;
begin
  select * into the_chat from chats where chats.id = p_chat;
  -- already deleted by the other side
  if not found then
    raise exception 'chat_deleted';
  end if;
  -- only the two people in the chat
  if auth.uid() not in (the_chat.customer, the_chat.seller) then
    raise exception 'not_allowed';
  end if;
  -- a blocked chat can't be deleted, so a block can't be skipped by
  -- deleting and starting over; the blocker unblocks first
  if the_chat.status = 'blocked' then
    raise exception 'chat_blocked';
  end if;

  delete from chats where chats.id = p_chat;
end $$;

-- Either side: marks the other side's messages in this chat as read.
create function public.mark_chat_read(p_chat bigint)
returns void language sql security definer set search_path = public as $$
  update messages set is_read = true
  where messages.chat_id = p_chat
    and messages.sender <> auth.uid()
    and not messages.is_read
    and exists (select 1 from chats
                where chats.id = p_chat
                  and (chats.customer = auth.uid() or chats.seller = auth.uid()));
$$;

-- 4. Who can call what -----------------------------------------------------

-- The six steps: signed-in users only.
revoke execute on function
  public.start_chat(uuid, text),
  public.accept_chat(bigint),
  public.send_message(bigint, text),
  public.set_chat_blocked(bigint, boolean),
  public.delete_chat(bigint),
  public.mark_chat_read(bigint)
from public, anon;
grant execute on function
  public.start_chat(uuid, text),
  public.accept_chat(bigint),
  public.send_message(bigint, text),
  public.set_chat_blocked(bigint, boolean),
  public.delete_chat(bigint),
  public.mark_chat_read(bigint)
to authenticated;
