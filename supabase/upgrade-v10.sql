-- Bill Watch upgrade 10: AIGPI reviewers can mark a bill "Indirect implications".
-- Run once in Supabase → SQL Editor. Safe to run again.
--   confirmed       = Direct: the bill directly implicates Tribal interests (listed first)
--   indirect        = Indirect implications: affects Tribes without naming them (listed after direct bills)
--   not_implicated  = Not implicated
-- Both direct and indirect bills carry the AIGPI tracking flag.

alter table public.reviews drop constraint if exists reviews_tribal_interest_check;
alter table public.reviews add constraint reviews_tribal_interest_check
  check (tribal_interest in ('unreviewed','confirmed','indirect','not_implicated'));

do $$ begin
  if exists (select 1 from information_schema.columns where table_schema='public' and table_name='reviews'
             and column_name='aigpi_tracking' and generation_expression not like '%indirect%') then
    alter table public.reviews drop column aigpi_tracking;
    alter table public.reviews add column aigpi_tracking boolean
      generated always as (tribal_interest in ('confirmed','indirect')) stored;
  end if;
end $$;
