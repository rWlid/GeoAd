-- DEMO DATA for إحصائيات المبيعات. Run once in the SQL Editor of GeoAD.
--
-- !! This RAISES أبو فهد's رصيدي: every order below is completed
-- (status 'done', escrow 'released'), so its money counts as his. !!
-- To undo it, run sales_demo_delete.sql (removes exactly these rows).
--
-- Adds 20 completed orders from نورة (0534445566) on أبو فهد's branch
-- "فرع اختبار الطلبات", one product each, spread over the last 4 weeks
-- and over the day (most in the evening), so the graphs look real.
-- Days are counted back from the day you run it, so the best weekday
-- depends on that day. Stock is not changed (demo only).
--
-- How the delete script finds these rows: each demo order's time ends
-- in exactly 777 microseconds (real orders get random ones).
with
-- one row per order: how many days ago, the Riyadh time, what, how many
demo (days_ago, placed_at, product_name, quantity) as (values
  (0,  time '00:40', 'شاحن سريع 45 واط', 1),
  (1,  time '19:10', 'شاحن سريع 45 واط', 3),
  (1,  time '19:45', 'سامسونج جالكسي S24', 1),
  (1,  time '21:20', 'شاحن سريع 45 واط', 2),
  (2,  time '13:05', 'شاحن سريع 45 واط', 1),
  (3,  time '19:30', 'آيفون 15 برو 256 جيجا', 1),
  (5,  time '10:15', 'شاحن سريع 45 واط', 2),
  (6,  time '18:50', 'شاحن سريع 45 واط', 1),
  (8,  time '19:05', 'شاحن سريع 45 واط', 2),
  (8,  time '19:35', 'سامسونج جالكسي S24', 1),
  (9,  time '16:20', 'شاحن سريع 45 واط', 1),
  (11, time '21:10', 'شاحن سريع 45 واط', 4),
  (13, time '12:40', 'آيفون 15 برو 256 جيجا', 1),
  (15, time '19:25', 'شاحن سريع 45 واط', 2),
  (15, time '22:05', 'شاحن سريع 45 واط', 1),
  (17, time '09:30', 'سامسونج جالكسي S24', 1),
  (20, time '19:50', 'شاحن سريع 45 واط', 3),
  (22, time '19:15', 'شاحن سريع 45 واط', 2),
  (22, time '19:40', 'آيفون 15 برو 256 جيجا', 1),
  (26, time '15:45', 'شاحن سريع 45 واط', 1)
),
-- each demo row with أبو فهد's product (id and today's price) and the
-- order time: the Riyadh date and time turned into UTC, + 777 µs marker
planned as (
  select demo.product_name, demo.quantity, products.id as product_id, products.price,
         (((now() at time zone 'Asia/Riyadh')::date - demo.days_ago + demo.placed_at)
           at time zone 'Asia/Riyadh') + interval '777 microseconds' as created_at
  from demo, products, profiles
  where products.name = demo.product_name
    and products.owner = profiles.id
    and profiles.phone = '0551234567'
),
-- the orders, completed and paid out, with believable step times
new_orders as (
  insert into orders (customer, location_id, status, total, escrow,
                      created_at, accept_by, pay_by, paid_at, handed_at)
  select (select profiles.id from profiles where profiles.phone = '0534445566'),
         locations.id, 'done', planned.price * planned.quantity, 'released',
         planned.created_at,
         planned.created_at + interval '5 minutes',
         planned.created_at + interval '7 minutes',
         planned.created_at + interval '3 minutes',
         planned.created_at + interval '1 hour'
  from planned, locations, profiles
  where locations.owner = profiles.id
    and profiles.phone = '0551234567'
    and locations.name = 'فرع اختبار الطلبات'
  returning orders.id, orders.created_at
)
-- one item per order (matched by its unique time)
insert into order_items (order_id, product_id, name, price, quantity)
select new_orders.id, planned.product_id, planned.product_name, planned.price, planned.quantity
from new_orders, planned
where new_orders.created_at = planned.created_at;
