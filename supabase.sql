-- Run this whole file once in Supabase: SQL Editor -> New query -> paste -> Run.

create table if not exists pg_monthly (
  pg_code        text    not null,
  month          text    not null check (month ~ '^\d{4}-(0[1-9]|1[0-2])$'),
  beds           int,
  occupied       int,
  collected      numeric not null default 0,
  salaries       numeric not null default 0,
  expenses       numeric not null default 0,
  expenses_by_cat jsonb  not null default '{}',
  updated_at     timestamptz not null default now(),
  primary key (pg_code, month)
);

-- No policies on purpose: the website key can NOT read or edit this table directly.
alter table pg_monthly enable row level security;

-- The only thing the website may do: add or update one month of totals.
create or replace function submit_monthly(
  p_code text, p_month text, p_beds int, p_occupied int,
  p_collected numeric, p_salaries numeric, p_expenses numeric, p_by_cat jsonb
) returns void language plpgsql security definer set search_path = public as $$
begin
  if p_code is null or length(p_code) < 6 or length(p_code) > 40 then raise exception 'bad code'; end if;
  if p_month !~ '^\d{4}-(0[1-9]|1[0-2])$' then raise exception 'bad month'; end if;
  if least(p_collected, p_salaries, p_expenses) < 0 then raise exception 'negative amount'; end if;
  insert into pg_monthly(pg_code, month, beds, occupied, collected, salaries, expenses, expenses_by_cat)
  values (p_code, p_month, p_beds, p_occupied, p_collected, p_salaries, p_expenses, coalesce(p_by_cat, '{}'))
  on conflict (pg_code, month) do update set
    beds = excluded.beds,
    occupied = coalesce(excluded.occupied, pg_monthly.occupied),
    collected = excluded.collected, salaries = excluded.salaries,
    expenses = excluded.expenses, expenses_by_cat = excluded.expenses_by_cat,
    updated_at = now();
end $$;

revoke all on function submit_monthly(text,text,int,int,numeric,numeric,numeric,jsonb) from public;
grant execute on function submit_monthly(text,text,int,int,numeric,numeric,numeric,jsonb) to anon;

-- Your summary. Run:  select * from show_summary();
create or replace function show_summary()
returns table (report_month text, pgs bigint, beds bigint, occupied bigint, occupancy_pct numeric,
               collected numeric, salaries numeric, expenses numeric, net_profit numeric, net_per_bed numeric)
language sql as $$
  select m.month, count(*), sum(m.beds), sum(m.occupied),
         round(100.0 * sum(m.occupied) / nullif(sum(m.beds), 0), 1),
         sum(m.collected), sum(m.salaries), sum(m.expenses),
         sum(m.collected - m.salaries - m.expenses),
         round(sum(m.collected - m.salaries - m.expenses) / nullif(sum(m.beds), 0), 0)
  from pg_monthly m group by m.month order by m.month desc;
$$;
revoke execute on function show_summary() from public, anon, authenticated;
