-- Fix: "ظاهرة ومفعّلة" in التقارير still counted the ads of a blocked
-- store. A blocked owner's ads are hidden from customers, so they are
-- not active. Only the line marked FIX changed; the grants stay.

-- The numbers for التقارير, in one row. The admin account isn't counted.
create or replace function public.admin_report()
returns json language plpgsql security definer set search_path = public as $$
begin
  -- admins only
  if not is_admin() then
    raise exception 'not_allowed';
  end if;

  return (
    select json_build_object(
      'users_all', user_counts.all_count,
      'users_stores', user_counts.stores,
      'users_customers', user_counts.customers,
      'users_blocked', user_counts.blocked,
      'ads_all', ad_counts.all_count,
      'ads_active', ad_counts.active,
      'ads_hidden', ad_counts.hidden,
      'orders_all', order_counts.all_count,
      'orders_in_progress', order_counts.in_progress,
      'orders_done', order_counts.done,
      'orders_ended', order_counts.ended,
      'disputes_open', dispute_counts.open_count,
      'money_held', order_counts.held,
      'money_released', order_counts.released,
      'money_refunded', order_counts.refunded
    )
    from
      -- users: stores, customers, blocked
      (select count(*) as all_count,
              count(*) filter (where profiles.is_business) as stores,
              count(*) filter (where not profiles.is_business) as customers,
              count(*) filter (where is_blocked(profiles.id)) as blocked
       from profiles
       where not exists (select 1 from admins
                         where admins.user_id = profiles.id)) as user_counts,
      -- ads: active = on by the seller, not hidden by the admin, and
      -- FIX: its owner isn't blocked (same rule as the ads read policy)
      (select count(*) as all_count,
              count(*) filter (where ads.is_active and not is_hidden(ads.id)
                                 and not is_blocked(ads.owner)) as active,
              count(*) filter (where is_hidden(ads.id)) as hidden
       from ads) as ad_counts,
      -- orders by status, and the money by where it is now
      (select count(*) as all_count,
              count(*) filter (where orders.status in ('pending', 'accepted', 'paid')) as in_progress,
              count(*) filter (where orders.status = 'done') as done,
              count(*) filter (where orders.status in ('cancelled', 'rejected', 'expired')) as ended,
              coalesce(sum(orders.total) filter (where orders.escrow = 'held'), 0) as held,
              coalesce(sum(orders.total) filter (where orders.escrow = 'released'), 0) as released,
              coalesce(sum(orders.total) filter (where orders.escrow = 'refunded'), 0) as refunded
       from orders) as order_counts,
      -- open disputes
      (select count(*) as open_count
       from disputes where disputes.status = 'open') as dispute_counts
  );
end $$;
