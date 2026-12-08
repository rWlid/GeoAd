-- A branch's number signs straight in.
-- When a store puts a phone on a branch (phone for a fixed branch,
-- driver_phone for a mobile one) and that person signs up, they skip the
-- onboarding form (name, فرد or متجر): they run the branch, so the
-- account is a person (فرد) named after the branch, e.g. "store – الملقا".
-- Only for a store's branch, not an individual's own spot, and only while
-- the profile has no name yet (the form was not filled).

create function public.claim_branch_account()
returns text language plpgsql security definer set search_path = public as $$
declare
  my_phone text;
  branch_name text;
begin
  -- my profile, only while onboarding is not done
  select profiles.phone into my_phone from profiles
  where profiles.id = auth.uid() and coalesce(trim(profiles.name), '') = '';
  if my_phone is null then
    return null;
  end if;

  -- the first store branch that has my number
  select left(coalesce(nullif(trim(owners.business_name), ''),
                       nullif(trim(owners.name), ''), 'متجر')
              || ' – ' || locations.name, 40)
    into branch_name
  from locations join profiles owners on owners.id = locations.owner
  where coalesce(locations.driver_phone, locations.phone) = my_phone
    and locations.owner <> auth.uid()
    and owners.is_business
  order by locations.created_at
  limit 1;
  if branch_name is null then
    return null;
  end if;

  -- a person's account (is_business stays false) named after the branch
  update profiles set name = branch_name where profiles.id = auth.uid();
  return branch_name;
end $$;
revoke execute on function public.claim_branch_account() from public, anon;
grant execute on function public.claim_branch_account() to authenticated;
