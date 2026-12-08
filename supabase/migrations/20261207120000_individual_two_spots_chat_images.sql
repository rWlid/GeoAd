-- An individual gets two spots, each with its own on/off:
--   live spot:  moves with his phone (driver_phone = his phone), as before.
--   place spot: stands at one of his saved places (driver_phone is null, place_id set).
-- Both are 'mobile' rows, so the map shows each only while is_sharing is on.
-- Each ad picks the live spot, the place spot, or both (ad_locations as before).
-- Also: pictures in chats, for every side.

-- 1) Old test data: a live spot that was parked at a place goes back to plain live (off).
update locations
set place_id = null, address = null, is_sharing = false
where locations.place_id is not null
  and locations.driver_phone is not null
  and not exists (select 1 from profiles where profiles.id = locations.owner and profiles.is_business);

-- 2) Returns my live spot's id, creating it the first time. Individuals only.
--    CHANGED: only the row with my phone (the place spot has no phone).
create or replace function my_spot()
returns bigint language plpgsql security definer set search_path = public as $$
declare
  spot_id bigint;
begin
  if exists (select 1 from profiles where profiles.id = auth.uid() and profiles.is_business) then
    raise exception 'store_has_branches';
  end if;

  select locations.id into spot_id from locations
  where locations.owner = auth.uid() and locations.driver_phone is not null;

  if spot_id is null then
    insert into locations (type, owner, name, driver_phone, is_sharing)
    select 'mobile', profiles.id, profiles.name, profiles.phone, false
    from profiles
    where profiles.id = auth.uid()
    returning locations.id into spot_id;
  end if;

  return spot_id;
end;
$$;

-- 3) NEW: returns my place spot's id, creating it the first time (off, no place yet).
create function my_place_spot()
returns bigint language plpgsql security definer set search_path = public as $$
declare
  spot_id bigint;
begin
  if exists (select 1 from profiles where profiles.id = auth.uid() and profiles.is_business) then
    raise exception 'store_has_branches';
  end if;

  select locations.id into spot_id from locations
  where locations.owner = auth.uid() and locations.driver_phone is null;

  if spot_id is null then
    insert into locations (type, owner, name, is_sharing)
    select 'mobile', profiles.id, profiles.name, false
    from profiles
    where profiles.id = auth.uid()
    returning locations.id into spot_id;
  end if;

  return spot_id;
end;
$$;

-- 4) CHANGED: puts my place spot (not the live one) at one of my saved places and turns it on.
create or replace function stand_at_place(p_place bigint)
returns void language sql security definer set search_path = public as $$
  update locations
  set lat = saved_places.lat,
      lng = saved_places.lng,
      address = saved_places.name, -- customers see "في: <name>"
      place_id = saved_places.id,
      is_sharing = true,
      shared_at = now()
  from saved_places
  where saved_places.id = p_place
    and saved_places.owner = auth.uid()
    and locations.id = my_place_spot();
$$;

-- 5) NEW: turns my place spot off (it keeps its place for next time).
create function leave_place()
returns void language sql security definer set search_path = public as $$
  update locations
  set is_sharing = false
  where locations.id = my_place_spot();
$$;

-- 6) Pictures in chats: a message of kind 'image' keeps the picture's path in body.
alter table messages drop constraint messages_kind_check;
alter table messages add constraint messages_kind_check
  check (kind in ('text', 'accepted', 'image'));

-- 7) NEW: sends a picture I already uploaded to images/<my id>/chat/...
--    Same checks as send_message.
create function send_image(p_chat bigint, p_path text)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_chat chats%rowtype;
begin
  if is_blocked(auth.uid()) then
    raise exception 'blocked';
  end if;
  select * into the_chat from chats where chats.id = p_chat;
  if not found then
    raise exception 'chat_deleted';
  end if;
  if auth.uid() not in (the_chat.customer, the_chat.seller) then
    raise exception 'not_allowed';
  end if;
  if the_chat.status = 'request' then
    raise exception 'not_accepted';
  end if;
  if the_chat.status = 'blocked' then
    raise exception 'chat_blocked';
  end if;
  -- only a picture in my own chat folder
  if p_path is null or p_path not like auth.uid()::text || '/chat/%' then
    raise exception 'bad_image';
  end if;

  insert into messages (chat_id, sender, kind, body)
  values (p_chat, auth.uid(), 'image', p_path);
  update chats set last_message_at = now() where chats.id = p_chat;
end $$;

-- 8) NEW: an individual has at most one ad on each spot
--    (one on the live spot, one on the place spot; one ad may use both).
--    Stores are not limited.
create or replace function one_ad_per_individual_spot()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from locations, profiles
             where locations.id = new.location_id
               and profiles.id = locations.owner
               and not profiles.is_business)
     and exists (select 1 from ad_locations
                 where ad_locations.location_id = new.location_id
                   and ad_locations.ad_id <> new.ad_id) then
    raise exception 'spot_has_ad';
  end if;
  return new;
end $$;

drop trigger if exists one_ad_per_individual_spot on ad_locations;
create trigger one_ad_per_individual_spot
  before insert or update on ad_locations
  for each row execute function one_ad_per_individual_spot();

-- 9) Grants for the new functions.
revoke execute on function my_place_spot from public, anon;
grant execute on function my_place_spot to authenticated;
revoke execute on function leave_place from public, anon;
grant execute on function leave_place to authenticated;
revoke execute on function send_image from public, anon;
grant execute on function send_image to authenticated;
