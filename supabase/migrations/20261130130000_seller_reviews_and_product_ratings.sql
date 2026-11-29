-- Two additions to ratings:
-- 1. The seller sees the customer's rating on each done order.
-- 2. The customer also rates each product or service in the order, 1 to
--    5 stars, and every product shows its average.

-- 1. The branch owner reads the reviews of their orders -------------------
-- (The customer already reads their own; see the reviews migration.)
create policy "branch owner reads reviews of their orders"
on public.reviews for select to authenticated
using (
  exists (select 1 from orders, locations
          where orders.id = reviews.order_id
            and locations.id = orders.location_id
            and locations.owner = auth.uid())
);

-- 2. Stars for each product in the order ----------------------------------

-- One row per product of a rated order. It points at the order's own
-- item, so only a product that is really in the order can be rated.
create table public.review_items (
  order_id bigint not null,
  product_id bigint not null,
  stars smallint not null check (stars between 1 and 5),
  primary key (order_id, product_id),
  foreign key (order_id, product_id)
    references public.order_items(order_id, product_id) on delete cascade
);

alter table public.review_items enable row level security;

-- The seller sees the stars on each product of their orders.
create policy "branch owner reads review items of their orders"
on public.review_items for select to authenticated
using (
  exists (select 1 from orders, locations
          where orders.id = review_items.order_id
            and locations.id = orders.location_id
            and locations.owner = auth.uid())
);

-- Each product's average and how many rated it, for everyone signed in.
create view public.product_ratings as
select review_items.product_id,
       count(*) as review_count,
       round(avg(review_items.stars), 1) as average
from review_items
group by review_items.product_id;

grant select on public.product_ratings to authenticated;
revoke select on public.product_ratings from anon;

-- rate_order gets one more parameter: the products' stars,
-- items = [{"product_id": 5, "stars": 4}, ...]
drop function public.rate_order(bigint, smallint, smallint, smallint, smallint, text);

create function public.rate_order(
  the_order_id bigint,
  quality smallint,
  price smallint,
  speed smallint,
  communication smallint,
  comment text default null,
  items jsonb default '[]'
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

  -- the store (an empty comment is saved as nothing)
  insert into reviews (order_id, quality, price, speed, communication, comment)
  values (the_order_id, rate_order.quality, rate_order.price, rate_order.speed,
          rate_order.communication, nullif(trim(rate_order.comment), ''));

  -- each product. A product not in this order, or stars outside 1 to 5,
  -- stops everything: the whole function is one transaction.
  insert into review_items (order_id, product_id, stars)
  select the_order_id, rated.product_id, rated.stars
  from jsonb_to_recordset(rate_order.items) as rated(product_id bigint, stars smallint);
end $$;

revoke execute on function
  public.rate_order(bigint, smallint, smallint, smallint, smallint, text, jsonb)
from public, anon;
grant execute on function
  public.rate_order(bigint, smallint, smallint, smallint, smallint, text, jsonb)
to authenticated;
