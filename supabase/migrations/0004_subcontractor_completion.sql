-- InsideTeam: change history, safety training, passport expiry, inactive
-- companies, duplicate checks and the data for the central dashboard.
-- Run after 0003_subcontractors.sql in the Supabase SQL Editor.
-- Safe to run again: it deletes no data. If 0003 is ever run again, run this
-- again after it. The SPI formula is not changed.
begin;

-- 1. New columns -------------------------------------------------------------
-- An inactive company keeps its records and contracts but joins no new project.
alter table public.subcontractors
  add column if not exists inactive_on date,
  add column if not exists inactive_reason text;

alter table public.safety_records add column if not exists expires_on date;
alter table public.safety_records drop constraint if exists safety_records_kind_check;
alter table public.safety_records add constraint safety_records_kind_check
  check (kind in ('induction', 'training', 'campaign', 'inspection', 'hazard', 'ncr', 'red_card'));
alter table public.safety_records drop constraint if exists training_has_worker;
alter table public.safety_records add constraint training_has_worker
  check (kind <> 'training' or (worker_name is not null and worker_id is not null));

-- 2. Change history ----------------------------------------------------------
-- No foreign keys: the history outlives whatever it describes.
create table if not exists public.audit_log (
  id bigint generated always as identity primary key,
  changed_at timestamptz not null default clock_timestamp(),
  user_id uuid,
  user_name text,
  table_name text not null,
  record_id text not null,
  action text not null check (action in ('INSERT', 'UPDATE', 'DELETE')),
  subcontractor_id uuid,
  contract_id uuid,
  -- Updates hold only the fields that changed.
  old_values jsonb,
  new_values jsonb
);
create index if not exists audit_company on public.audit_log (subcontractor_id, id desc);
create index if not exists audit_contract on public.audit_log (contract_id, id desc);
alter table public.audit_log enable row level security;
revoke all on public.audit_log from anon, authenticated;

create or replace function private.write_audit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  r jsonb := coalesce(n, o);
  v_contract uuid;
  v_company uuid;
begin
  if tg_op = 'UPDATE' then
    select jsonb_object_agg(k, o -> k), jsonb_object_agg(k, n -> k) into o, n
    from jsonb_object_keys(r) k where o -> k is distinct from n -> k;
    if n is null then
      return null;
    end if;
  end if;
  v_contract := case tg_table_name
    when 'subcontractor_contracts' then (r ->> 'id')::uuid
    when 'improvement_actions' then (select contract_id from public.improvement_plans where id = (r ->> 'plan_id')::uuid)
    else (r ->> 'contract_id')::uuid end;
  v_company := case tg_table_name
    when 'subcontractors' then (r ->> 'id')::uuid
    when 'subcontractor_contracts' then (r ->> 'subcontractor_id')::uuid
    else (select subcontractor_id from public.subcontractor_contracts where id = v_contract) end;
  insert into public.audit_log (user_id, user_name, table_name, record_id, action, subcontractor_id, contract_id, old_values, new_values)
  values (auth.uid(), private.user_name(auth.uid()), tg_table_name, r ->> 'id', tg_op, v_company, v_contract, o, n);
  return null;
end;
$$;

-- spi_history is left out: it is calculated, and is itself a history.
do $$
declare t text;
begin
  foreach t in array array['subcontractors', 'subcontractor_contracts', 'safety_records', 'timeline_memos',
    'progress_updates', 'resource_logs', 'spi_settings', 'improvement_plans', 'improvement_actions']
  loop
    execute format('drop trigger if exists write_audit on public.%I', t);
    execute format('create trigger write_audit after insert or update or delete on public.%I
      for each row execute function private.write_audit()', t);
  end loop;
end;
$$;

-- 3. Duplicate and inactive checks -------------------------------------------
-- A trigger rather than a unique index, so existing duplicates do not stop
-- this script. They are only refused when added or changed.
create or replace function private.check_company() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_other text;
begin
  new.registration_no := nullif(trim(new.registration_no), '');
  if new.registration_no is null
    or (tg_op = 'UPDATE' and lower(new.registration_no) is not distinct from lower(trim(old.registration_no))) then
    return new;
  end if;
  perform pg_advisory_xact_lock(hashtext('subcontractor_registration'));
  select company_name into v_other from public.subcontractors
  where lower(trim(registration_no)) = lower(new.registration_no) and id <> new.id limit 1;
  if v_other is not null then
    raise exception 'This registration number already belongs to %.', v_other;
  end if;
  return new;
end;
$$;
drop trigger if exists check_company on public.subcontractors;
create trigger check_company before insert or update of registration_no on public.subcontractors
  for each row execute function private.check_company();

create or replace function private.check_contract() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.subcontractors where id = new.subcontractor_id and inactive_on is not null) then
    raise exception 'This company is inactive. Reactivate it before adding it to a project.';
  end if;
  return new;
end;
$$;
drop trigger if exists check_contract on public.subcontractor_contracts;
create trigger check_contract before insert on public.subcontractor_contracts
  for each row execute function private.check_contract();

create or replace function private.check_safety() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.safety_records
    where contract_id = new.contract_id and kind = new.kind and record_date = new.record_date and voided_at is null
      and lower(details) = lower(new.details) and passed is not distinct from new.passed
      and lower(worker_id) is not distinct from lower(new.worker_id)) then
    raise exception 'The same record already exists for this date. If it happened again, say so in the details.';
  end if;
  return new;
end;
$$;
drop trigger if exists check_safety on public.safety_records;
create trigger check_safety before insert on public.safety_records
  for each row execute function private.check_safety();

-- 4. Functions the app calls -------------------------------------------------
-- As in 0003, plus expires_on for inductions (the safety passport) and training.
create or replace function public.sub_add_safety(p_contract uuid, p jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_kind text := p ->> 'kind';
  v_worker text := nullif(trim(p ->> 'worker_id'), '');
  v_date date := private.check_date((p ->> 'record_date')::date);
  v_expires date := case when v_kind in ('induction', 'training') then (p ->> 'expires_on')::date end;
begin
  if v_kind = 'red_card' then
    perform private.require_admin();
  end if;
  perform private.open_contract(p_contract, true);
  if v_worker is not null and exists (
    select 1 from public.safety_records where contract_id = p_contract and voided_at is null
      and kind = 'red_card' and lower(worker_id) = lower(v_worker)) then
    raise exception 'This worker already has a Red Card and has been removed from the site.';
  end if;
  if v_expires < v_date then
    raise exception 'The expiry date is before the record date.';
  end if;
  insert into public.safety_records (contract_id, kind, record_date, details, worker_name, worker_id, attendees,
    passed, status, due_date, expires_on, created_by)
  values (p_contract, v_kind, v_date, trim(p ->> 'details'), nullif(trim(p ->> 'worker_name'), ''), v_worker,
    (p ->> 'attendees')::int, (p ->> 'passed')::boolean,
    case when v_kind in ('hazard', 'ncr') then 'open' end,
    case when v_kind in ('hazard', 'ncr') then coalesce((p ->> 'due_date')::date, v_date + 7) end, v_expires, auth.uid());
  perform private.refresh_spi(p_contract);
end;
$$;

-- One contract with everything the dashboard and company profile show.
create or replace function private.contract_view(p_contract uuid) returns jsonb
language sql stable set search_path = '' as $$
  select to_jsonb(c) || jsonb_build_object(
    'project', p.name,
    'company', to_jsonb(s),
    'performance', private.current_spi(c.id),
    'open_ncrs', (select count(*) from public.safety_records r
      where r.contract_id = c.id and r.voided_at is null and r.kind = 'ncr' and r.status <> 'closed'),
    'inspections_passed', (select count(*) from public.safety_records r
      where r.contract_id = c.id and r.voided_at is null and r.kind = 'inspection' and r.passed),
    'inspections_failed', (select count(*) from public.safety_records r
      where r.contract_id = c.id and r.voided_at is null and r.kind = 'inspection' and not r.passed),
    'memos_issued', coalesce((select jsonb_agg(m.stage) from public.timeline_memos m where m.contract_id = c.id), '[]'),
    'red_cards', coalesce((select jsonb_agg(jsonb_build_object('record_date', r.record_date, 'details', r.details,
        'worker_name', r.worker_name, 'worker_id', r.worker_id) order by r.record_date desc, r.created_at desc)
      from public.safety_records r where r.contract_id = c.id and r.voided_at is null and r.kind = 'red_card'), '[]'),
    'open_items', coalesce((select jsonb_agg(jsonb_build_object('kind', r.kind, 'details', r.details,
        'due_date', r.due_date, 'status', r.status) order by r.due_date, r.created_at)
      from public.safety_records r where r.contract_id = c.id and r.voided_at is null and r.status <> 'closed'), '[]'),
    'plan_actions', coalesce((select jsonb_agg(a.action order by a.created_at)
      from public.improvement_actions a join public.improvement_plans i on i.id = a.plan_id
      where i.contract_id = c.id and i.closed_on is null and a.done_on is null), '[]'),
    'trend', coalesce((select jsonb_agg(jsonb_build_object('date', h.score_date, 'spi', h.performance -> 'spi') order by h.score_date)
      from public.spi_history h where h.contract_id = c.id
        and h.score_date > coalesce(c.completed_on, current_date) - 180), '[]'))
  from public.subcontractor_contracts c
  join public.subcontractors s on s.id = c.subcontractor_id
  join public.projects p on p.id = c.project_id
  where c.id = p_contract;
$$;

create or replace function public.sub_dashboard(p_project uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  -- Checks access and saves today's scores.
  v jsonb := public.sub_overview(p_project);
begin
  return jsonb_build_object('settings', v -> 'settings', 'contracts', coalesce((
    select jsonb_agg(private.contract_view(c.id) order by lower(s.company_name))
    from public.subcontractor_contracts c join public.subcontractors s on s.id = c.subcontractor_id
    where c.project_id = p_project), '[]'));
end;
$$;

-- The central company profile. Staff see only the projects they are assigned to.
create or replace function public.sub_company(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_contracts jsonb;
begin
  select jsonb_agg(private.contract_view(c.id) order by c.completed_on nulls first, p.name) into v_contracts
  from public.subcontractor_contracts c join public.projects p on p.id = c.project_id
  where c.subcontractor_id = p_company and private.can_use_project(c.project_id::text);
  if v_contracts is null and not private.is_admin() then
    raise exception 'You are not assigned to this project.' using errcode = '42501';
  end if;
  return (select to_jsonb(s) from public.subcontractors s where s.id = p_company)
    || jsonb_build_object('contracts', coalesce(v_contracts, '[]'));
end;
$$;

create or replace function public.sub_set_active(p_company uuid, p_active boolean, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_admin();
  if not p_active and nullif(trim(p_reason), '') is null then
    raise exception 'Give a reason.';
  end if;
  update public.subcontractors set
    inactive_on = case when not p_active then coalesce(inactive_on, current_date) end,
    inactive_reason = case when not p_active then trim(p_reason) end
  where id = p_company;
end;
$$;

-- Newest first. By company, or by project (which adds scoring changes).
create or replace function public.sub_audit(p_project uuid, p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_admin();
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.id desc) from (
    select a.id, a.changed_at, a.user_name, a.table_name, a.action, a.old_values, a.new_values,
      s.company_name, p.name as project
    from public.audit_log a
    left join public.subcontractors s on s.id = a.subcontractor_id
    left join public.subcontractor_contracts c on c.id = a.contract_id
    left join public.projects p on p.id = c.project_id
    where a.subcontractor_id = p_company
      or c.project_id = p_project
      or (p_project is not null and a.table_name = 'spi_settings')
      or (a.table_name = 'subcontractors' and a.subcontractor_id in (
        select subcontractor_id from public.subcontractor_contracts where project_id = p_project))
    order by a.id desc limit 300) x), '[]');
end;
$$;

revoke all on all functions in schema private from public, anon;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname like 'sub\_%'
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end;
$$;

commit;
