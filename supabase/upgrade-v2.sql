-- Bill Watch upgrade 2: people and roles (managed in the app), MAIC watchlist, MAIC notes.
-- Run once in Supabase → SQL Editor → New query, AFTER schema.sql. Safe to run again.
--
-- BEFORE RUNNING: check the admin email on the line marked "FIRST ADMIN" below.

-- ---------------------------------------------------------------- people and roles
-- admin    = AIGPI admin: reviews bills and adds or removes people in the app
-- reviewer = AIGPI reviewer: reviews bills
-- maic     = MAIC member: watchlist and MAIC notes
create table if not exists public.people (
  email      text primary key,
  name       text,
  role       text not null check (role in ('admin','reviewer','maic')),
  added_by   text,
  added_at   timestamptz default now()
);

-- Everyone already on the old reviewer list becomes a reviewer.
insert into public.people (email, name, role)
  select lower(email), name, 'reviewer' from public.reviewers
  on conflict (email) do nothing;

-- FIRST ADMIN: change this address if someone else should manage people.
insert into public.people (email, name, role)
  values ('michael.cassens@umontana.edu', 'Michael Cassens', 'admin')
  on conflict (email) do update set role = 'admin';

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.people where email = lower(coalesce(auth.jwt() ->> 'email', ''));
$$;

create or replace function public.is_reviewer() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() in ('admin','reviewer'), false);
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() = 'admin', false);
$$;

create or replace function public.is_maic() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() = 'maic', false);
$$;

-- Emails are stored lower-case and the adder is recorded.
create or replace function public.stamp_person() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.email := lower(trim(new.email));
  if tg_op = 'INSERT' then
    new.added_by := auth.jwt() ->> 'email';
    new.added_at := now();
  end if;
  return new;
end $$;

drop trigger if exists stamp_person on public.people;
create trigger stamp_person before insert or update on public.people
  for each row execute function public.stamp_person();

-- An admin can't remove or demote the last admin.
create or replace function public.keep_an_admin() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.role = 'admin' and (tg_op = 'DELETE' or new.role <> 'admin')
     and (select count(*) from public.people where role = 'admin') <= 1 then
    raise exception 'Bill Watch needs at least one admin';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;

drop trigger if exists keep_an_admin on public.people;
create trigger keep_an_admin before update or delete on public.people
  for each row execute function public.keep_an_admin();

alter table public.people enable row level security;

drop policy if exists "people see themselves, admins see all" on public.people;
create policy "people see themselves, admins see all" on public.people for select
  using (email = lower(coalesce(auth.jwt() ->> 'email', '')) or public.is_admin());

drop policy if exists "admins add people" on public.people;
create policy "admins add people" on public.people for insert with check (public.is_admin());

drop policy if exists "admins change people" on public.people;
create policy "admins change people" on public.people for update
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "admins remove people" on public.people;
create policy "admins remove people" on public.people for delete using (public.is_admin());

-- ---------------------------------------------------------------- MAIC watchlist
-- Bills MAIC members add to the MAIC tab. Seen by MAIC members and AIGPI, not the public.
create table if not exists public.maic_watch (
  item_key    text primary key,
  bill_label  text,
  added_by    text,
  added_at    timestamptz default now()
);

create or replace function public.stamp_watch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.added_by := auth.jwt() ->> 'email';
  new.added_at := now();
  return new;
end $$;

drop trigger if exists stamp_watch on public.maic_watch;
create trigger stamp_watch before insert on public.maic_watch
  for each row execute function public.stamp_watch();

alter table public.maic_watch enable row level security;

drop policy if exists "maic and aigpi see the watchlist" on public.maic_watch;
create policy "maic and aigpi see the watchlist" on public.maic_watch for select
  using (public.is_maic() or public.is_reviewer());

drop policy if exists "maic add to watchlist" on public.maic_watch;
create policy "maic add to watchlist" on public.maic_watch for insert with check (public.is_maic());

drop policy if exists "maic remove from watchlist" on public.maic_watch;
create policy "maic remove from watchlist" on public.maic_watch for delete using (public.is_maic());

-- ---------------------------------------------------------------- MAIC notes
-- public  = everyone sees it on the bill
-- private = MAIC members and AIGPI only
create table if not exists public.maic_notes (
  id           bigint generated always as identity primary key,
  item_key     text not null,
  bill_label   text,
  note         text not null,
  visibility   text not null check (visibility in ('public','private')),
  author_email text,
  author_name  text,
  created_at   timestamptz default now()
);

create or replace function public.stamp_maic_note() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.author_email := auth.jwt() ->> 'email';
  new.author_name := (select name from public.people where email = lower(new.author_email));
  new.created_at := now();
  return new;
end $$;

drop trigger if exists stamp_maic_note on public.maic_notes;
create trigger stamp_maic_note before insert on public.maic_notes
  for each row execute function public.stamp_maic_note();

alter table public.maic_notes enable row level security;

drop policy if exists "public notes for all, private for maic and aigpi" on public.maic_notes;
create policy "public notes for all, private for maic and aigpi" on public.maic_notes for select
  using (visibility = 'public' or public.is_maic() or public.is_reviewer());

drop policy if exists "maic add notes" on public.maic_notes;
create policy "maic add notes" on public.maic_notes for insert with check (public.is_maic());

drop policy if exists "authors remove their notes" on public.maic_notes;
create policy "authors remove their notes" on public.maic_notes for delete
  using (public.is_maic() and lower(author_email) = lower(coalesce(auth.jwt() ->> 'email', '')));

-- ---------------------------------------------------------------- access for the app
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.people to authenticated;
grant select, insert, delete on public.maic_watch to authenticated;
grant select on public.maic_notes to anon, authenticated;
grant insert, delete on public.maic_notes to authenticated;
grant execute on function public.my_role()     to anon, authenticated;
grant execute on function public.is_reviewer() to anon, authenticated;
grant execute on function public.is_admin()    to anon, authenticated;
grant execute on function public.is_maic()     to anon, authenticated;
