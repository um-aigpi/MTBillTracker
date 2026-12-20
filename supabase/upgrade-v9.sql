-- Bill Watch upgrade 9: let the 4-hour update read alert settings with the Secret key.
-- Run once in Supabase → SQL Editor. Safe to run again.
--
-- The Secret key acts as Supabase's "service_role". Newer Supabase projects don't give that role
-- access to tables automatically, which shows up in the update's log as
-- "permission denied for table push_subscriptions". These grants fix that. The app never uses
-- the Secret key; it lives only in GitHub secrets.

grant usage on schema public to service_role;
grant select on public.people, public.alert_prefs, public.maic_watch, public.maic_members to service_role;
grant select, delete on public.push_subscriptions to service_role;
