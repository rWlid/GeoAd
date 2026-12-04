-- Removes exactly the demo orders added by sales_demo.sql, and with them
-- the raise in أبو فهد's رصيدي. Their items go too (on delete cascade).
-- A demo order = from نورة, on any of أبو فهد's branches (sales_demo_branches.sql
-- may have moved some of them), and its time ends in exactly 777 microseconds.
delete from orders
using locations, profiles
where orders.location_id = locations.id
  and locations.owner = profiles.id
  and profiles.phone = '0551234567'
  and orders.customer = (select profiles.id from profiles
                         where profiles.phone = '0534445566')
  and orders.created_at = date_trunc('second', orders.created_at)
                          + interval '777 microseconds';
