-- إحصائيات الفروع: seller_stats can now show one branch (p_branch) and
-- returns by_branch, the sales of each of my branches. Same rules and
-- comments as 20261204120000_seller_stats.sql; only the lines marked
-- NEW changed. The old version is dropped first, so the app never sees
-- two functions with the same name.
drop function public.seller_stats(int);

-- p_days = the last 7 or 30 days; null = all time.
-- NEW: p_branch = one of my branches; null = all my branches.
--
-- security invoker (the default): this function only reads rows the
-- seller can already read (RLS on orders and order_items); it adds no
-- new access. The locations.owner = auth.uid() filter then leaves out
-- the orders where the seller is the customer.
--
-- A sale = status 'done' and nothing else. Day and hour = when the
-- customer placed the order, in Riyadh time (the database stores UTC).
create function public.seller_stats(p_days int default null,
                                    p_branch bigint default null)
returns json language sql stable security invoker set search_path = public as $$
  with
  -- today in Riyadh, and the first day of the period (null = all time)
  period as (
    select (now() at time zone 'Asia/Riyadh')::date as today,
           (now() at time zone 'Asia/Riyadh')::date - (p_days - 1) as first_day
  ),
  -- my branches' orders placed in the period, with their Riyadh time
  my_orders as (
    select orders.id, orders.status, orders.total,
           orders.location_id, -- NEW: for by_branch
           orders.created_at at time zone 'Asia/Riyadh' as local_time
    from orders, locations, period
    where locations.id = orders.location_id
      and locations.owner = auth.uid()
      and (p_branch is null or orders.location_id = p_branch) -- NEW
      and (period.first_day is null
           or (orders.created_at at time zone 'Asia/Riyadh')::date >= period.first_day)
  ),
  -- the completed ones: the only orders that count as sales
  my_done as (
    select * from my_orders where my_orders.status = 'done'
  )
  select json_build_object(
    -- money and count of completed orders
    'sales', (select coalesce(sum(my_done.total), 0) from my_done),
    'done', (select count(*) from my_done),
    -- لم تكتمل: rejected, cancelled (incl. refunded) and expired
    'not_done', (select count(*) from my_orders
                 where my_orders.status in ('rejected', 'cancelled', 'expired')),
    -- completed orders per weekday, Sunday (0) to Saturday (6), 0 when none
    'by_day', (select json_agg((select count(*) from my_done
                                where extract(dow from my_done.local_time) = day_number)
                               order by day_number)
               from generate_series(0, 6) as day_number),
    -- completed orders per hour, 0 to 23, 0 when none
    'by_hour', (select json_agg((select count(*) from my_done
                                 where extract(hour from my_done.local_time) = hour_number)
                                order by hour_number)
                from generate_series(0, 23) as hour_number),
    -- sales on every day of the period, 0 on days with no sales. "الكل"
    -- starts at my first completed order; with none the list is empty.
    'by_date', (select coalesce(json_agg(json_build_object(
                         'day', the_day::date,
                         'sales', (select coalesce(sum(my_done.total), 0) from my_done
                                   where my_done.local_time::date = the_day::date))
                       order by the_day), '[]'::json)
                from period,
                     generate_series(
                       coalesce(period.first_day,
                                (select min(my_done.local_time)::date from my_done))::timestamp,
                       period.today::timestamp,
                       interval '1 day') as the_day),
    -- top 5 by pieces sold, ties broken by money. Services count the same.
    -- Grouped by the name at order time, so a renamed product shows up
    -- twice (fine for a demo).
    'top_products', (select coalesce(json_agg(json_build_object(
                              'name', best.name, 'sold', best.sold, 'money', best.money)
                            order by best.sold desc, best.money desc), '[]'::json)
                     from (select order_items.name,
                                  sum(order_items.quantity) as sold,
                                  sum(order_items.price * order_items.quantity) as money
                           from my_done, order_items
                           where order_items.order_id = my_done.id
                           group by order_items.name
                           order by sold desc, money desc
                           limit 5) as best),
    -- NEW: every one of my branches with its sales and completed orders
    -- in the period (0 when none), best-selling first, then by name
    'by_branch', (select coalesce(json_agg(json_build_object(
                           'id', branch_totals.id, 'name', branch_totals.name,
                           'sales', branch_totals.sales, 'done', branch_totals.done)
                         order by branch_totals.sales desc, branch_totals.name), '[]'::json)
                  from (select locations.id, locations.name,
                               (select coalesce(sum(my_done.total), 0) from my_done
                                where my_done.location_id = locations.id) as sales,
                               (select count(*) from my_done
                                where my_done.location_id = locations.id) as done
                        from locations
                        where locations.owner = auth.uid()) as branch_totals)
  );
$$;

-- signed-in users only (dropping the old function dropped its grants)
revoke execute on function public.seller_stats(int, bigint) from public, anon;
grant execute on function public.seller_stats(int, bigint) to authenticated;
