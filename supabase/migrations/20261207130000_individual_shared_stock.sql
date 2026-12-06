-- An individual carries the same goods to both his spots (live and place),
-- so a product has one count for him, kept the same on both spots.
-- Before this, a product added on the live spot had no count on the place spot,
-- so customers saw the ad there but could not order ("غير متوفر").

-- 1) When an individual's count changes on one spot (he edits it, or a sale or
--    a cancel changes it), write the same count on his other spot.
create or replace function same_stock_on_both_spots()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- only the first change, not the copy this trigger makes
  if pg_trigger_depth() > 1 or new.quantity is null then
    return new;
  end if;
  insert into product_locations (product_id, location_id, quantity)
  select new.product_id, locations.id, new.quantity
  from locations
  where locations.owner = (select locations.owner from locations where locations.id = new.location_id)
    and locations.id <> new.location_id
    and exists (select 1 from profiles where profiles.id = locations.owner and not profiles.is_business)
  on conflict (product_id, location_id) do update set quantity = excluded.quantity;
  return new;
end $$;

drop trigger if exists same_stock_on_both_spots on product_locations;
create trigger same_stock_on_both_spots
  after insert or update of quantity on product_locations
  for each row execute function same_stock_on_both_spots();

-- 2) When an individual gets his second spot, it starts with the counts of the first.
create or replace function copy_stock_to_new_spot()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from profiles where profiles.id = new.owner and not profiles.is_business) then
    insert into product_locations (product_id, location_id, quantity)
    select product_locations.product_id, new.id, product_locations.quantity
    from product_locations, locations
    where locations.id = product_locations.location_id
      and locations.owner = new.owner
      and locations.id <> new.id
      and product_locations.quantity is not null
    on conflict (product_id, location_id) do nothing;
  end if;
  return new;
end $$;

drop trigger if exists copy_stock_to_new_spot on locations;
create trigger copy_stock_to_new_spot
  after insert on locations
  for each row execute function copy_stock_to_new_spot();

-- 3) Old data: every individual's product gets the same count on both spots
--    (the bigger of the counts he has now).
insert into product_locations (product_id, location_id, quantity)
select products.id, locations.id,
       (select max(product_locations.quantity) from product_locations
        where product_locations.product_id = products.id)
from products, locations, profiles
where locations.owner = products.owner
  and profiles.id = products.owner
  and not profiles.is_business
  and not products.is_service
  and exists (select 1 from product_locations
              where product_locations.product_id = products.id
                and product_locations.quantity is not null)
on conflict (product_id, location_id) do update set quantity = excluded.quantity;
