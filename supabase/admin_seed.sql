-- Makes 0500000000 the admin (إدارة GeoAd). Run once in the SQL Editor,
-- after the admin migration and after signing in once in the app with
-- 0500000000 / 1234 (that creates the account and its profiles row).
insert into admins (user_id)
select profiles.id from profiles where profiles.phone = '0500000000'
on conflict do nothing;

update profiles set name = 'إدارة GeoAd' where profiles.phone = '0500000000';
