-- Ratings: after pickup, the customer rates the store once per order,
-- 1 to 5 stars on four things, with an optional comment. The store page
-- shows the averages.
-- Like orders, the app can't write this table. The only way in is
-- rate_order(), so only the customer of a done order can rate it.

-- 1. Table -----------------------------------------------------------------

-- One row per order (order_id is the key), so an order is rated once.
-- The store is not stored here: it is the owner of the order's branch.
create table public.reviews (
  order_id bigint primary key references public.orders(id) on delete cascade,
  quality smallint not null check (quality between 1 and 5),        -- جودة المنتج
  price smallint not null check (price between 1 and 5),            -- السعر
  speed smallint not null check (speed between 1 and 5),            -- سرعة التجهيز
  communication smallint not null check (communication between 1 and 5), -- التعامل
  comment text check (char_length(comment) <= 300),
  created_at timestamptz not null default now()
);

-- 2. Who can read what -----------------------------------------------------

alter table public.reviews enable row level security;

-- The customer reads their own reviews (so the order card knows it is
-- rated). Nobody else reads the rows; the store page reads the averages
-- from the view below.
create policy "customer reads own reviews"
on public.reviews for select to authenticated
using (
  exists (select 1 from orders
          where orders.id = reviews.order_id
            and orders.customer = auth.uid())
);

-- Each store's averages, one row per store: how many reviews, the
-- average of each of the four, and the overall average of all four.
-- Like the stores view, it runs as its owner, so it can count every
-- review while showing no single one.
create view public.store_ratings as
select locations.owner as store_id,
       count(*) as review_count,
       round(avg(reviews.quality), 1) as quality,
       round(avg(reviews.price), 1) as price,
       round(avg(reviews.speed), 1) as speed,
       round(avg(reviews.communication), 1) as communication,
       round(avg((reviews.quality + reviews.price + reviews.speed
                  + reviews.communication) / 4.0), 1) as overall
from reviews, orders, locations
where orders.id = reviews.order_id
  and locations.id = orders.location_id
group by locations.owner;

grant select on public.store_ratings to authenticated;
revoke select on public.store_ratings from anon;

-- 3. The function ----------------------------------------------------------

-- Customer: rates a done order. Errors are short English words the app
-- turns into Arabic: not_allowed, wrong_status, already_rated.
create function public.rate_order(
  the_order_id bigint,
  quality smallint,
  price smallint,
  speed smallint,
  communication smallint,
  comment text default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  the_order orders%rowtype;
begin
  select * into the_order from orders where orders.id = the_order_id;
  -- only the customer
  if the_order.customer is distinct from auth.uid() then
    raise exception 'not_allowed';
  end if;
  -- only after pickup
  if the_order.status <> 'done' then
    raise exception 'wrong_status';
  end if;
  -- once per order
  if exists (select 1 from reviews where reviews.order_id = the_order_id) then
    raise exception 'already_rated';
  end if;

  -- the checks on the table refuse any star outside 1 to 5
  -- (an empty comment is saved as nothing)
  insert into reviews (order_id, quality, price, speed, communication, comment)
  values (the_order_id, rate_order.quality, rate_order.price, rate_order.speed,
          rate_order.communication, nullif(trim(rate_order.comment), ''));
end $$;

revoke execute on function
  public.rate_order(bigint, smallint, smallint, smallint, smallint, text)
from public, anon;
grant execute on function
  public.rate_order(bigint, smallint, smallint, smallint, smallint, text)
to authenticated;
