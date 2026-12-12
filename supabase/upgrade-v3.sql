-- Bill Watch upgrade 3: password sign-in, access requests approved by an admin.
-- Run once in Supabase → SQL Editor, AFTER upgrade-v2.sql. Safe to run again.
--
-- Access is tied to each person's account (not just an email address), and only an admin
-- can grant it. People create an account with email and password, ask for access in the app,
-- and an admin approves them on the People page. No emails are sent for everyday sign-in.

alter table public.people add column if not exists user_id uuid unique;

-- One time only: link people already on the list to accounts they created earlier with an
-- emailed link or code (those proved the address). upgrade-v4.sql marks this as done, so it
-- never links a newer account, whose email isn't verified. New people are added by approval.
create table if not exists public.bw_migrations (name text primary key, ran_at timestamptz default now());
alter table public.bw_migrations enable row level security;
do $$ begin
  if not exists (select 1 from public.bw_migrations where name = 'v3-email-link') then
    update public.people p set user_id = u.id
      from auth.users u
      where p.user_id is null and lower(u.email) = p.email;
    insert into public.bw_migrations (name) values ('v3-email-link');
  end if;
end $$;

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.people where user_id = auth.uid();
$$;

drop policy if exists "people see themselves, admins see all" on public.people;
create policy "people see themselves, admins see all" on public.people for select
  using (user_id = auth.uid() or public.is_admin());

-- ---------------------------------------------------------------- access requests
create table if not exists public.access_requests (
  user_id         uuid primary key,
  email           text,
  name            text,
  requested_role  text not null check (requested_role in ('maic','reviewer')),
  note            text,
  created_at      timestamptz default now()
);

-- The request always carries the account it came from; nobody can file one for someone else.
create or replace function public.stamp_request() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.user_id := auth.uid();
  new.email := lower(auth.jwt() ->> 'email');
  new.created_at := now();
  return new;
end $$;

drop trigger if exists stamp_request on public.access_requests;
create trigger stamp_request before insert on public.access_requests
  for each row execute function public.stamp_request();

alter table public.access_requests enable row level security;

drop policy if exists "ask for yourself" on public.access_requests;
create policy "ask for yourself" on public.access_requests for insert
  with check (auth.uid() is not null and user_id = auth.uid());

drop policy if exists "see your own request, admins see all" on public.access_requests;
create policy "see your own request, admins see all" on public.access_requests for select
  using (user_id = auth.uid() or public.is_admin());

drop policy if exists "withdraw yours, admins decline" on public.access_requests;
create policy "withdraw yours, admins decline" on public.access_requests for delete
  using (user_id = auth.uid() or public.is_admin());

-- Admins approve a request with the role they choose.
create or replace function public.approve_request(req_user uuid, new_role text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.access_requests;
begin
  if not public.is_admin() then raise exception 'Only an admin can approve access'; end if;
  if new_role not in ('admin','reviewer','maic') then raise exception 'Unknown role %', new_role; end if;
  select * into r from public.access_requests where user_id = req_user;
  if r.user_id is null then raise exception 'That request is no longer waiting'; end if;
  insert into public.people (email, name, role, user_id)
    values (r.email, r.name, new_role, r.user_id)
    on conflict (email) do update set role = excluded.role, user_id = excluded.user_id,
                                      name = coalesce(excluded.name, public.people.name);
  delete from public.access_requests where user_id = req_user;
end $$;

-- How many requests are waiting: a number only, so the hourly GitHub check can tell admins.
create or replace function public.pending_access_requests() returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.access_requests;
$$;

grant select, insert, delete on public.access_requests to authenticated;
grant execute on function public.pending_access_requests() to anon, authenticated;
grant execute on function public.approve_request(uuid, text) to authenticated;
grant execute on function public.my_role() to anon, authenticated;
