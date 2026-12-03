-- Checks the message rules on the two demo accounts: seller أبو فهد
-- (0551234567) and customer نورة (0534445566). Run the whole file at
-- once in the SQL Editor, after the messages migration.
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

do $$
declare
  the_seller uuid := (select profiles.id from profiles
                      where profiles.phone like '%551234567');
  the_customer uuid := (select profiles.id from profiles
                        where profiles.phone like '%534445566');
  the_chat bigint;
begin
  perform pg_temp.check(the_seller is not null and the_customer is not null,
                        'demo accounts found');
  -- start clean for this pair (undone by the rollback)
  delete from chats
  where chats.customer = the_customer and chats.seller = the_seller;

  -- the customer can't message themself
  perform pg_temp.act_as(the_customer);
  perform pg_temp.must_fail(
    format('select start_chat(%L, %L)', the_customer, 'hi'), 'own_store');

  -- the request: the first message, trimmed
  the_chat := start_chat(the_seller, '  مرحبا  ');
  perform pg_temp.check(
    (select chats.status from chats where chats.id = the_chat) = 'request',
    'a new chat is a request');
  perform pg_temp.check(
    (select messages.body from messages where messages.chat_id = the_chat) = 'مرحبا',
    'the first message is trimmed');

  -- a request can't get a 2nd message, from either side
  perform pg_temp.must_fail(
    format('select send_message(%s, %L)', the_chat, 'again'), 'not_accepted');
  perform pg_temp.must_fail(
    format('select start_chat(%L, %L)', the_seller, 'again'), 'chat_exists');
  perform pg_temp.act_as(the_seller);
  perform pg_temp.must_fail(
    format('select send_message(%s, %L)', the_chat, 'hi'), 'not_accepted');

  -- only the seller accepts
  perform pg_temp.act_as(the_customer);
  perform pg_temp.must_fail(format('select accept_chat(%s)', the_chat), 'not_allowed');
  perform pg_temp.act_as(the_seller);
  perform accept_chat(the_chat);
  perform pg_temp.check(
    exists (select 1 from messages
            where messages.chat_id = the_chat and messages.kind = 'accepted'
              and messages.sender = the_seller and not messages.is_read),
    'accept adds an unread "accepted" line');

  -- now both sides write freely; an empty message is refused
  perform send_message(the_chat, 'أهلًا');
  perform pg_temp.act_as(the_customer);
  perform send_message(the_chat, 'شكرًا');
  perform pg_temp.must_fail(
    format('select send_message(%s, %L)', the_chat, '   '), 'empty_message');

  -- opening the chat marks only the other side's messages read
  perform mark_chat_read(the_chat);
  perform pg_temp.check(
    not exists (select 1 from messages
                where messages.chat_id = the_chat
                  and messages.sender = the_seller and not messages.is_read),
    'the seller''s messages are read');
  perform pg_temp.check(
    exists (select 1 from messages
            where messages.chat_id = the_chat
              and messages.sender = the_customer and not messages.is_read),
    'my own messages stay unread for the seller');

  -- block (by the customer) stops both sides
  perform set_chat_blocked(the_chat, true);
  perform pg_temp.must_fail(
    format('select send_message(%s, %L)', the_chat, 'x'), 'chat_blocked');
  perform pg_temp.act_as(the_seller);
  perform pg_temp.must_fail(
    format('select send_message(%s, %L)', the_chat, 'x'), 'chat_blocked');
  -- only the blocker unblocks; a blocked chat can't be deleted
  perform pg_temp.must_fail(
    format('select set_chat_blocked(%s, false)', the_chat), 'not_allowed');
  perform pg_temp.must_fail(format('select delete_chat(%s)', the_chat), 'chat_blocked');
  perform pg_temp.act_as(the_customer);
  perform pg_temp.must_fail(format('select delete_chat(%s)', the_chat), 'chat_blocked');
  perform set_chat_blocked(the_chat, false);
  perform pg_temp.check(
    (select chats.status from chats where chats.id = the_chat) = 'open',
    'unblocking an accepted chat makes it open');

  -- delete (by the seller) removes the chat and all its messages
  perform pg_temp.act_as(the_seller);
  perform delete_chat(the_chat);
  perform pg_temp.check(
    not exists (select 1 from messages where messages.chat_id = the_chat),
    'delete removes the messages');

  -- unblocking a request that was never accepted goes back to request
  perform pg_temp.act_as(the_customer);
  the_chat := start_chat(the_seller, 'مرة ثانية');
  perform pg_temp.act_as(the_seller);
  perform set_chat_blocked(the_chat, true);
  perform set_chat_blocked(the_chat, false);
  perform pg_temp.check(
    (select chats.status from chats where chats.id = the_chat) = 'request',
    'unblocking a request keeps it a request');

  raise notice 'all message checks passed';
end $$;

rollback;
