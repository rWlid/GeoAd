-- An individual account can sell. He has no branches, only one "spot":
-- one mobile row in locations whose driver_phone is his own phone.
-- The spot is either live (his phone sends the position) or parked at one of his saved places.

-- 1) Saved places: private places the individual picked on the map and named.
create table saved_places (
  id bigint generated always as identity primary key,
  owner uuid not null default auth.uid() references profiles(id) on delete cascade,
  name text not null check (char_length(trim(name)) between 2 and 30),
  lat double precision not null,
  lng double precision not null,
  created_at timestamptz not null default now()
);

-- Only the owner reads and writes his places.
alter table saved_places enable row level security;
create policy "owners manage their saved places" on saved_places for all to authenticated
  using (owner = auth.uid()) with check (owner = auth.uid());

-- 2) The saved place the spot is parked at (null = live or stopped).
alter table locations
  add column place_id bigint references saved_places(id) on delete set null;

-- 3) Returns my spot's id, creating it the first time. Individuals only.
--    This is the only way an individual gets a locations row, so he never has two.
create function my_spot()
returns bigint language plpgsql security definer set search_path = public as $$
declare
  spot_id bigint;
begin
  if exists (select 1 from profiles where profiles.id = auth.uid() and profiles.is_business) then
    raise exception 'store_has_branches';
  end if;

  select locations.id into spot_id from locations where locations.owner = auth.uid();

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

-- 4) Puts my spot at one of my saved places and shows it on the map.
create function stand_at_place(p_place bigint)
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
    and locations.owner = auth.uid()
    and locations.type = 'mobile'
    and not exists (select 1 from profiles where profiles.id = auth.uid() and profiles.is_business);
$$;

-- 5) Same as before, plus: going live or stopping leaves the saved place.
--    Store drivers have no place_id, so their address is kept.
create or replace function share_location(branch_id bigint, new_lat double precision, new_lng double precision, sharing boolean)
returns void language sql security definer set search_path = public as $$
  update locations
  set lat = coalesce(new_lat, locations.lat),
      lng = coalesce(new_lng, locations.lng),
      is_sharing = sharing,
      shared_at = now(),
      address = case when locations.place_id is not null then null else locations.address end,
      place_id = null
  where locations.id = branch_id
    and locations.type = 'mobile'
    and locations.driver_phone = (select profiles.phone from profiles where profiles.id = auth.uid());
$$;

-- 6) Individuals can add products and ads too (no is_business check).
--    product_locations and ad_locations already require my own location, so he can only use his spot.
drop policy "sellers add their own products" on products;
create policy "sellers add their own products" on products for insert to authenticated
  with check (owner = auth.uid());

drop policy "owners add their ads" on ads;
create policy "owners add their ads" on ads for insert to authenticated
  with check (owner = auth.uid());

-- 7) The stores view also lists individuals who sell (they have a spot).
--    Individuals who never started selling stay hidden.
--    is_business tells the map "store" or "بائع فرد" (added at the end,
--    so create or replace keeps the old columns as they are).
create or replace view public.stores as
select profiles.id,
       coalesce(profiles.business_name, profiles.name) as business_name,
       profiles.business_logo,
       profiles.is_business
from profiles
where profiles.is_business
   or exists (select 1 from locations where locations.owner = profiles.id);

grant select on public.stores to authenticated;
revoke select on public.stores from anon;

-- 8) Grants for the two new functions.
revoke execute on function my_spot from public, anon;
grant execute on function my_spot to authenticated;
revoke execute on function stand_at_place from public, anon;
grant execute on function stand_at_place to authenticated;

-- 9) Test (run by hand, changes nothing):
-- begin;
-- select set_config('request.jwt.claims',
--   json_build_object('sub', (select profiles.id from profiles where profiles.phone = '0534445566'), 'role', 'authenticated')::text, true);
-- set local role authenticated;
-- select my_spot();  -- the same id both times
-- select my_spot();
-- insert into saved_places (name, lat, lng) values ('سوق الجمعة', 24.7136, 46.6753);
-- select stand_at_place((select saved_places.id from saved_places where saved_places.name = 'سوق الجمعة'));
-- select locations.place_id, locations.address, locations.is_sharing from locations where locations.id = my_spot();
-- select share_location(my_spot(), 24.77, 46.65, true);
-- select locations.place_id, locations.address from locations where locations.id = my_spot();  -- both null
-- -- أبو فهد (store): expect error store_has_branches
-- reset role;
-- select set_config('request.jwt.claims',
--   json_build_object('sub', (select profiles.id from profiles where profiles.phone = '0551234567'), 'role', 'authenticated')::text, true);
-- set local role authenticated;
-- select my_spot();
-- rollback;
