-- InsideTeam: MOD-04 Budget Monitoring. Operational expense claims, private
-- receipts, Finance verification, monthly budgets and monthly reviews.
-- Run after 0004_subcontractor_completion.sql in the Supabase SQL Editor.
-- Safe to run again: it deletes no data.
begin;

-- 1. Finance role ------------------------------------------------------------
-- Finance reads every project (to verify its claims) but cannot change one.
alter table public.user_profiles drop constraint if exists user_profiles_role_check;
alter table public.user_profiles add constraint user_profiles_role_check
  check (role in ('staff', 'admin', 'finance'));

create or replace function private.is_finance() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_profiles where id = auth.uid() and role = 'finance'
  );
$$;
revoke all on function private.is_finance() from public, anon;
grant execute on function private.is_finance() to authenticated;

drop policy if exists "read assigned projects or admin" on public.projects;
create policy "read assigned projects or admin" on public.projects for select to authenticated
  using ((select private.is_admin()) or (select private.is_finance()) or private.is_member(id));

-- 2. Tables ------------------------------------------------------------------
-- Every read and write goes through the functions in section 4.
create table if not exists public.claim_categories (
  id smallint primary key,
  name text not null unique
);
create table if not exists public.claim_subcategories (
  id smallint primary key,
  category_id smallint not null references public.claim_categories(id),
  name text not null,
  unique (category_id, name)
);

insert into public.claim_categories (id, name) values
  (1, 'Petty Cash'), (2, 'Entertainment'), (3, 'Machinery'), (4, 'Transportation'), (5, 'Accommodation'),
  (6, 'Travelling'), (7, 'Site Expenses'), (8, 'Material Purchase'), (9, 'Communication'), (10, 'Staff Welfare')
on conflict (id) do update set name = excluded.name;

-- Subcategory id = category * 100 + its position.
insert into public.claim_subcategories (id, category_id, name)
select c.id * 100 + s.n, c.id, s.name
from (values
  (1, array['Stationery & Office Supplies', 'Printing & Photocopy', 'Site Consumables', 'Small Tools & Accessories',
    'Refreshments', 'Minor Repair', 'Other Petty Cash']),
  (2, array['Client Meeting', 'Client Meals', 'Business Entertainment', 'Consultant Meeting',
    'Refreshments for Meeting', 'Other Entertainment']),
  (3, array['Excavator Rental', 'Mobile Crane Rental', 'Skylift Rental', 'Lorry Rental', 'Backhoe Rental',
    'Machinery Fuel', 'Machinery Repair & Maintenance', 'Other Machinery']),
  (4, array['Fuel', 'Toll', 'Parking', 'Mileage', 'Vehicle Rental', 'Other Transportation']),
  (5, array['Hotel', 'Homestay', 'Lodging', 'Other Accommodation']),
  (6, array['Travel Allowance', 'Outstation Expenses', 'Ferry / Flight Ticket', 'Other Travelling']),
  (7, array['Site Cleaning', 'Temporary Facilities', 'Site Utilities', 'Water & Electricity', 'Other Site Expenses']),
  (8, array['Construction Consumables', 'Electrical Materials', 'Hardware Items', 'Urgent Material Purchase', 'Other Material']),
  (9, array['Mobile Top-up', 'Internet', 'Communication Expenses', 'Other Communication']),
  (10, array['Staff Meals', 'Staff Refreshments', 'Staff Welfare', 'Other Staff Welfare'])
) c(id, names) cross join lateral unnest(c.names) with ordinality s(name, n)
on conflict (id) do update set name = excluded.name;

-- One amount per project per month. "month" is always the first day.
create table if not exists public.monthly_budgets (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete restrict,
  month date not null check (extract(day from month) = 1),
  amount numeric(12, 2) not null check (amount >= 0),
  set_by uuid references public.user_profiles(id) on delete set null,
  unique (project_id, month)
);

create table if not exists public.expense_claims (
  id uuid primary key default gen_random_uuid(),
  claim_no bigint generated always as identity unique,
  project_id uuid not null references public.projects(id) on delete restrict,
  subcategory_id smallint not null references public.claim_subcategories(id),
  description text not null check (char_length(description) between 1 and 1000),
  -- The day the money was spent. It decides the month the claim counts in.
  claim_date date not null,
  claimant_id uuid references public.user_profiles(id) on delete set null,
  -- Kept as text, so the record survives the account.
  claimant_name text not null,
  amount numeric(12, 2) not null check (amount > 0),
  receipt_path text not null unique,
  receipt_name text not null check (char_length(receipt_name) between 1 and 200),
  -- One status, so the approval, Finance and hardcopy statuses cannot disagree.
  status text not null default 'pending_receipt'
    check (status in ('pending_receipt', 'pending_finance', 'verified', 'rejected')),
  receipt_received_by text,
  receipt_received_at timestamptz,
  decided_by text,
  decided_at timestamptz,
  -- Why the claim was rejected, or why its verification was undone.
  finance_note text,
  submitted_at timestamptz not null default now(),
  constraint verified_has_receipt check (status not in ('pending_finance', 'verified') or receipt_received_at is not null),
  constraint decision_is_recorded check (status not in ('verified', 'rejected') or decided_at is not null)
);
create index if not exists claims_date on public.expense_claims (claim_date);
create index if not exists claims_claimant on public.expense_claims (claimant_id, claim_date);

-- project_id is null for a review of all projects together.
create table if not exists public.monthly_reviews (
  id uuid primary key default gen_random_uuid(),
  month date not null check (extract(day from month) = 1),
  project_id uuid references public.projects(id) on delete restrict,
  -- The figures on the day the review was saved.
  figures jsonb not null,
  unusual text,
  remarks text not null check (char_length(remarks) between 1 and 4000),
  corrective_actions text,
  reviewed_by text not null,
  review_date date not null
);
create unique index if not exists one_review_per_month on public.monthly_reviews
  (month, coalesce(project_id, '00000000-0000-0000-0000-000000000000'));

-- Change history goes to audit_log, through the trigger from 0004.
do $$
declare t text;
begin
  foreach t in array array['claim_categories', 'claim_subcategories', 'monthly_budgets', 'expense_claims', 'monthly_reviews']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
  foreach t in array array['monthly_budgets', 'expense_claims', 'monthly_reviews']
  loop
    execute format('drop trigger if exists write_audit on public.%I', t);
    execute format('create trigger write_audit after insert or update or delete on public.%I
      for each row execute function private.write_audit()', t);
  end loop;
end;
$$;

-- 3. Shared checks and figures -----------------------------------------------
create or replace function private.require_finance() returns void
language plpgsql stable set search_path = '' as $$
begin
  if not private.is_finance() then
    raise exception 'Only Finance can do this.' using errcode = '42501';
  end if;
end;
$$;

create or replace function private.require_budget_reader() returns void
language plpgsql stable set search_path = '' as $$
begin
  if not (private.is_finance() or private.is_admin()) then
    raise exception 'Only Finance and admins can see this.' using errcode = '42501';
  end if;
end;
$$;

-- Locks the claim for a Finance action, so two people cannot act on it at once.
create or replace function private.finance_claim(p_claim uuid) returns public.expense_claims
language plpgsql set search_path = '' as $$
declare
  c public.expense_claims;
begin
  perform private.require_finance();
  select * into c from public.expense_claims where id = p_claim for update;
  if c.id is null then
    raise exception 'Claim not found.';
  end if;
  if c.claimant_id = auth.uid() then
    raise exception 'You cannot check your own claim. Another Finance user must do it.';
  end if;
  return c;
end;
$$;

create or replace function private.claim_view(c public.expense_claims) returns jsonb
language sql stable set search_path = '' as $$
  select to_jsonb(c) - 'claimant_id' || jsonb_build_object(
    'is_mine', c.claimant_id is not distinct from auth.uid(),
    'project', p.name, 'project_code', p.code,
    'category_id', s.category_id, 'category', g.name, 'subcategory', s.name,
    -- Finance is told about lookalikes; it decides whether they are duplicates.
    'similar', case when private.is_finance() then coalesce((
      select jsonb_agg(x.claim_no order by x.claim_no) from public.expense_claims x
      where x.id <> c.id and x.status <> 'rejected' and x.claim_date = c.claim_date
        and x.amount = c.amount and x.subcategory_id = c.subcategory_id), '[]') else '[]' end)
  from public.projects p, public.claim_subcategories s join public.claim_categories g on g.id = s.category_id
  where p.id = c.project_id and s.id = c.subcategory_id;
$$;

-- The one place a month's figures are worked out for a review. Only verified
-- claims are expenses.
create or replace function private.month_figures(p_month date, p_project uuid) returns jsonb
language sql stable set search_path = '' as $$
  with claims as (
    select c.*, s.category_id from public.expense_claims c join public.claim_subcategories s on s.id = c.subcategory_id
    where c.claim_date >= p_month and c.claim_date < (p_month + interval '1 month')::date
      and (p_project is null or c.project_id = p_project)
  )
  select jsonb_build_object(
    'allocation', (select sum(amount) from public.monthly_budgets
      where month = p_month and (p_project is null or project_id = p_project)),
    'verified', (select coalesce(sum(amount), 0) from claims where status = 'verified'),
    'outstanding_count', (select count(*) from claims where status in ('pending_receipt', 'pending_finance')),
    'outstanding_amount', (select coalesce(sum(amount), 0) from claims where status in ('pending_receipt', 'pending_finance')),
    'categories', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'amount', t.amount) order by t.amount desc)
      from (select category_id, sum(amount) as amount from claims where status = 'verified' group by category_id) t
      join public.claim_categories g on g.id = t.category_id), '[]'));
$$;

-- 4. Functions the app calls -------------------------------------------------
create or replace function public.budget_categories() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'subcategories', (
    select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.id)
    from public.claim_subcategories s where s.category_id = g.id)) order by g.id)
  from public.claim_categories g;
$$;

-- Staff get their own claims, Finance and admins get everyone's. With
-- p_waiting, every unfinished claim of any year, oldest first.
create or replace function public.budget_claims(p_year int, p_waiting boolean) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_all boolean := private.is_finance() or private.is_admin();
begin
  if auth.uid() is null then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(private.claim_view(c) order by
      case when p_waiting then c.submitted_at end, c.claim_date desc, c.claim_no desc)
    from public.expense_claims c
    where (v_all or c.claimant_id = auth.uid())
      and case when p_waiting then c.status in ('pending_receipt', 'pending_finance')
        else c.claim_date >= make_date(p_year, 1, 1) and c.claim_date < make_date(p_year + 1, 1, 1) end), '[]');
end;
$$;

-- Sends a new claim, or corrects the caller's own claim that Finance has not
-- started on or has rejected. Either way it starts again at pending_receipt.
create or replace function public.budget_save_claim(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid := (p ->> 'id')::uuid;
  v_project uuid := (p ->> 'project_id')::uuid;
  v_date date := private.check_date((p ->> 'claim_date')::date);
  v_amount numeric := (p ->> 'amount')::numeric;
  v_path text := p ->> 'receipt_path';
  c public.expense_claims;
begin
  if auth.uid() is null or not (private.can_use_project(v_project::text) or private.is_finance()) then
    raise exception 'You are not assigned to this project.' using errcode = '42501';
  end if;
  if v_amount is null or v_amount <> round(v_amount, 2) then
    raise exception 'Enter the amount in ringgit and sen.';
  end if;
  if v_id is not null then
    select * into c from public.expense_claims where id = v_id for update;
    if c.id is null or c.claimant_id is distinct from auth.uid() then
      raise exception 'You can only change your own claims.' using errcode = '42501';
    end if;
    if c.status not in ('pending_receipt', 'rejected') then
      raise exception 'Finance is already handling this claim, so it cannot be changed.';
    end if;
  end if;
  -- The receipt must be a file this user uploaded. Files cannot be replaced.
  if v_path is distinct from c.receipt_path and (split_part(v_path, '/', 2) <> auth.uid()::text
    or not exists (select 1 from storage.objects where bucket_id = 'receipts' and name = v_path)) then
    raise exception 'Attach the receipt.';
  end if;
  if v_id is null then
    insert into public.expense_claims (project_id, subcategory_id, description, claim_date, claimant_id, claimant_name,
      amount, receipt_path, receipt_name)
    values (v_project, (p ->> 'subcategory_id')::smallint, trim(p ->> 'description'), v_date, auth.uid(),
      private.user_name(auth.uid()), v_amount, v_path, p ->> 'receipt_name')
    returning id into v_id;
  else
    update public.expense_claims set project_id = v_project, subcategory_id = (p ->> 'subcategory_id')::smallint,
      description = trim(p ->> 'description'), claim_date = v_date, amount = v_amount, receipt_path = v_path,
      receipt_name = p ->> 'receipt_name', status = 'pending_receipt', receipt_received_by = null,
      receipt_received_at = null, decided_by = null, decided_at = null, finance_note = null, submitted_at = now()
    where id = v_id;
  end if;
  return v_id;
end;
$$;

create or replace function public.budget_receive_receipt(p_claim uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.expense_claims := private.finance_claim(p_claim);
begin
  if c.status <> 'pending_receipt' then
    raise exception 'The paper receipt is already recorded. Reload to see the latest status.';
  end if;
  update public.expense_claims set status = 'pending_finance', receipt_received_at = now(),
    receipt_received_by = private.user_name(auth.uid()) where id = p_claim;
end;
$$;

-- p_step: verify, reject, or undo (a wrong verification). Verifying twice is
-- refused, and could not deduct twice: totals are always added up from claims.
create or replace function public.budget_decide_claim(p_claim uuid, p_step text, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.expense_claims := private.finance_claim(p_claim);
  v_reason text := nullif(trim(p_reason), '');
begin
  if p_step in ('reject', 'undo') and v_reason is null then
    raise exception 'Give a reason.';
  end if;
  if p_step = 'verify' and c.status = 'pending_finance' then
    update public.expense_claims set status = 'verified', decided_at = now(),
      decided_by = private.user_name(auth.uid()), finance_note = null where id = p_claim;
  elsif p_step = 'reject' and c.status in ('pending_receipt', 'pending_finance') then
    update public.expense_claims set status = 'rejected', decided_at = now(),
      decided_by = private.user_name(auth.uid()), finance_note = v_reason where id = p_claim;
  elsif p_step = 'undo' and c.status = 'verified' then
    update public.expense_claims set status = 'pending_finance', decided_at = null,
      decided_by = null, finance_note = v_reason where id = p_claim;
  else
    raise exception 'This step does not fit the claim''s status. Reload to see the latest status.';
  end if;
end;
$$;

create or replace function public.budget_claim_history(p_claim uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.expense_claims where id = p_claim
    and (claimant_id = auth.uid() or private.is_finance() or private.is_admin())) then
    raise exception 'You cannot see this claim.' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('changed_at', a.changed_at, 'user_name', a.user_name,
      'action', a.action, 'old_values', a.old_values, 'new_values', a.new_values) order by a.id desc)
    from public.audit_log a where a.table_name = 'expense_claims' and a.record_id = p_claim::text), '[]');
end;
$$;

create or replace function public.budget_set_allocation(p_project uuid, p_month date, p_amount numeric) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_admin();
  insert into public.monthly_budgets (project_id, month, amount, set_by) values (p_project, p_month, p_amount, auth.uid())
  on conflict (project_id, month) do update set amount = excluded.amount, set_by = excluded.set_by;
end;
$$;

-- A year of claims added up by month, project, subcategory and status, with the
-- budgets and saved reviews. Every graph and yearly total comes from this.
create or replace function public.budget_year(p_year int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_from date := make_date(p_year, 1, 1);
  v_to date := make_date(p_year + 1, 1, 1);
begin
  perform private.require_budget_reader();
  return jsonb_build_object(
    'totals', coalesce((select jsonb_agg(to_jsonb(t)) from (
      select extract(month from c.claim_date)::int as month, c.project_id, s.category_id, c.subcategory_id, c.status,
        count(*) as count, sum(c.amount) as amount
      from public.expense_claims c join public.claim_subcategories s on s.id = c.subcategory_id
      where c.claim_date >= v_from and c.claim_date < v_to
      group by 1, 2, 3, 4, 5) t), '[]'),
    'budgets', coalesce((select jsonb_agg(jsonb_build_object('month', extract(month from b.month)::int,
      'project_id', b.project_id, 'amount', b.amount)) from public.monthly_budgets b
      where b.month >= v_from and b.month < v_to), '[]'),
    'reviews', coalesce((select jsonb_agg(to_jsonb(r) || jsonb_build_object('project', p.name,
        'current', private.month_figures(r.month, r.project_id)) order by r.month desc, p.name nulls first)
      from public.monthly_reviews r left join public.projects p on p.id = r.project_id
      where r.month >= v_from and r.month < v_to), '[]'));
end;
$$;

-- Saving again replaces the text and the figures; audit_log keeps the old ones.
create or replace function public.budget_save_review(p jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_month date := (p ->> 'month')::date;
  v_project uuid := (p ->> 'project_id')::uuid;
begin
  perform private.require_admin();
  if v_month > current_date + 1 then
    raise exception 'This month has not started yet.';
  end if;
  insert into public.monthly_reviews (month, project_id, figures, unusual, remarks, corrective_actions, reviewed_by, review_date)
  values (v_month, v_project, private.month_figures(v_month, v_project), nullif(trim(p ->> 'unusual'), ''),
    trim(p ->> 'remarks'), nullif(trim(p ->> 'corrective_actions'), ''), private.user_name(auth.uid()),
    private.check_date((p ->> 'review_date')::date))
  on conflict (month, coalesce(project_id, '00000000-0000-0000-0000-000000000000')) do update set
    figures = excluded.figures, unusual = excluded.unusual, remarks = excluded.remarks,
    corrective_actions = excluded.corrective_actions, reviewed_by = excluded.reviewed_by, review_date = excluded.review_date;
end;
$$;

revoke all on function private.require_finance(), private.require_budget_reader(), private.finance_claim(uuid),
  private.claim_view(public.expense_claims), private.month_figures(date, uuid) from public, anon, authenticated;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname like 'budget\_%'
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end;
$$;

-- 5. Receipt files -----------------------------------------------------------
-- Private, 10 MB a file. Path: <project>/<sender>/<random name>. There is no
-- update or delete rule: a receipt cannot be swapped after Finance has seen it.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('receipts', 'receipts', false, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do nothing;

drop policy if exists "upload own receipts" on storage.objects;
create policy "upload own receipts" on storage.objects for insert to authenticated
  with check (
    bucket_id = 'receipts'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and (private.can_use_project((storage.foldername(name))[1]) or (select private.is_finance()))
  );
drop policy if exists "read own receipts, finance or admin" on storage.objects;
create policy "read own receipts, finance or admin" on storage.objects for select to authenticated
  using (
    bucket_id = 'receipts'
    and ((storage.foldername(name))[2] = (select auth.uid())::text
      or (select private.is_finance()) or (select private.is_admin()))
  );

commit;
