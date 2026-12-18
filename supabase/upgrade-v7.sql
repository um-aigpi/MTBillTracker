-- Bill Watch upgrade 7: app alerts (notifications on phones and computers).
-- Run once in Supabase → SQL Editor, AFTER upgrade-v6.sql. Safe to run again.
--
-- Only signed-in people with approved access can turn on alerts. Each person sees and changes
-- only their own alert settings and devices. The 4-hour update reads them with the secret key
-- (kept in GitHub secrets, never in the app) to send the alerts.

-- What each person wants to hear about.
create table if not exists public.alert_prefs (
  user_id    uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  watchlist  boolean not null default true,     -- bills on the MAIC watchlist
  members    text[]  not null default '{*}',    -- MAIC members' bills: '{*}' = all members, '{}' = none
  flagged    boolean not null default false,    -- every bill flagged for Tribal interests
  kinds      text[]  not null default '{flagged,consultation,hearing,moves,aigpi}',
  updated_at timestamptz default now(),
  constraint alert_members_size check (coalesce(array_length(members,1),0) <= 60),
  constraint alert_kinds_known check (kinds <@ array['flagged','consultation','hearing','moves','aigpi']::text[])
);

-- The devices (browsers and phones) where a person turned alerts on.
create table if not exists public.push_subscriptions (
  endpoint   text primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  p256dh     text not null,
  auth       text not null,
  created_at timestamptz default now(),
  constraint push_endpoint_https check (endpoint like 'https://%' and char_length(endpoint) <= 1000),
  constraint push_key_sizes check (char_length(p256dh) <= 200 and char_length(auth) <= 100)
);
create index if not exists push_subscriptions_user on public.push_subscriptions (user_id);

alter table public.alert_prefs enable row level security;
alter table public.push_subscriptions enable row level security;

drop policy if exists "read your own alert settings" on public.alert_prefs;
create policy "read your own alert settings" on public.alert_prefs for select using (user_id = auth.uid());
drop policy if exists "save your own alert settings" on public.alert_prefs;
create policy "save your own alert settings" on public.alert_prefs for insert
  with check (user_id = auth.uid() and public.my_role() is not null);
drop policy if exists "change your own alert settings" on public.alert_prefs;
create policy "change your own alert settings" on public.alert_prefs for update
  using (user_id = auth.uid()) with check (user_id = auth.uid() and public.my_role() is not null);
drop policy if exists "remove your own alert settings" on public.alert_prefs;
create policy "remove your own alert settings" on public.alert_prefs for delete using (user_id = auth.uid());

drop policy if exists "see your own devices" on public.push_subscriptions;
create policy "see your own devices" on public.push_subscriptions for select using (user_id = auth.uid());
drop policy if exists "remove your own devices" on public.push_subscriptions;
create policy "remove your own devices" on public.push_subscriptions for delete using (user_id = auth.uid());
-- Devices are added only through register_push() below.

-- Turn alerts on for this device. If someone else had alerts on this same browser (a shared
-- computer), the device now belongs to whoever is signed in.
create or replace function public.register_push(p_endpoint text, p_p256dh text, p_auth text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or public.my_role() is null then
    raise exception 'Only people with approved access can turn on alerts';
  end if;
  insert into public.push_subscriptions (endpoint, user_id, p256dh, auth)
    values (p_endpoint, auth.uid(), p_p256dh, p_auth)
    on conflict (endpoint) do update set user_id = excluded.user_id, p256dh = excluded.p256dh,
                                         auth = excluded.auth, created_at = now();
end $$;

grant select, insert, update, delete on public.alert_prefs to authenticated;
grant select, delete on public.push_subscriptions to authenticated;
revoke all on function public.register_push(text, text, text) from public, anon;
grant execute on function public.register_push(text, text, text) to authenticated;

-- When someone's access is removed, stop their alerts.
create or replace function public.drop_alerts_for_removed() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.user_id is not null then
    delete from public.push_subscriptions where user_id = old.user_id;
    delete from public.alert_prefs where user_id = old.user_id;
  end if;
  return old;
end $$;
drop trigger if exists drop_alerts_for_removed on public.people;
create trigger drop_alerts_for_removed after delete on public.people
  for each row execute function public.drop_alerts_for_removed();
