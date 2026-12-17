-- Bill Watch upgrade 6: the Advocate (view only) role.
-- Run once in Supabase → SQL Editor, AFTER upgrade-v5.sql. Safe to run again.
--
-- Advocates sign in and can READ, but never change anything:
--   * print and export tabs (handled in the app)
--   * the MAIC watchlist
--   * the AIGPI review queue, AIGPI internal notes, and review history
-- They do NOT see private MAIC notes, and they can't review, note, watch, or manage people.

-- 1. Allow the new role on people and on access requests.
alter table public.people drop constraint if exists people_role_check;
alter table public.people add constraint people_role_check
  check (role in ('admin','reviewer','maic','advocate'));

alter table public.access_requests drop constraint if exists access_requests_requested_role_check;
alter table public.access_requests add constraint access_requests_requested_role_check
  check (requested_role in ('maic','reviewer','advocate'));

-- 2. A read-only check. Advocates are deliberately NOT reviewers or MAIC members,
--    so every write policy (which checks is_reviewer, is_maic, or is_admin) still refuses them.
create or replace function public.is_advocate() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() = 'advocate', false);
$$;
grant execute on function public.is_advocate() to anon, authenticated;

-- 3. Read access: the watchlist, AIGPI internal notes, and review history.
drop policy if exists "maic and aigpi see the watchlist" on public.maic_watch;
create policy "maic and aigpi see the watchlist" on public.maic_watch for select
  using (public.is_maic() or public.is_reviewer() or public.is_advocate());

drop policy if exists "reviewers read notes" on public.review_notes;
create policy "reviewers read notes" on public.review_notes for select
  using (public.is_reviewer() or public.is_advocate());

drop policy if exists "reviewers read history" on public.review_history;
create policy "reviewers read history" on public.review_history for select
  using (public.is_reviewer() or public.is_advocate());

-- 4. Admins can approve someone as an advocate (same safeguards as upgrade-v4).
create or replace function public.approve_request(req_user uuid, new_role text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.access_requests; existing public.people;
begin
  if not public.is_admin() then raise exception 'Only an admin can approve access'; end if;
  if new_role not in ('admin','reviewer','maic','advocate') then raise exception 'Unknown role %', new_role; end if;
  select * into r from public.access_requests where user_id = req_user;
  if r.user_id is null then raise exception 'That request is no longer waiting'; end if;
  select * into existing from public.people where email = r.email;
  if existing.user_id is not null and existing.user_id <> r.user_id then
    raise exception '% already belongs to another account. Decline this request and check with the person directly.', r.email;
  end if;
  insert into public.people (email, name, role, user_id)
    values (r.email, r.name, new_role, r.user_id)
    on conflict (email) do update set role = excluded.role, user_id = excluded.user_id,
                                      name = coalesce(excluded.name, public.people.name);
  delete from public.access_requests where user_id = req_user;
end $$;
grant execute on function public.approve_request(uuid, text) to authenticated;
