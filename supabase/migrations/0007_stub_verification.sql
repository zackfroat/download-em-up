-- InsideTeam: MOD-02 stub setting verification. The drawing's A1, A2 and B1
-- table, the Supervisor's check before concreting, the final inspection, its
-- records and the admin's final approval.
-- Run after 0006_meetings.sql in the Supabase SQL Editor.
-- Safe to run again: it deletes no data.
begin;

-- 1. Supervisor role ---------------------------------------------------------
-- Works like staff on assigned projects, and can verify stub settings there.
alter table public.user_profiles drop constraint if exists user_profiles_role_check;
alter table public.user_profiles add constraint user_profiles_role_check
  check (role in ('staff', 'admin', 'finance', 'supervisor'));

create or replace function private.is_supervisor() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_profiles where id = auth.uid() and role = 'supervisor'
  );
$$;
revoke all on function private.is_supervisor() from public, anon, authenticated;

-- 2. Tables ------------------------------------------------------------------
-- Every read and write goes through the functions in section 4. Names are kept
-- as text next to the ids, so the record survives the account.
create table if not exists public.stub_limits (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null unique references public.projects(id) on delete cascade,
  plumbness_mm numeric(5, 1) not null check (plumbness_mm > 0),
  set_by_name text not null,
  set_at timestamptz not null default now()
);

-- One row per tower height in the drawing's table. All dimensions are in mm.
create table if not exists public.stub_dimensions (
  id uuid primary key default gen_random_uuid(),
  drawing_id uuid not null references public.project_drawings(id) on delete cascade,
  tower_height text not null check (char_length(tower_height) between 1 and 40),
  a1 int not null check (a1 between 1 and 100000),
  a2 int not null check (a2 between 1 and 100000),
  b1 int not null check (b1 between 1 and 100000)
);
create unique index if not exists stub_dimensions_unique
  on public.stub_dimensions (drawing_id, lower(tower_height));

create table if not exists public.stub_records (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete restrict,
  drawing_id uuid not null references public.project_drawings(id) on delete restrict,
  tower_ref text not null check (char_length(tower_ref) between 1 and 80),
  stage text not null default 'verifying'
    check (stage in ('verifying', 'setting', 'concreting', 'inspection', 'records', 'approval', 'completed')),
  concreted_on date,
  batch_no text check (char_length(batch_no) between 1 and 80),
  concreted_by_name text,
  -- Why the admin last sent it back.
  return_reason text check (char_length(return_reason) between 1 and 1000),
  returned_by_name text,
  approved_by uuid references public.user_profiles(id) on delete set null,
  approved_by_name text,
  approved_at timestamptz,
  created_by uuid references public.user_profiles(id) on delete set null,
  created_by_name text not null,
  created_at timestamptz not null default now()
);
create unique index if not exists stub_records_tower on public.stub_records (project_id, lower(tower_ref));
create index if not exists stub_records_drawing on public.stub_records (drawing_id);

-- Each time values were entered. The drawing's values are copied in, so an old
-- check still shows what it was checked against.
create table if not exists public.stub_settings (
  id uuid primary key default gen_random_uuid(),
  record_id uuid not null references public.stub_records(id) on delete cascade,
  dimension_id uuid not null references public.stub_dimensions(id) on delete restrict,
  tower_height text not null,
  a1 int not null check (a1 between 1 and 100000),
  a2 int not null check (a2 between 1 and 100000),
  b1 int not null check (b1 between 1 and 100000),
  drawing_a1 int not null,
  drawing_a2 int not null,
  drawing_b1 int not null,
  entered_by uuid references public.user_profiles(id) on delete set null,
  entered_by_name text not null,
  entered_at timestamptz not null default clock_timestamp(),
  -- Null until a Supervisor has checked it.
  verified boolean,
  checked_by uuid references public.user_profiles(id) on delete set null,
  checked_by_name text,
  checked_at timestamptz,
  reason text check (char_length(reason) between 1 and 1000),
  constraint verified_values_match check (verified is not true
    or (a1 = drawing_a1 and a2 = drawing_a2 and b1 = drawing_b1))
);
create index if not exists stub_settings_record on public.stub_settings (record_id, entered_at desc);
create index if not exists stub_settings_dimension on public.stub_settings (dimension_id);

create table if not exists public.stub_inspections (
  id uuid primary key default gen_random_uuid(),
  record_id uuid not null references public.stub_records(id) on delete cascade,
  inspected_on date not null,
  plumbness_mm numeric(5, 1) not null check (plumbness_mm >= 0),
  -- The project's limit at the time.
  limit_mm numeric(5, 1) not null,
  passed boolean not null generated always as (plumbness_mm <= limit_mm) stored,
  notes text check (char_length(notes) <= 1000),
  inspected_by_name text not null,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists stub_inspections_record on public.stub_inspections (record_id, created_at desc);

create table if not exists public.stub_files (
  id uuid primary key default gen_random_uuid(),
  record_id uuid not null references public.stub_records(id) on delete cascade,
  file_name text not null check (char_length(file_name) <= 200 and file_name ~* '\.(pdf|jpe?g|png|webp)$'),
  file_path text not null unique,
  uploaded_by_name text not null,
  uploaded_at timestamptz not null default clock_timestamp()
);
create index if not exists stub_files_record on public.stub_files (record_id);

-- Change history goes to audit_log, through the trigger from 0004.
do $$
declare t text;
begin
  foreach t in array array['stub_limits', 'stub_dimensions', 'stub_records', 'stub_settings', 'stub_inspections', 'stub_files']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('drop trigger if exists write_audit on public.%I', t);
    execute format('create trigger write_audit after insert or update or delete on public.%I
      for each row execute function private.write_audit()', t);
  end loop;
end;
$$;
create index if not exists audit_stub_files on public.audit_log ((old_values ->> 'file_path'))
  where table_name = 'stub_files';

-- 3. Shared checks -----------------------------------------------------------
-- Locks the record, so two people cannot race past a step.
create or replace function private.open_stub(p_record uuid, variadic p_stages text[]) returns public.stub_records
language plpgsql set search_path = '' as $$
declare
  r public.stub_records;
begin
  select * into r from public.stub_records where id = p_record for update;
  if r.id is null or not private.can_use_project(r.project_id::text) then
    raise exception 'This record was deleted, or you are not assigned to its project.';
  end if;
  if not r.stage = any (p_stages) then
    raise exception 'This record has moved to another step. Reload to see the latest.';
  end if;
  return r;
end;
$$;

create or replace function private.latest_setting(p_record uuid) returns public.stub_settings
language sql stable set search_path = '' as $$
  select * from public.stub_settings where record_id = p_record order by entered_at desc limit 1;
$$;

-- True when the drawing's table was corrected after these values were entered.
create or replace function private.drawing_changed(s public.stub_settings) returns boolean
language sql stable set search_path = '' as $$
  select (s.drawing_a1, s.drawing_a2, s.drawing_b1, s.tower_height)
    is distinct from (d.a1, d.a2, d.b1, d.tower_height)
  from public.stub_dimensions d where d.id = s.dimension_id;
$$;

-- Staff read the values from the drawing themselves, so they are told which
-- value differs but not what it should be.
create or replace function private.setting_view(s public.stub_settings) returns jsonb
language sql stable set search_path = '' as $$
  select to_jsonb(s) - array['entered_by', 'checked_by', 'drawing_a1', 'drawing_a2', 'drawing_b1']
    || jsonb_build_object(
      'wrong', array_remove(array[
        case when s.a1 <> s.drawing_a1 then 'A1' end,
        case when s.a2 <> s.drawing_a2 then 'A2' end,
        case when s.b1 <> s.drawing_b1 then 'B1' end], null),
      'drawing_changed', private.drawing_changed(s),
      'drawing', case when private.is_admin() or private.is_supervisor()
        then jsonb_build_object('a1', s.drawing_a1, 'a2', s.drawing_a2, 'b1', s.drawing_b1) end);
$$;

create or replace function private.stub_view(r public.stub_records) returns jsonb
language sql stable set search_path = '' as $$
  select to_jsonb(r) - array['created_by', 'approved_by'] || jsonb_build_object(
    'drawing_name', d.file_name,
    'setting', private.setting_view(private.latest_setting(r.id)))
  from public.project_drawings d where d.id = r.drawing_id;
$$;

-- Copies the drawing's values for the chosen height next to the entered ones.
create or replace function private.add_setting(p_record uuid, p_drawing uuid, p jsonb) returns void
language plpgsql set search_path = '' as $$
declare
  d public.stub_dimensions;
begin
  select * into d from public.stub_dimensions
  where id = (p ->> 'dimension_id')::uuid and drawing_id = p_drawing for share;
  if d.id is null then
    raise exception 'That tower height is no longer in the drawing table. Reload and choose again.';
  end if;
  insert into public.stub_settings (record_id, dimension_id, tower_height, a1, a2, b1,
    drawing_a1, drawing_a2, drawing_b1, entered_by, entered_by_name)
  values (p_record, d.id, d.tower_height, (p ->> 'a1')::int, (p ->> 'a2')::int, (p ->> 'b1')::int,
    d.a1, d.a2, d.b1, auth.uid(), private.user_name(auth.uid()));
end;
$$;

-- Takes text because storage paths are text.
create or replace function private.can_use_stub(p_record text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.stub_records
    where id::text = p_record and private.can_use_project(project_id::text));
$$;

-- As in 0006: a file still on a record can never be removed.
create or replace function private.can_remove_stub_file(p_path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.stub_files where file_path = p_path)
    and (split_part(p_path, '/', 2) = auth.uid()::text
      or exists (select 1 from public.audit_log where table_name = 'stub_files'
        and old_values ->> 'file_path' = p_path and user_id = auth.uid()));
$$;

-- 4. Functions the app calls -------------------------------------------------
-- Drawings are the approved ones the caller has opened with the access code;
-- an admin gets every approved one.
create or replace function public.stub_overview(p_project uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_sees_values boolean := private.is_admin() or private.is_supervisor();
begin
  if not private.can_use_project(p_project::text) then
    raise exception 'You are not assigned to this project.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'is_admin', private.is_admin(),
    'limit_mm', (select plumbness_mm from public.stub_limits where project_id = p_project),
    'drawings', coalesce((select jsonb_agg(jsonb_build_object(
        'id', d.id,
        'file_name', d.file_name,
        'dimensions', coalesce((select jsonb_agg(
            case when v_sees_values then to_jsonb(x) else jsonb_build_object('id', x.id, 'tower_height', x.tower_height) end
            order by x.a1, x.tower_height)
          from public.stub_dimensions x where x.drawing_id = d.id), '[]')) order by d.approved_at desc)
      from public.project_drawings d
      where d.project_id = p_project and d.approved_at is not null
        and (private.is_admin() or exists (select 1 from public.drawing_unlocks u
          where u.drawing_id = d.id and u.user_id = auth.uid()))), '[]'),
    'records', coalesce((select jsonb_agg(private.stub_view(r) order by r.created_at desc)
      from public.stub_records r where r.project_id = p_project), '[]'));
end;
$$;

create or replace function public.stub_detail(p_record uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  r public.stub_records;
  s public.stub_settings;
begin
  select * into r from public.stub_records where id = p_record;
  if r.id is null or not private.can_use_project(r.project_id::text) then
    raise exception 'This record was deleted, or you are not assigned to its project.';
  end if;
  s := private.latest_setting(r.id);
  return private.stub_view(r) || jsonb_build_object(
    'limit_mm', (select plumbness_mm from public.stub_limits where project_id = r.project_id),
    'can_verify', private.is_supervisor() and s.entered_by is distinct from auth.uid(),
    'can_approve', private.is_admin() and s.checked_by is distinct from auth.uid(),
    'can_delete', r.stage in ('verifying', 'setting')
      and (private.is_admin() or r.created_by is not distinct from auth.uid()),
    'heights', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'tower_height', x.tower_height)
        order by x.a1, x.tower_height)
      from public.stub_dimensions x where x.drawing_id = r.drawing_id), '[]'),
    'settings', (select jsonb_agg(private.setting_view(x) order by x.entered_at desc)
      from public.stub_settings x where x.record_id = r.id),
    'inspections', coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc)
      from public.stub_inspections x where x.record_id = r.id), '[]'),
    'files', coalesce((select jsonb_agg(to_jsonb(x) order by x.uploaded_at)
      from public.stub_files x where x.record_id = r.id), '[]'));
end;
$$;

create or replace function public.stub_set_limit(p_project uuid, p_limit numeric) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_admin();
  insert into public.stub_limits (project_id, plumbness_mm, set_by_name)
  values (p_project, p_limit, private.user_name(auth.uid()))
  on conflict (project_id) do update set plumbness_mm = excluded.plumbness_mm,
    set_by_name = excluded.set_by_name, set_at = now();
end;
$$;

-- Adds a tower height to the drawing's table, or corrects the one in p.id.
create or replace function public.stub_save_dimension(p_drawing uuid, p jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid := (p ->> 'id')::uuid;
begin
  perform private.require_admin();
  if not exists (select 1 from public.project_drawings where id = p_drawing and approved_at is not null) then
    raise exception 'Approve this drawing first.';
  end if;
  if v_id is null then
    insert into public.stub_dimensions (drawing_id, tower_height, a1, a2, b1)
    values (p_drawing, trim(p ->> 'tower_height'), (p ->> 'a1')::int, (p ->> 'a2')::int, (p ->> 'b1')::int);
  else
    update public.stub_dimensions set tower_height = trim(p ->> 'tower_height'),
      a1 = (p ->> 'a1')::int, a2 = (p ->> 'a2')::int, b1 = (p ->> 'b1')::int
    where id = v_id and drawing_id = p_drawing;
    if not found then
      raise exception 'Someone else deleted this tower height. Reload to see the latest.';
    end if;
  end if;
exception when unique_violation then
  raise exception 'This drawing already has that tower height.';
end;
$$;

create or replace function public.stub_delete_dimension(p_dimension uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_admin();
  delete from public.stub_dimensions where id = p_dimension;
exception when foreign_key_violation or restrict_violation then
  raise exception 'A stub record uses this tower height, so it cannot be deleted. Correct its values instead.';
end;
$$;

-- p: drawing_id, tower_ref, dimension_id, a1, a2, b1. Goes to the Supervisor.
create or replace function public.stub_start(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  d public.project_drawings;
  v_id uuid;
begin
  select * into d from public.project_drawings where id = (p ->> 'drawing_id')::uuid;
  if d.id is null or not private.can_use_project(d.project_id::text) then
    raise exception 'You are not assigned to this project.' using errcode = '42501';
  end if;
  if d.approved_at is null or not (private.is_admin() or exists (select 1 from public.drawing_unlocks
      where drawing_id = d.id and user_id = auth.uid())) then
    raise exception 'Open the approved drawing with its access code first.';
  end if;
  begin
    insert into public.stub_records (project_id, drawing_id, tower_ref, created_by, created_by_name)
    values (d.project_id, d.id, trim(p ->> 'tower_ref'), auth.uid(), private.user_name(auth.uid()))
    returning id into v_id;
  exception when unique_violation then
    raise exception 'This project already has a stub record for that tower.';
  end;
  perform private.add_setting(v_id, d.id, p);
  return v_id;
end;
$$;

-- New values, any time before concreting. They need a new check.
create or replace function public.stub_enter_setting(p_record uuid, p jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.stub_records := private.open_stub(p_record, 'verifying', 'setting', 'concreting');
begin
  perform private.add_setting(r.id, r.drawing_id, p);
  update public.stub_records set stage = 'verifying' where id = r.id;
end;
$$;

-- p_setting is the entry the Supervisor was looking at.
create or replace function public.stub_verify(p_record uuid, p_setting uuid, p_ok boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.stub_records := private.open_stub(p_record, 'verifying');
  s public.stub_settings := private.latest_setting(p_record);
begin
  if not private.is_supervisor() then
    raise exception 'Only a Supervisor can verify stub settings.';
  end if;
  if s.entered_by is not distinct from auth.uid() then
    raise exception 'You entered these values, so another Supervisor must check them.';
  end if;
  if s.id is distinct from p_setting then
    raise exception 'The values were changed after you opened this record. Reload and check them again.';
  end if;
  if p_ok is null or (not p_ok and nullif(trim(p_reason), '') is null) then
    raise exception 'Say what has to be corrected.';
  end if;
  if p_ok then
    if private.drawing_changed(s) then
      raise exception 'The drawing table was corrected after these values were entered. Send them back to be entered again.';
    end if;
    if (s.a1, s.a2, s.b1) is distinct from (s.drawing_a1, s.drawing_a2, s.drawing_b1) then
      raise exception 'These values do not match the approved drawing, so they cannot be verified.';
    end if;
  end if;
  update public.stub_settings set verified = p_ok, checked_by = auth.uid(),
    checked_by_name = private.user_name(auth.uid()), checked_at = clock_timestamp(),
    reason = case when not p_ok then trim(p_reason) end where id = s.id;
  update public.stub_records set stage = case when p_ok then 'concreting' else 'setting' end where id = r.id;
end;
$$;

create or replace function public.stub_concrete(p_record uuid, p_date date, p_batch text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.stub_records := private.open_stub(p_record, 'concreting');
  s public.stub_settings := private.latest_setting(p_record);
begin
  if private.drawing_changed(s) then
    raise exception 'The drawing table was corrected after this setting was verified. Enter the setting again before concreting.';
  end if;
  perform private.check_date(p_date);
  if p_date < (s.checked_at at time zone 'Asia/Kuala_Lumpur')::date then
    raise exception 'The concreting date is before the setting was verified.';
  end if;
  update public.stub_records set stage = 'inspection', concreted_on = p_date,
    batch_no = nullif(trim(p_batch), ''), concreted_by_name = private.user_name(auth.uid()) where id = r.id;
end;
$$;

-- Can be repeated until the record is submitted. Returns whether it passed.
create or replace function public.stub_inspect(p_record uuid, p_date date, p_plumbness numeric, p_notes text default null)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  r public.stub_records := private.open_stub(p_record, 'inspection', 'records');
  v_limit numeric := (select plumbness_mm from public.stub_limits where project_id = r.project_id);
  v_passed boolean;
begin
  if v_limit is null then
    raise exception 'An admin must set the plumbness limit for this project first.';
  end if;
  perform private.check_date(p_date);
  if p_date < r.concreted_on then
    raise exception 'The inspection date is before the concreting.';
  end if;
  insert into public.stub_inspections (record_id, inspected_on, plumbness_mm, limit_mm, notes, inspected_by_name)
  values (r.id, p_date, p_plumbness, v_limit, nullif(trim(p_notes), ''), private.user_name(auth.uid()))
  returning passed into v_passed;
  update public.stub_records set stage = case when v_passed then 'records' else 'inspection' end where id = r.id;
  return v_passed;
end;
$$;

create or replace function public.stub_add_file(p_record uuid, p_path text, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.stub_records := private.open_stub(p_record, 'records');
begin
  if p_path not like r.id::text || '/' || auth.uid()::text || '/%'
    or not exists (select 1 from storage.objects where bucket_id = 'stub-records' and name = p_path) then
    raise exception 'The file was not uploaded. Try again.';
  end if;
  insert into public.stub_files (record_id, file_name, file_path, uploaded_by_name)
  values (r.id, p_name, p_path, private.user_name(auth.uid()));
end;
$$;

-- Returns the path, which the app then removes from storage.
create or replace function public.stub_delete_file(p_record uuid, p_file uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare
  r public.stub_records := private.open_stub(p_record, 'records');
  v_path text;
begin
  delete from public.stub_files where id = p_file and record_id = r.id returning file_path into v_path;
  return v_path;
end;
$$;

create or replace function public.stub_submit(p_record uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.stub_records := private.open_stub(p_record, 'records');
begin
  if not exists (select 1 from public.stub_files where record_id = r.id) then
    raise exception 'Upload at least one verification record first.';
  end if;
  update public.stub_records set stage = 'approval' where id = r.id;
end;
$$;

-- Sending it back lets staff inspect again and change the files.
create or replace function public.stub_approve(p_record uuid, p_ok boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.stub_records := private.open_stub(p_record, 'approval');
begin
  perform private.require_admin();
  if (private.latest_setting(r.id)).checked_by is not distinct from auth.uid() then
    raise exception 'You verified this setting, so another admin must give the final approval.';
  end if;
  if p_ok is null or (not p_ok and nullif(trim(p_reason), '') is null) then
    raise exception 'Say what has to be corrected.';
  end if;
  if p_ok then
    update public.stub_records set stage = 'completed', approved_by = auth.uid(),
      approved_by_name = private.user_name(auth.uid()), approved_at = now(),
      return_reason = null, returned_by_name = null where id = r.id;
  else
    update public.stub_records set stage = 'records', return_reason = trim(p_reason),
      returned_by_name = private.user_name(auth.uid()) where id = r.id;
  end if;
end;
$$;

-- Only before a Supervisor has verified it.
create or replace function public.stub_delete(p_record uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  r public.stub_records := private.open_stub(p_record, 'verifying', 'setting');
begin
  if not (private.is_admin() or r.created_by is not distinct from auth.uid()) then
    raise exception 'Only the person who started this record, or an admin, can delete it.';
  end if;
  if exists (select 1 from public.stub_settings where record_id = r.id and verified) then
    raise exception 'This setting was verified before, so the record must be kept.';
  end if;
  delete from public.stub_records where id = r.id;
end;
$$;

revoke all on function private.open_stub(uuid, text[]), private.latest_setting(uuid),
  private.drawing_changed(public.stub_settings), private.setting_view(public.stub_settings),
  private.stub_view(public.stub_records), private.add_setting(uuid, uuid, jsonb),
  private.can_use_stub(text), private.can_remove_stub_file(text) from public, anon, authenticated;
grant execute on function private.can_use_stub(text), private.can_remove_stub_file(text) to authenticated;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname like 'stub\_%'
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end;
$$;

-- 5. Verification files ------------------------------------------------------
-- Private, 10 MB a file. Path: <record>/<uploader>/<random name>.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('stub-records', 'stub-records', false, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do nothing;

drop policy if exists "members upload stub records" on storage.objects;
create policy "members upload stub records" on storage.objects for insert to authenticated
  with check (
    bucket_id = 'stub-records'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and private.can_use_stub((storage.foldername(name))[1])
  );
-- Removing a file also needs read access to it.
drop policy if exists "members read stub records" on storage.objects;
create policy "members read stub records" on storage.objects for select to authenticated
  using (
    bucket_id = 'stub-records'
    and (private.can_use_stub((storage.foldername(name))[1]) or private.can_remove_stub_file(name))
  );
drop policy if exists "remove files taken off a stub record" on storage.objects;
create policy "remove files taken off a stub record" on storage.objects for delete to authenticated
  using (bucket_id = 'stub-records' and private.can_remove_stub_file(name));

commit;
