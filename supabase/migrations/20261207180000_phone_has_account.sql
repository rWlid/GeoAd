-- Is this number someone's own account? Then a store can't put it on a branch:
-- that person must delete their account first.
-- Allowed: my own number, and a number already on one of my branches.
create function public.phone_has_account(p_phone text)
returns boolean language sql security definer set search_path = public as $$
  select exists (
           select 1 from profiles
           where profiles.phone = p_phone
             and profiles.id <> auth.uid()
             and coalesce(trim(profiles.name), '') <> ''
         )
     and not exists (
           select 1 from locations
           where coalesce(locations.driver_phone, locations.phone) = p_phone
             and locations.owner = auth.uid()
         );
$$;

revoke execute on function public.phone_has_account(text) from public, anon;
grant execute on function public.phone_has_account(text) to authenticated;
