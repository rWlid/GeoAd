-- DEMO DATA: spreads the demo orders over أبو فهد's branches, so the
-- branch menu and مبيعات الفروع have something to show.
-- Run it in the SQL Editor of GeoAD after sales_demo.sql.
--
-- Only the branch of each demo order changes. Totals, the charts for
-- كل الفروع and رصيدي stay exactly the same.
--
-- A demo order = from نورة (0534445566), on any of أبو فهد's branches,
-- and its time ends in exactly 777 microseconds.
-- The demo orders are numbered from oldest to newest (1 to 20):
--   8 go to فرع العليا, 5 go to فرع الملقا, and 7 stay on فرع اختبار الطلبات.
-- The picks mix days and hours. The best hour overall stays 7–8 pm.
-- Running it again changes nothing (the numbering is the same each time).
with
-- the demo orders, numbered from oldest to newest
demo as (
  select orders.id, row_number() over (order by orders.created_at) as n
  from orders, locations, profiles
  where orders.location_id = locations.id
    and locations.owner = profiles.id
    and profiles.phone = '0551234567'
    and orders.customer = (select profiles.id from profiles
                           where profiles.phone = '0534445566')
    and orders.created_at = date_trunc('second', orders.created_at)
                            + interval '777 microseconds'
),
-- which demo order goes to which branch (the rest stay where they are)
moves (n, branch_name) as (values
  (1, 'فرع العليا'), (3, 'فرع العليا'), (7, 'فرع العليا'), (9, 'فرع العليا'),
  (11, 'فرع العليا'), (13, 'فرع العليا'), (17, 'فرع العليا'), (19, 'فرع العليا'),
  (4, 'فرع الملقا'), (8, 'فرع الملقا'), (12, 'فرع الملقا'),
  (16, 'فرع الملقا'), (20, 'فرع الملقا')
)
update orders
set location_id = locations.id
from demo, moves, locations, profiles
where orders.id = demo.id
  and demo.n = moves.n
  and locations.name = moves.branch_name
  and locations.owner = profiles.id
  and profiles.phone = '0551234567';
