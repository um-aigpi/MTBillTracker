-- Bill Watch upgrade 8: record that advocates agreed to the advocate commitments.
-- Run once in Supabase → SQL Editor, AFTER upgrade-v7.sql. Safe to run again.
-- The Advocate pledge is in the FAQ ("Using Bill Watch with respect"). The app asks advocates to
-- agree before requesting access; this makes the database insist on it too, and shows admins.

alter table public.access_requests add column if not exists commitment_agreed boolean not null default false;
alter table public.access_requests add column if not exists agreed_at timestamptz;

alter table public.access_requests drop constraint if exists advocates_agree;
alter table public.access_requests add constraint advocates_agree
  check (requested_role <> 'advocate' or commitment_agreed) not valid;

-- Stamp the time of agreement on the server, not from the browser.
create or replace function public.stamp_agreement() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.agreed_at := case when new.commitment_agreed then now() else null end;
  return new;
end $$;
drop trigger if exists stamp_agreement on public.access_requests;
create trigger stamp_agreement before insert on public.access_requests
  for each row execute function public.stamp_agreement();
