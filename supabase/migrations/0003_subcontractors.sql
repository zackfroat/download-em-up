-- InsideTeam: integrated subcontractor management. One company profile, one
-- contract per project, three tracks (safety, timeline, resources) and the
-- Subcontractor Performance Index (SPI) calculated from them.
-- Run after 0002_job_drawings.sql in the Supabase SQL Editor.
-- Safe to run again: it deletes no data.
begin;

-- 1. Tables ------------------------------------------------------------------
-- The app never touches these directly. Every read and write goes through the
-- functions in section 4, which check access and recalculate the SPI.
create table if not exists public.subcontractors (
  id uuid primary key default gen_random_uuid(),
  company_name text not null check (char_length(company_name) between 1 and 150),
  registration_no text,
  trade text not null check (char_length(trade) between 1 and 100),
  contact_person text,
  phone text,
  email text,
  created_by uuid references public.user_profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index if not exists subcontractors_name_unique on public.subcontractors (lower(company_name));

-- Adding a company to a project activates its tracking there.
create table if not exists public.subcontractor_contracts (
  id uuid primary key default gen_random_uuid(),
  subcontractor_id uuid not null references public.subcontractors(id) on delete restrict,
  project_id uuid not null references public.projects(id) on delete restrict,
  contract_number text not null check (char_length(contract_number) between 1 and 60),
  start_date date not null,
  completion_date date not null,
  required_manpower int not null check (required_manpower >= 0),
  required_machinery int not null check (required_machinery >= 0),
  completed_on date,
  created_by uuid references public.user_profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (subcontractor_id, project_id),
  constraint contract_dates_in_order check (completion_date > start_date)
);
create index if not exists contracts_project on public.subcontractor_contracts (project_id);

create table if not exists public.safety_records (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.subcontractor_contracts(id) on delete restrict,
  kind text not null check (kind in ('induction', 'campaign', 'inspection', 'hazard', 'ncr', 'red_card')),
  record_date date not null,
  details text not null check (char_length(details) between 1 and 1000),
  worker_name text,
  worker_id text,
  attendees int check (attendees >= 0),
  passed boolean,
  -- Hazards and NCRs: open -> action_submitted -> closed, or back to open.
  status text check (status in ('open', 'action_submitted', 'closed')),
  due_date date,
  corrective_action text,
  follow_up_count int not null default 0,
  closed_by uuid references public.user_profiles(id) on delete set null,
  closed_at timestamptz,
  voided_by uuid references public.user_profiles(id) on delete set null,
  voided_at timestamptz,
  void_reason text,
  created_by uuid references public.user_profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint inspection_has_result check (kind <> 'inspection' or passed is not null),
  constraint red_card_has_worker check (kind <> 'red_card' or (worker_name is not null and worker_id is not null)),
  constraint induction_has_worker check (kind <> 'induction' or (worker_name is not null and worker_id is not null))
);
create index if not exists safety_contract on public.safety_records (contract_id, record_date);

create table if not exists public.timeline_memos (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.subcontractor_contracts(id) on delete restrict,
  stage text not null check (stage in ('4M', '2M', '1M')),
  issued_on date not null default current_date,
  issued_by uuid references public.user_profiles(id) on delete set null,
  response text,
  eot_days int check (eot_days >= 0),
  responded_on date,
  unique (contract_id, stage)
);

create table if not exists public.progress_updates (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.subcontractor_contracts(id) on delete restrict,
  progress_date date not null,
  percent numeric(5,2) not null check (percent between 0 and 100),
  note text,
  created_by uuid references public.user_profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists progress_contract on public.progress_updates (contract_id, progress_date);

-- A second entry for the same day corrects the first; both are kept.
create table if not exists public.resource_logs (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.subcontractor_contracts(id) on delete restrict,
  log_date date not null,
  manpower int not null check (manpower >= 0),
  machinery int not null check (machinery >= 0),
  details text,
  created_by uuid references public.user_profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists resources_contract on public.resource_logs (contract_id, log_date);

create table if not exists public.spi_settings (
  id boolean primary key default true check (id),
  weight_safety int not null default 40 check (weight_safety >= 0),
  weight_timeline int not null default 30 check (weight_timeline >= 0),
  weight_resources int not null default 30 check (weight_resources >= 0),
  grade_a int not null default 85 check (grade_a <= 100),
  grade_b int not null default 70 check (grade_b > 0),
  window_days int not null default 90 check (window_days between 7 and 730),
  points_ncr int not null default 5 check (points_ncr >= 0),
  points_overdue int not null default 5 check (points_overdue >= 0),
  points_red_card int not null default 15 check (points_red_card >= 0),
  points_failed_inspection int not null default 3 check (points_failed_inspection >= 0),
  points_missed_campaign int not null default 5 check (points_missed_campaign >= 0),
  points_per_percent_behind int not null default 2 check (points_per_percent_behind >= 0),
  points_memo_4m int not null default 5 check (points_memo_4m >= 0),
  points_memo_2m int not null default 10 check (points_memo_2m >= 0),
  points_memo_1m int not null default 20 check (points_memo_1m >= 0),
  points_memo_no_reply int not null default 10 check (points_memo_no_reply >= 0),
  constraint weights_total_100 check (weight_safety + weight_timeline + weight_resources = 100),
  constraint grades_in_order check (grade_a > grade_b)
);
insert into public.spi_settings (id) values (true) on conflict do nothing;

-- One row per contract per day: the history used for comparison.
create table if not exists public.spi_history (
  contract_id uuid not null references public.subcontractor_contracts(id) on delete restrict,
  score_date date not null default current_date,
  performance jsonb not null,
  primary key (contract_id, score_date)
);

create table if not exists public.improvement_plans (
  id uuid primary key default gen_random_uuid(),
  contract_id uuid not null references public.subcontractor_contracts(id) on delete restrict,
  start_spi numeric(5,1) not null,
  target_spi int not null,
  opened_on date not null default current_date,
  closed_on date
);
create unique index if not exists one_open_plan on public.improvement_plans (contract_id) where closed_on is null;

create table if not exists public.improvement_actions (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.improvement_plans(id) on delete restrict,
  action text not null check (char_length(action) between 1 and 500),
  done_on date,
  done_by uuid references public.user_profiles(id) on delete set null,
  created_at timestamptz not null default clock_timestamp()
);

do $$
declare t text;
begin
  foreach t in array array['subcontractors', 'subcontractor_contracts', 'safety_records', 'timeline_memos',
    'progress_updates', 'resource_logs', 'spi_settings', 'spi_history', 'improvement_plans', 'improvement_actions']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end;
$$;

-- 2. SPI ---------------------------------------------------------------------
-- A track has no score until it has a record. Grade A or B needs all three, so
-- a company nobody has checked is "unrated", never "Grade A". Penalties leave
-- the score after window_days, which is how a company recovers; Red Card
-- strikes never expire.
create or replace function private.spi(p_contract uuid) returns jsonb
language plpgsql stable set search_path = '' as $$
declare
  c public.subcontractor_contracts;
  s public.spi_settings;
  v_day date;
  v_from date;
  v_strikes int;
  v_ncrs int;
  v_open int;
  v_overdue int;
  v_failed int;
  v_campaign_missed boolean;
  v_safety numeric;
  v_planned numeric;
  v_actual numeric;
  v_behind numeric := 0;
  v_memos int;
  v_timeline numeric;
  v_resources numeric;
  v_manpower int;
  v_machinery int;
  v_weight int;
  v_spi numeric;
  v_grade text;
begin
  select * into c from public.subcontractor_contracts where id = p_contract;
  select * into s from public.spi_settings;
  v_day := coalesce(c.completed_on, current_date);
  v_from := v_day - s.window_days;

  -- Safety
  select count(*) filter (where kind = 'red_card'),
         count(*) filter (where kind = 'ncr'),
         count(*) filter (where status <> 'closed'),
         count(*) filter (where status <> 'closed' and due_date < v_day),
         count(*) filter (where kind = 'inspection' and not passed and record_date > v_from)
    into v_strikes, v_ncrs, v_open, v_overdue, v_failed
  from public.safety_records where contract_id = p_contract and voided_at is null;

  v_campaign_missed := v_day - c.start_date > 31 and not exists (
    select 1 from public.safety_records
    where contract_id = p_contract and voided_at is null and kind = 'campaign'
      and record_date > v_day - 31
  );
  if exists (select 1 from public.safety_records where contract_id = p_contract and voided_at is null) then
    select greatest(0, 100
      - s.points_ncr * count(*) filter (where kind = 'ncr')
      - s.points_red_card * count(*) filter (where kind = 'red_card')
      - s.points_failed_inspection * v_failed
      - s.points_overdue * v_overdue
      - case when v_campaign_missed then s.points_missed_campaign else 0 end)
      into v_safety
    from public.safety_records
    where contract_id = p_contract and voided_at is null and record_date > v_from;
  end if;

  -- Timeline: planned progress is a straight line from start to completion.
  v_planned := round(100.0 * least(1, greatest(0,
    (v_day - c.start_date)::numeric / (c.completion_date - c.start_date))), 1);
  select percent into v_actual from public.progress_updates
  where contract_id = p_contract order by progress_date desc, created_at desc limit 1;
  v_behind := greatest(0, v_planned - coalesce(v_actual, v_planned));
  select count(*) into v_memos from public.timeline_memos where contract_id = p_contract;
  if v_actual is not null or v_memos > 0 then
    -- Memos stop costing points once the work has caught up.
    select greatest(0, 100 - s.points_per_percent_behind * v_behind - coalesce(sum(
      case when v_actual is not null and v_behind = 0 then 0
        else case stage when '4M' then s.points_memo_4m when '2M' then s.points_memo_2m else s.points_memo_1m end
      end
      + case when responded_on is null and v_day - issued_on > 7 then s.points_memo_no_reply else 0 end), 0))
      into v_timeline
    from public.timeline_memos where contract_id = p_contract;
  end if;

  -- Resources: average share of the quota met, half manpower, half machinery.
  with days as (
    select distinct on (log_date) log_date, manpower, machinery
    from public.resource_logs where contract_id = p_contract
    order by log_date desc, created_at desc
  )
  select avg(50 * case when c.required_manpower = 0 then 1 else least(1, manpower::numeric / c.required_manpower) end
           + 50 * case when c.required_machinery = 0 then 1 else least(1, machinery::numeric / c.required_machinery) end)
           filter (where log_date > v_from),
         (array_agg(manpower order by log_date desc))[1],
         (array_agg(machinery order by log_date desc))[1]
    into v_resources, v_manpower, v_machinery
  from days;

  -- Together
  v_weight := case when v_safety is null then 0 else s.weight_safety end
    + case when v_timeline is null then 0 else s.weight_timeline end
    + case when v_resources is null then 0 else s.weight_resources end;
  if v_weight > 0 then
    v_spi := round((coalesce(v_safety, 0) * s.weight_safety + coalesce(v_timeline, 0) * s.weight_timeline
      + coalesce(v_resources, 0) * s.weight_resources) / v_weight, 1);
  end if;
  v_grade := case
    when v_strikes >= 3 or v_spi < s.grade_b then 'red'
    when v_safety is null or v_timeline is null or v_resources is null or v_spi is null then 'unrated'
    when v_spi >= s.grade_a then 'A'
    else 'B' end;

  return jsonb_build_object(
    'spi', v_spi, 'grade', v_grade, 'excluded', v_strikes >= 3, 'strikes', v_strikes,
    'safety', round(v_safety, 1), 'timeline', round(v_timeline, 1), 'resources', round(v_resources, 1),
    'ncrs', v_ncrs, 'open_actions', v_open, 'overdue_actions', v_overdue, 'campaign_missed', v_campaign_missed,
    'planned', v_planned, 'actual', v_actual, 'behind', v_behind,
    'manpower', v_manpower, 'machinery', v_machinery);
end;
$$;

-- A completed contract keeps its final score, even if the settings change later.
create or replace function private.current_spi(p_contract uuid) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce((
    select h.performance from public.spi_history h
    join public.subcontractor_contracts c on c.id = h.contract_id
    where h.contract_id = p_contract and c.completed_on is not null
    order by h.score_date desc limit 1), private.spi(p_contract));
$$;

-- Saves today's score and opens or closes the improvement plan.
create or replace function private.refresh_spi(p_contract uuid) returns void
language plpgsql set search_path = '' as $$
declare
  p jsonb := private.spi(p_contract);
  s public.spi_settings;
  v_plan uuid;
begin
  select * into s from public.spi_settings;
  insert into public.spi_history (contract_id, performance) values (p_contract, p)
  on conflict (contract_id, score_date) do update set performance = excluded.performance;

  if exists (select 1 from public.subcontractor_contracts where id = p_contract and completed_on is not null) then
    update public.improvement_plans set closed_on = current_date where contract_id = p_contract and closed_on is null;
  elsif p ->> 'grade' = 'red' and not (p ->> 'excluded')::boolean then
    insert into public.improvement_plans (contract_id, start_spi, target_spi)
    values (p_contract, (p ->> 'spi')::numeric, s.grade_b)
    on conflict do nothing;
    select id into v_plan from public.improvement_plans where contract_id = p_contract and closed_on is null;
    -- One action per weak track, added when that track becomes weak.
    insert into public.improvement_actions (plan_id, action)
    select v_plan, a.action from (values
        (1, (p ->> 'safety')::numeric, 'Close every open NCR and hazard, retrain the workers involved, and pass a follow-up safety inspection.'),
        (2, (p ->> 'timeline')::numeric, 'Submit a recovery programme with the reasons for delay, and update progress weekly until back on schedule.'),
        (3, (p ->> 'resources')::numeric, 'Bring manpower and machinery up to the contract quota, and record them every working day.')
    ) a(n, score, action)
    where a.score < s.grade_b
      and not exists (select 1 from public.improvement_actions x where x.plan_id = v_plan and x.action = a.action)
    order by a.n;
  elsif p ->> 'grade' in ('A', 'B') then
    update public.improvement_plans set closed_on = current_date where contract_id = p_contract and closed_on is null;
  end if;
end;
$$;

-- 3. Checks shared by the functions below ------------------------------------
create or replace function private.require_admin() returns void
language plpgsql stable set search_path = '' as $$
begin
  if not private.is_admin() then
    raise exception 'Only an admin can do this.' using errcode = '42501';
  end if;
end;
$$;

-- Locks the contract, so two people cannot race past a rule.
create or replace function private.open_contract(p_contract uuid, p_on_site boolean default false)
returns public.subcontractor_contracts
language plpgsql set search_path = '' as $$
declare
  c public.subcontractor_contracts;
begin
  select * into c from public.subcontractor_contracts where id = p_contract for update;
  if c.id is null or not private.can_use_project(c.project_id::text) then
    raise exception 'You are not assigned to this project.' using errcode = '42501';
  end if;
  if c.completed_on is not null then
    raise exception 'This contract is completed, so its records are closed.';
  end if;
  if p_on_site and (private.spi(p_contract) ->> 'excluded')::boolean then
    raise exception 'This subcontractor is excluded from the site after 3 Red Cards.';
  end if;
  return c;
end;
$$;

create or replace function private.check_date(p_date date) returns date
language plpgsql stable set search_path = '' as $$
begin
  -- One day of slack: the site can be ahead of the server's UTC date.
  if p_date is null or p_date > current_date + 1 then
    raise exception 'Enter a date that is not in the future.';
  end if;
  return p_date;
end;
$$;

create or replace function private.user_name(p_user uuid) returns text
language sql stable set search_path = '' as $$
  select full_name from public.user_profiles where id = p_user;
$$;

-- 4. Functions the app calls -------------------------------------------------
create or replace function public.sub_overview(p_project uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not private.can_use_project(p_project::text) then
    raise exception 'You are not assigned to this project.' using errcode = '42501';
  end if;
  -- Scores also change as days pass, so the first look each day saves one.
  perform private.refresh_spi(c.id) from public.subcontractor_contracts c
  where c.project_id = p_project and c.completed_on is null and not exists (
    select 1 from public.spi_history h where h.contract_id = c.id and h.score_date = current_date);
  return jsonb_build_object(
    'settings', (select to_jsonb(s) - 'id' from public.spi_settings s),
    'contracts', coalesce((
      select jsonb_agg(to_jsonb(c) || jsonb_build_object('company', to_jsonb(sc), 'performance', private.current_spi(c.id))
        order by lower(sc.company_name))
      from public.subcontractor_contracts c join public.subcontractors sc on sc.id = c.subcontractor_id
      where c.project_id = p_project), '[]'));
end;
$$;

create or replace function public.sub_detail(p_contract uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  c public.subcontractor_contracts;
begin
  select * into c from public.subcontractor_contracts where id = p_contract;
  if c.id is null or not private.can_use_project(c.project_id::text) then
    raise exception 'You are not assigned to this project.' using errcode = '42501';
  end if;
  return to_jsonb(c) || jsonb_build_object(
    'company', (select to_jsonb(s) from public.subcontractors s where s.id = c.subcontractor_id),
    'performance', private.current_spi(c.id),
    'safety_records', coalesce((select jsonb_agg(to_jsonb(r) || jsonb_build_object(
        'recorded_by', private.user_name(r.created_by), 'closed_by_name', private.user_name(r.closed_by),
        'voided_by_name', private.user_name(r.voided_by)) order by r.record_date desc, r.created_at desc)
      from public.safety_records r where r.contract_id = c.id), '[]'),
    -- Workers with 3 NCRs who have not been given a Red Card yet.
    'red_cards_due', coalesce((select jsonb_agg(w) from (
        select max(r.worker_name) as worker_name, max(r.worker_id) as worker_id, count(*) as violations
        from public.safety_records r
        where r.contract_id = c.id and r.voided_at is null and r.kind = 'ncr' and r.worker_id is not null
          and not exists (select 1 from public.safety_records x where x.contract_id = c.id and x.voided_at is null
            and x.kind = 'red_card' and lower(x.worker_id) = lower(r.worker_id))
        group by lower(r.worker_id) having count(*) >= 3) w), '[]'),
    'memos', coalesce((select jsonb_agg(to_jsonb(m) || jsonb_build_object('issued_by_name', private.user_name(m.issued_by))
        order by m.stage desc) from public.timeline_memos m where m.contract_id = c.id), '[]'),
    'progress_updates', coalesce((select jsonb_agg(to_jsonb(p) || jsonb_build_object('recorded_by', private.user_name(p.created_by))
        order by p.progress_date desc, p.created_at desc) from public.progress_updates p where p.contract_id = c.id), '[]'),
    'resource_logs', coalesce((select jsonb_agg(to_jsonb(l) || jsonb_build_object('recorded_by', private.user_name(l.created_by))
        order by l.log_date desc, l.created_at desc) from public.resource_logs l where l.contract_id = c.id), '[]'),
    'history', coalesce((select jsonb_agg(h.performance || jsonb_build_object('date', h.score_date)
        order by h.score_date desc) from public.spi_history h where h.contract_id = c.id), '[]'),
    'plans', coalesce((select jsonb_agg(to_jsonb(p) || jsonb_build_object('actions', coalesce((
          select jsonb_agg(to_jsonb(a) || jsonb_build_object('done_by_name', private.user_name(a.done_by)) order by a.created_at)
          from public.improvement_actions a where a.plan_id = p.id), '[]')) order by p.opened_on desc, p.closed_on desc nulls first)
      from public.improvement_plans p where p.contract_id = c.id), '[]'));
end;
$$;

-- Every company with its result on each project. Admin only.
create or replace function public.sub_companies() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_admin();
  return coalesce((select jsonb_agg(to_jsonb(s) || jsonb_build_object('contracts', coalesce((
      select jsonb_agg(jsonb_build_object('project_id', c.project_id, 'project', p.name, 'performance', private.current_spi(c.id)) order by p.name)
      from public.subcontractor_contracts c join public.projects p on p.id = c.project_id
      where c.subcontractor_id = s.id), '[]')) order by lower(s.company_name))
    from public.subcontractors s), '[]');
end;
$$;

-- Registers a company on a project, adds an existing company to a project, or
-- edits both when contract_id is given. Returns the contract id.
create or replace function public.sub_save(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_contract uuid := (p ->> 'contract_id')::uuid;
  v_company uuid := (p ->> 'subcontractor_id')::uuid;
begin
  perform private.require_admin();
  if v_contract is not null then
    v_company := (private.open_contract(v_contract)).subcontractor_id;
  end if;
  if v_contract is null and v_company is null then
    if exists (select 1 from public.subcontractors where lower(company_name) = lower(trim(p ->> 'company_name'))) then
      raise exception 'This company is already registered. Choose it from the list instead.';
    end if;
    insert into public.subcontractors (company_name, registration_no, trade, contact_person, phone, email, created_by)
    values (trim(p ->> 'company_name'), p ->> 'registration_no', p ->> 'trade', p ->> 'contact_person',
      p ->> 'phone', p ->> 'email', auth.uid()) returning id into v_company;
  elsif v_contract is not null then
    if exists (select 1 from public.subcontractors where lower(company_name) = lower(trim(p ->> 'company_name')) and id <> v_company) then
      raise exception 'Another company already has this name.';
    end if;
    update public.subcontractors set company_name = trim(p ->> 'company_name'), registration_no = p ->> 'registration_no',
      trade = p ->> 'trade', contact_person = p ->> 'contact_person', phone = p ->> 'phone', email = p ->> 'email'
    where id = v_company;
    update public.subcontractor_contracts set contract_number = p ->> 'contract_number',
      start_date = (p ->> 'start_date')::date, completion_date = (p ->> 'completion_date')::date,
      required_manpower = (p ->> 'required_manpower')::int, required_machinery = (p ->> 'required_machinery')::int
    where id = v_contract;
  end if;
  if v_contract is null then
    if exists (select 1 from public.subcontractor_contracts
      where subcontractor_id = v_company and project_id = (p ->> 'project_id')::uuid) then
      raise exception 'This company is already on this project.';
    end if;
    insert into public.subcontractor_contracts (subcontractor_id, project_id, contract_number, start_date,
      completion_date, required_manpower, required_machinery, created_by)
    values (v_company, (p ->> 'project_id')::uuid, p ->> 'contract_number', (p ->> 'start_date')::date,
      (p ->> 'completion_date')::date, (p ->> 'required_manpower')::int, (p ->> 'required_machinery')::int, auth.uid())
    returning id into v_contract;
  end if;
  perform private.refresh_spi(v_contract);
  return v_contract;
end;
$$;

create or replace function public.sub_add_safety(p_contract uuid, p jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_kind text := p ->> 'kind';
  v_worker text := nullif(trim(p ->> 'worker_id'), '');
  v_date date := private.check_date((p ->> 'record_date')::date);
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
  insert into public.safety_records (contract_id, kind, record_date, details, worker_name, worker_id, attendees,
    passed, status, due_date, created_by)
  values (p_contract, v_kind, v_date, trim(p ->> 'details'), nullif(trim(p ->> 'worker_name'), ''), v_worker,
    (p ->> 'attendees')::int, (p ->> 'passed')::boolean,
    case when v_kind in ('hazard', 'ncr') then 'open' end,
    case when v_kind in ('hazard', 'ncr') then coalesce((p ->> 'due_date')::date, v_date + 7) end, auth.uid());
  perform private.refresh_spi(p_contract);
end;
$$;

-- p_step: submit (corrective action done), close or reopen (follow-up, admin).
create or replace function public.sub_follow_up(p_record uuid, p_step text, p_action text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.safety_records;
begin
  select * into r from public.safety_records where id = p_record;
  perform private.open_contract(r.contract_id);
  select * into r from public.safety_records where id = p_record;
  if r.voided_at is not null or r.status is null then
    raise exception 'This record has no corrective action to follow up.';
  end if;
  if p_step = 'submit' and r.status = 'open' then
    if nullif(trim(p_action), '') is null then
      raise exception 'Describe the corrective action.';
    end if;
    update public.safety_records set status = 'action_submitted', corrective_action = trim(p_action) where id = p_record;
  elsif p_step in ('close', 'reopen') and r.status = 'action_submitted' then
    perform private.require_admin();
    update public.safety_records set follow_up_count = follow_up_count + 1,
      status = case p_step when 'close' then 'closed' else 'open' end,
      closed_by = case p_step when 'close' then auth.uid() end,
      closed_at = case p_step when 'close' then now() end
    where id = p_record;
  else
    raise exception 'This step does not fit the record. Reload and try again.';
  end if;
  perform private.refresh_spi(r.contract_id);
end;
$$;

-- Cancels a mistaken record. It stays visible, with who and why.
create or replace function public.sub_void_safety(p_record uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_contract uuid;
begin
  perform private.require_admin();
  select contract_id into v_contract from public.safety_records where id = p_record;
  perform private.open_contract(v_contract);
  if nullif(trim(p_reason), '') is null then
    raise exception 'Give a reason.';
  end if;
  update public.safety_records set voided_at = now(), voided_by = auth.uid(), void_reason = trim(p_reason)
  where id = p_record and voided_at is null;
  perform private.refresh_spi(v_contract);
end;
$$;

create or replace function public.sub_issue_memo(p_contract uuid, p_stage text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.subcontractor_contracts;
begin
  perform private.require_admin();
  c := private.open_contract(p_contract);
  if current_date + 1 < (c.completion_date - (case p_stage when '4M' then 4 when '2M' then 2 else 1 end) * interval '1 month')::date then
    raise exception 'It is too early for the % memo.', p_stage;
  end if;
  insert into public.timeline_memos (contract_id, stage, issued_by) values (p_contract, p_stage, auth.uid());
  perform private.refresh_spi(p_contract);
end;
$$;

create or replace function public.sub_answer_memo(p_memo uuid, p_response text, p_eot_days int) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_contract uuid;
begin
  select contract_id into v_contract from public.timeline_memos where id = p_memo;
  perform private.open_contract(v_contract);
  if nullif(trim(p_response), '') is null then
    raise exception 'Enter the response.';
  end if;
  update public.timeline_memos set response = trim(p_response), eot_days = p_eot_days, responded_on = current_date
  where id = p_memo and responded_on is null;
  if not found then
    raise exception 'This memo has already been answered.';
  end if;
  perform private.refresh_spi(v_contract);
end;
$$;

create or replace function public.sub_add_progress(p_contract uuid, p_date date, p_percent numeric, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.open_contract(p_contract);
  insert into public.progress_updates (contract_id, progress_date, percent, note, created_by)
  values (p_contract, private.check_date(p_date), p_percent, p_note, auth.uid());
  perform private.refresh_spi(p_contract);
end;
$$;

create or replace function public.sub_add_resources(p_contract uuid, p_date date, p_manpower int, p_machinery int, p_details text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.open_contract(p_contract, true);
  insert into public.resource_logs (contract_id, log_date, manpower, machinery, details, created_by)
  values (p_contract, private.check_date(p_date), p_manpower, p_machinery, p_details, auth.uid());
  perform private.refresh_spi(p_contract);
end;
$$;

create or replace function public.sub_add_action(p_plan uuid, p_action text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  p public.improvement_plans;
begin
  perform private.require_admin();
  select * into p from public.improvement_plans where id = p_plan;
  perform private.open_contract(p.contract_id);
  if p.closed_on is not null then
    raise exception 'This plan is closed.';
  end if;
  insert into public.improvement_actions (plan_id, action) values (p_plan, trim(p_action));
end;
$$;

create or replace function public.sub_set_action(p_action uuid, p_done boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
  p public.improvement_plans;
begin
  perform private.require_admin();
  select pl.* into p from public.improvement_plans pl
  join public.improvement_actions a on a.plan_id = pl.id where a.id = p_action;
  perform private.open_contract(p.contract_id);
  if p.closed_on is not null then
    raise exception 'This plan is closed.';
  end if;
  update public.improvement_actions set done_on = case when p_done then current_date end,
    done_by = case when p_done then auth.uid() end where id = p_action;
end;
$$;

-- Fixes the final score and closes the contract's records.
create or replace function public.sub_complete(p_contract uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_admin();
  perform private.open_contract(p_contract);
  update public.subcontractor_contracts set completed_on = current_date where id = p_contract;
  perform private.refresh_spi(p_contract);
end;
$$;

create or replace function public.sub_save_settings(p jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_admin();
  update public.spi_settings s set (weight_safety, weight_timeline, weight_resources, grade_a, grade_b, window_days,
    points_ncr, points_overdue, points_red_card, points_failed_inspection, points_missed_campaign,
    points_per_percent_behind, points_memo_4m, points_memo_2m, points_memo_1m, points_memo_no_reply) = (
    select n.weight_safety, n.weight_timeline, n.weight_resources, n.grade_a, n.grade_b, n.window_days,
      n.points_ncr, n.points_overdue, n.points_red_card, n.points_failed_inspection, n.points_missed_campaign,
      n.points_per_percent_behind, n.points_memo_4m, n.points_memo_2m, n.points_memo_1m, n.points_memo_no_reply
    from jsonb_populate_record(s, p) n)
  where s.id;
  perform private.refresh_spi(id) from public.subcontractor_contracts where completed_on is null;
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
