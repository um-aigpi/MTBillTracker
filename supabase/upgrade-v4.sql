-- Bill Watch upgrade 4: security hardening. Run once in Supabase → SQL Editor, AFTER upgrade-v3.sql.
-- Safe to run again. Nothing you've entered is changed.
--
-- Why: new accounts aren't email-verified (Confirm email is off), so an email address on an
-- account is only a claim. These changes make sure a claimed address can never take over
-- someone else's access on its own. Only an admin's approval can grant access.

-- 1. Linking accounts to the people list by email was a one-time step for accounts made with
--    emailed links (which did prove the address). Record that it's done, so running
--    upgrade-v3.sql again never links a newer, unverified account by email.
create table if not exists public.bw_migrations (name text primary key, ran_at timestamptz default now());
alter table public.bw_migrations enable row level security;          -- no policies: app users can't see it
insert into public.bw_migrations (name) values ('v3-email-link') on conflict do nothing;

-- 2. Approving a request can't move someone's existing access to a different account.
create or replace function public.approve_request(req_user uuid, new_role text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.access_requests; existing public.people;
begin
  if not public.is_admin() then raise exception 'Only an admin can approve access'; end if;
  if new_role not in ('admin','reviewer','maic') then raise exception 'Unknown role %', new_role; end if;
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

-- 3. Sensible size limits, so nobody can fill the database with huge entries.
--    (NOT VALID: existing rows are left alone; new and changed rows are checked.)
do $$ begin
  alter table public.maic_notes add constraint maic_note_length check (char_length(note) <= 4000) not valid;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.review_notes add constraint review_note_length check (char_length(note) <= 4000) not valid;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.reviews add constraint review_public_note_length check (char_length(public_note) <= 4000) not valid;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.access_requests add constraint request_lengths
    check (char_length(coalesce(name,'')) <= 200 and char_length(coalesce(note,'')) <= 1000) not valid;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.maic_watch add constraint watch_lengths
    check (char_length(item_key) <= 100 and char_length(coalesce(bill_label,'')) <= 200) not valid;
exception when duplicate_object then null; end $$;
