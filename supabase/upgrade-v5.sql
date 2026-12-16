-- Bill Watch upgrade 5: the MAIC member list, managed in the app.
-- Run once in Supabase → SQL Editor, AFTER upgrade-v4.sql. Safe to run again.
--
-- Admins add and remove MAIC members on the People page; nothing is hard-coded.
-- Members' names are public (they're legislators), so anyone can read the list.
-- Only admins can change it.

create table if not exists public.maic_members (
  id          bigint generated always as identity primary key,
  name        text not null,            -- as shown in the app, e.g. "Shelly Fyant"
  match_names text,                     -- optional other spellings, separated by semicolons
  active      boolean not null default true,   -- false = kept, but hidden from the member menu
  added_by    text,
  added_at    timestamptz default now(),
  constraint maic_member_name_length check (char_length(name) between 2 and 100),
  constraint maic_member_match_length check (char_length(coalesce(match_names,'')) <= 300)
);
create unique index if not exists maic_members_name_key on public.maic_members (lower(name));

create or replace function public.stamp_maic_member() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.name := btrim(new.name);
  new.match_names := nullif(btrim(coalesce(new.match_names,'')), '');
  if tg_op = 'INSERT' then
    new.added_by := lower(coalesce(auth.jwt() ->> 'email', ''));
    new.added_at := now();
  else
    new.added_by := old.added_by; new.added_at := old.added_at;
  end if;
  return new;
end $$;
drop trigger if exists stamp_maic_member on public.maic_members;
create trigger stamp_maic_member before insert or update on public.maic_members
  for each row execute function public.stamp_maic_member();

alter table public.maic_members enable row level security;
drop policy if exists "anyone reads MAIC members" on public.maic_members;
create policy "anyone reads MAIC members" on public.maic_members for select using (true);
drop policy if exists "admins add MAIC members" on public.maic_members;
create policy "admins add MAIC members" on public.maic_members for insert with check (public.is_admin());
drop policy if exists "admins change MAIC members" on public.maic_members;
create policy "admins change MAIC members" on public.maic_members for update using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admins remove MAIC members" on public.maic_members;
create policy "admins remove MAIC members" on public.maic_members for delete using (public.is_admin());

grant select on public.maic_members to anon, authenticated;
grant insert, update, delete on public.maic_members to authenticated;

-- Starting list (2027 session). Spellings follow Bill Explorer where they differ:
-- Natalie O'Neal is listed there as "Natalie Weeks O'Neal", so both spellings match.
insert into public.maic_members (name, match_names) values
  ('Shelly Fyant', null),
  ('Jacinda Morigeau', null),
  ('Shane Morigeau', null),
  ('Tyson Running Wolf', null),
  ('Lona Running Wolf', null),
  ('Chip Fitzpatrick', null),
  ('Thedis Crowe', null),
  ('Donavon Hawk', null),
  ('Katie Fire Thunder', null),
  ('Mike Fox', null),
  ('Jade Sooktis', null),
  ('Natalie O''Neal', 'Natalie Weeks O''Neal'),
  ('Erin Farris-Olsen', null),
  ('Jonathan Windy Boy', null)
on conflict do nothing;
