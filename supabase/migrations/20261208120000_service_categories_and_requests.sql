-- Service categories apart from product categories, and requests to add
-- a category.
-- * public.categories stays the one table; is_service tells a service
--   category (سباكة، تصليح جوالات...) from a product one.
-- * Any signed-in user can ask for a category in public.category_requests.
--   The admin approves (the category is added), rejects, or adds a
--   category himself.

-- 1. Categories -----------------------------------------------------------

alter table public.categories
  add column is_service boolean not null default false;

-- id is already an identity column, but its counter is still at 1 (the
-- starting categories were added with their own ids). New ones start at 2000.
alter table public.categories alter column id restart with 2000;

-- "أخرى" goes last in every list (the app orders by sort_order, then id).
update public.categories set sort_order = 1 where public.categories.name = 'أخرى';

-- Starting service categories.
insert into public.categories (id, parent_id, name, is_service, sort_order)
overriding system value values
  (9, null, 'صيانة وتصليح', true, 0),
  (901, 9, 'تصليح جوالات', true, 0),
  (902, 9, 'كمبيوتر ولابتوب', true, 0),
  (903, 9, 'أجهزة منزلية', true, 0),
  (904, 9, 'سيارات', true, 0),
  (905, 9, 'أخرى', true, 1),
  (10, null, 'خدمات منزلية', true, 0),
  (1001, 10, 'سباكة', true, 0),
  (1002, 10, 'كهرباء', true, 0),
  (1003, 10, 'تكييف وتبريد', true, 0),
  (1004, 10, 'نجارة', true, 0),
  (1005, 10, 'دهان', true, 0),
  (1006, 10, 'تنظيف', true, 0),
  (1007, 10, 'نقل عفش', true, 0),
  (1008, 10, 'أخرى', true, 1),
  (11, null, 'خدمات شخصية', true, 0),
  (1101, 11, 'حلاقة وتجميل', true, 0),
  (1102, 11, 'خياطة', true, 0),
  (1103, 11, 'تصوير', true, 0),
  (1104, 11, 'أخرى', true, 1),
  (12, null, 'أخرى', true, 1),
  (1201, 12, 'أخرى', true, 1);

-- A service that sits in a product category moves to the services "أخرى".
update public.products
set category_id = 1201
from public.categories
where public.categories.id = public.products.category_id
  and public.products.is_service
  and not public.categories.is_service;

-- 2. Requests -------------------------------------------------------------

-- parent_id set   = a sub-category under that main category.
-- parent_id empty = a new main category, with sub_names under it.
create table public.category_requests (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  is_service boolean not null,
  parent_id bigint references public.categories (id) on delete cascade,
  sub_names text[] not null default '{}' check (cardinality(sub_names) <= 10),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now()
);

alter table public.category_requests enable row level security;

-- I send a request for myself (always pending), unless I'm blocked.
create policy "users send their own category requests"
on public.category_requests for insert to authenticated
with check (
  public.category_requests.user_id = auth.uid()
  and public.category_requests.status = 'pending'
  and not is_blocked(auth.uid())
);

-- I see my own requests; the admin sees all of them.
create policy "users read their own category requests, admins read all"
on public.category_requests for select to authenticated
using (public.category_requests.user_id = auth.uid() or is_admin());

-- 3. Admin functions ------------------------------------------------------

-- Add one category. A sub-category takes is_service from its main one.
-- A new main category gets "أخرى" under it, so a seller can pick it
-- straight away. Returns the new category's id.
create function public.add_category(p_name text, p_parent bigint, p_is_service boolean)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  v_id bigint;
  v_is_service boolean := p_is_service;
begin
  -- admins only
  if not is_admin() then
    raise exception 'not_allowed';
  end if;

  if p_parent is not null then
    select categories.is_service into v_is_service
    from categories
    where categories.id = p_parent and categories.parent_id is null;
    if not found then
      raise exception 'bad_parent';
    end if;
  end if;

  insert into categories (parent_id, name, is_service)
  values (p_parent, trim(p_name), v_is_service)
  returning categories.id into v_id;

  if p_parent is null then
    insert into categories (parent_id, name, is_service, sort_order)
    values (v_id, 'أخرى', v_is_service, 1);
  end if;

  return v_id;
end $$;

-- Approve a pending request: add its category (and its sub_names).
create function public.approve_category_request(p_request bigint)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_request category_requests;
  v_main bigint;
  v_sub text;
begin
  -- admins only
  if not is_admin() then
    raise exception 'not_allowed';
  end if;

  select * into v_request
  from category_requests
  where category_requests.id = p_request and category_requests.status = 'pending';
  if not found then
    raise exception 'not_pending';
  end if;

  v_main := add_category(v_request.name, v_request.parent_id, v_request.is_service);
  if v_request.parent_id is null then
    foreach v_sub in array v_request.sub_names loop
      if trim(v_sub) <> '' then
        perform add_category(v_sub, v_main, v_request.is_service);
      end if;
    end loop;
  end if;

  update category_requests set status = 'approved'
  where category_requests.id = p_request;
end $$;

-- Reject a pending request.
create function public.reject_category_request(p_request bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  -- admins only
  if not is_admin() then
    raise exception 'not_allowed';
  end if;

  update category_requests set status = 'rejected'
  where category_requests.id = p_request and category_requests.status = 'pending';
end $$;

revoke execute on function public.add_category(text, bigint, boolean) from public, anon;
revoke execute on function public.approve_category_request(bigint) from public, anon;
revoke execute on function public.reject_category_request(bigint) from public, anon;
grant execute on function public.add_category(text, bigint, boolean) to authenticated;
grant execute on function public.approve_category_request(bigint) to authenticated;
grant execute on function public.reject_category_request(bigint) to authenticated;
