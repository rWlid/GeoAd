-- Locks two profile columns that every user could change on their own row:
--
-- 1. is_business: store or customer is chosen once, in the onboarding form,
--    and stays. Before this, a customer could set is_business = true through
--    the API and then add branches, products and ads, skipping the rule
--    "stores only" that those tables check.
-- 2. phone: fixed to the number the account signed up with. Drivers are
--    matched to mobile branches by phone, so a changed phone could take over
--    a branch whose driver hasn't signed up yet.
--
-- The app needs no change: the onboarding form still saves the type while
-- the profile has no name yet, and name, store name and logo stay editable.
-- To change an account type later, run SQL in the dashboard (auth.uid() is
-- empty there, so the trigger lets it through).

-- 1. Which columns the app may update ---------------------------------------
-- Not phone, email, id or created_at. RLS still limits it to my own row.
revoke update on public.profiles from authenticated;
grant update (name, business_name, business_logo, is_business)
  on public.profiles to authenticated;

-- 2. The account type is fixed once onboarding is done ------------------------
-- Onboarding is done when the profile has a name. The name can't be emptied
-- again, or emptying it would reopen the type.
-- Errors are short English words the app turns into Arabic.
create function public.lock_profile_type()
returns trigger language plpgsql as $$
begin
  if auth.uid() is null then
    return new; -- the SQL Editor / service role: allowed
  end if;
  if coalesce(trim(old.name), '') <> '' then
    if coalesce(trim(new.name), '') = '' then
      raise exception 'name_required';
    end if;
    if new.is_business is distinct from old.is_business then
      raise exception 'account_type_locked';
    end if;
  end if;
  return new;
end $$;

create trigger profiles_lock_type
before update on public.profiles
for each row execute function public.lock_profile_type();

revoke execute on function public.lock_profile_type() from public, anon, authenticated;

-- 3. A new profile carries the phone and email it signed up with -------------
-- The fake OTP signs in as <phone>@phone.geoad.app, so the signed-in email
-- proves the phone. A new profile is also always a customer until the
-- onboarding form saves the type, so the type is never set on insert.
drop policy "users create their own profile" on public.profiles;
create policy "users create their own profile" on public.profiles
for insert to authenticated
with check (
  id = auth.uid()
  and phone || '@phone.geoad.app' = auth.jwt() ->> 'email'
  and (email is null or email = auth.jwt() ->> 'email')
  and not coalesce(is_business, false)
);
