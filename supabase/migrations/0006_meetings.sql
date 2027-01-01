-- InsideTeam: MOD-08 Communication & Coordination. Meetings with discussion
-- points, decisions, action items, private minutes files and distribution.
-- Run after 0005_budget_claims.sql in the Supabase SQL Editor.
-- Safe to run again: it deletes no data.
begin;

-- 1. Tables ------------------------------------------------------------------
-- Every read and write goes through the functions in section 3.
create table if not exists public.meetings (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete restrict,
  title text not null check (char_length(title) between 1 and 200),
  meeting_date date not null check (meeting_date between '2000-01-01' and '2100-01-01'),
  meeting_type text not null check (meeting_type in ('weekly', 'monthly', 'technical', 'other')),
  -- Null until the minutes have been sent to the relevant staff.
  distributed_on date,
  distributed_to text check (char_length(distributed_to) <= 1000),
  created_by uuid references public.user_profiles(id) on delete set null,
  -- Kept as text, so the record survives the account.
  created_by_name text not null,
  created_at timestamptz not null default now(),
  constraint distributed_after_meeting check (distributed_on >= meeting_date)
);
create index if not exists meetings_project on public.meetings (project_id, meeting_date desc);

create table if not exists public.meeting_points (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.meetings(id) on delete cascade,
  topic text not null check (char_length(topic) between 1 and 500),
  notes text check (char_length(notes) <= 4000),
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists meeting_points_meeting on public.meeting_points (meeting_id);

create table if not exists public.meeting_decisions (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.meetings(id) on delete cascade,
  decision text not null check (char_length(decision) between 1 and 2000),
  -- The discussion points it came from. The functions below keep them valid.
  point_ids uuid[] not null default '{}',
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists meeting_decisions_meeting on public.meeting_decisions (meeting_id);

create table if not exists public.meeting_actions (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.meetings(id) on delete cascade,
  description text not null check (char_length(description) between 1 and 1000),
  -- A name, because the person in charge can be a client or a consultant.
  pic text not null check (char_length(pic) between 1 and 150),
  due_on date not null,
  priority text not null check (priority in ('low', 'medium', 'high')),
  status text not null check (status in ('pending', 'in_progress', 'completed')),
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists meeting_actions_meeting on public.meeting_actions (meeting_id);

create table if not exists public.meeting_documents (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.meetings(id) on delete cascade,
  file_name text not null check (char_length(file_name) <= 200 and file_name ~* '\.(pdf|docx?)$'),
  file_path text not null unique,
  uploaded_by text not null,
  uploaded_at timestamptz not null default clock_timestamp()
);
create index if not exists meeting_documents_meeting on public.meeting_documents (meeting_id);

-- Change history goes to audit_log, through the trigger from 0004.
do $$
declare t text;
begin
  foreach t in array array['meetings', 'meeting_points', 'meeting_decisions', 'meeting_actions', 'meeting_documents']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('drop trigger if exists write_audit on public.%I', t);
    execute format('create trigger write_audit after insert or update or delete on public.%I
      for each row execute function private.write_audit()', t);
  end loop;
end;
$$;
create index if not exists audit_meeting_files on public.audit_log ((old_values ->> 'file_path'))
  where table_name = 'meeting_documents';

-- 2. Shared checks -----------------------------------------------------------
-- Locks the meeting, so two people cannot race past a rule.
create or replace function private.open_meeting(p_meeting uuid) returns public.meetings
language plpgsql set search_path = '' as $$
declare
  m public.meetings;
begin
  select * into m from public.meetings where id = p_meeting for update;
  if m.id is null or not private.can_use_project(m.project_id::text) then
    raise exception 'This meeting was deleted, or you are not assigned to its project.';
  end if;
  return m;
end;
$$;

create or replace function private.meeting_view(m public.meetings) returns jsonb
language sql stable set search_path = '' as $$
  select to_jsonb(m) - 'created_by' || jsonb_build_object(
    'project', p.name,
    'can_delete', private.is_admin() or m.created_by is not distinct from auth.uid(),
    'document_count', (select count(*) from public.meeting_documents d where d.meeting_id = m.id),
    'actions', coalesce((select jsonb_agg(to_jsonb(a) order by a.created_at)
      from public.meeting_actions a where a.meeting_id = m.id), '[]'))
  from public.projects p where p.id = m.project_id;
$$;

-- Takes text because storage paths are text.
create or replace function private.can_use_meeting(p_meeting text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.meetings
    where id::text = p_meeting and private.can_use_project(project_id::text));
$$;

-- A file still on a record can never be removed. Any other file can be removed
-- by whoever took it off its record, or by its uploader when saving failed.
create or replace function private.can_remove_minutes(p_path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.meeting_documents where file_path = p_path)
    and (split_part(p_path, '/', 2) = auth.uid()::text
      or exists (select 1 from public.audit_log where table_name = 'meeting_documents'
        and old_values ->> 'file_path' = p_path and user_id = auth.uid()));
$$;

-- 3. Functions the app calls -------------------------------------------------
-- Every meeting of the caller's projects, with its action items.
create or replace function public.meeting_list() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.meeting_view(m) order by m.meeting_date desc, m.created_at desc), '[]')
  from public.meetings m where private.can_use_project(m.project_id::text);
$$;

create or replace function public.meeting_detail(p_meeting uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  m public.meetings;
begin
  select * into m from public.meetings where id = p_meeting;
  if m.id is null or not private.can_use_project(m.project_id::text) then
    raise exception 'This meeting was deleted, or you are not assigned to its project.';
  end if;
  return private.meeting_view(m) || jsonb_build_object(
    'points', coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at)
      from public.meeting_points x where x.meeting_id = m.id), '[]'),
    'decisions', coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at)
      from public.meeting_decisions x where x.meeting_id = m.id), '[]'),
    'documents', coalesce((select jsonb_agg(to_jsonb(x) order by x.uploaded_at)
      from public.meeting_documents x where x.meeting_id = m.id), '[]'),
    -- Suggestions for the person in charge. Any other name can be typed.
    'people', coalesce((select jsonb_agg(u.full_name order by u.full_name)
      from public.project_members pm join public.user_profiles u on u.id = pm.user_id
      where pm.project_id = m.project_id), '[]'));
end;
$$;

-- Creates a meeting, or changes the one in p.id.
create or replace function public.meeting_save(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid := (p ->> 'id')::uuid;
  v_project uuid := (p ->> 'project_id')::uuid;
  v_date date := (p ->> 'meeting_date')::date;
  m public.meetings;
begin
  if auth.uid() is null or v_project is null or not private.can_use_project(v_project::text) then
    raise exception 'You are not assigned to this project.' using errcode = '42501';
  end if;
  if v_id is null then
    insert into public.meetings (project_id, title, meeting_date, meeting_type, created_by, created_by_name)
    values (v_project, trim(p ->> 'title'), v_date, p ->> 'meeting_type', auth.uid(), private.user_name(auth.uid()))
    returning id into v_id;
  else
    m := private.open_meeting(v_id);
    if m.distributed_on < v_date then
      raise exception 'The minutes were distributed before this date. Change the distribution date first.';
    end if;
    update public.meetings set project_id = v_project, title = trim(p ->> 'title'), meeting_date = v_date,
      meeting_type = p ->> 'meeting_type' where id = v_id;
  end if;
  return v_id;
end;
$$;

-- Returns the paths of its files, which the app then removes from storage.
create or replace function public.meeting_delete(p_meeting uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  m public.meetings := private.open_meeting(p_meeting);
  v_paths jsonb;
begin
  if not (private.is_admin() or m.created_by is not distinct from auth.uid()) then
    raise exception 'Only the person who created this meeting, or an admin, can delete it.';
  end if;
  select coalesce(jsonb_agg(file_path), '[]') into v_paths from public.meeting_documents where meeting_id = m.id;
  delete from public.meetings where id = m.id;
  return v_paths;
end;
$$;

-- p_kind: point, decision or action. Adds one, or changes the one in p.id.
create or replace function public.meeting_save_item(p_meeting uuid, p_kind text, p jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  m public.meetings := private.open_meeting(p_meeting);
  v_id uuid := (p ->> 'id')::uuid;
  v_points uuid[];
  v_due date := (p ->> 'due_on')::date;
begin
  if p_kind = 'point' then
    if v_id is null then
      insert into public.meeting_points (meeting_id, topic, notes)
      values (m.id, trim(p ->> 'topic'), nullif(trim(p ->> 'notes'), ''));
      return;
    end if;
    update public.meeting_points set topic = trim(p ->> 'topic'), notes = nullif(trim(p ->> 'notes'), '')
    where id = v_id and meeting_id = m.id;
  elsif p_kind = 'decision' then
    -- Keeps only points of this meeting that still exist.
    select coalesce(array_agg(x.id order by x.created_at), '{}') into v_points from public.meeting_points x
    where x.meeting_id = m.id and coalesce(p -> 'point_ids', '[]') ? x.id::text;
    if v_id is null then
      insert into public.meeting_decisions (meeting_id, decision, point_ids)
      values (m.id, trim(p ->> 'decision'), v_points);
      return;
    end if;
    update public.meeting_decisions set decision = trim(p ->> 'decision'), point_ids = v_points
    where id = v_id and meeting_id = m.id;
  elsif p_kind = 'action' then
    if v_due < m.meeting_date then
      raise exception 'The target date is before the meeting.';
    end if;
    if v_id is null then
      insert into public.meeting_actions (meeting_id, description, pic, due_on, priority, status)
      values (m.id, trim(p ->> 'description'), trim(p ->> 'pic'), v_due, p ->> 'priority', p ->> 'status');
      return;
    end if;
    update public.meeting_actions set description = trim(p ->> 'description'), pic = trim(p ->> 'pic'),
      due_on = v_due, priority = p ->> 'priority', status = p ->> 'status'
    where id = v_id and meeting_id = m.id;
  else
    raise exception 'Unknown item.';
  end if;
  if not found then
    raise exception 'Someone else deleted this item. Reload to see the latest record.';
  end if;
end;
$$;

-- p_kind: point, decision, action or document. Returns the path of a deleted
-- document's file, which the app then removes from storage.
create or replace function public.meeting_delete_item(p_meeting uuid, p_kind text, p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare
  m public.meetings := private.open_meeting(p_meeting);
  v_path text;
begin
  if p_kind = 'point' then
    update public.meeting_decisions set point_ids = array_remove(point_ids, p_id)
    where meeting_id = m.id and p_id = any (point_ids);
    delete from public.meeting_points where id = p_id and meeting_id = m.id;
  elsif p_kind = 'decision' then
    delete from public.meeting_decisions where id = p_id and meeting_id = m.id;
  elsif p_kind = 'action' then
    delete from public.meeting_actions where id = p_id and meeting_id = m.id;
  elsif p_kind = 'document' then
    delete from public.meeting_documents where id = p_id and meeting_id = m.id returning file_path into v_path;
  else
    raise exception 'Unknown item.';
  end if;
  return v_path;
end;
$$;

-- Records an uploaded file. With p_replaces it takes that document's place and
-- returns the path of the old file, which the app then removes from storage.
create or replace function public.meeting_save_document(p_meeting uuid, p_path text, p_name text, p_replaces uuid)
returns text
language plpgsql security definer set search_path = '' as $$
declare
  m public.meetings := private.open_meeting(p_meeting);
  v_old text;
begin
  -- It must be a file this user uploaded for this meeting.
  if split_part(p_path, '/', 1) <> m.id::text or split_part(p_path, '/', 2) <> auth.uid()::text
    or not exists (select 1 from storage.objects where bucket_id = 'meeting-minutes' and name = p_path) then
    raise exception 'The file was not uploaded. Try again.';
  end if;
  if p_replaces is null then
    insert into public.meeting_documents (meeting_id, file_name, file_path, uploaded_by)
    values (m.id, p_name, p_path, private.user_name(auth.uid()));
    return null;
  end if;
  select file_path into v_old from public.meeting_documents where id = p_replaces and meeting_id = m.id;
  if v_old is null then
    raise exception 'Someone else deleted this document. Reload to see the latest record.';
  end if;
  update public.meeting_documents set file_name = p_name, file_path = p_path,
    uploaded_by = private.user_name(auth.uid()), uploaded_at = clock_timestamp() where id = p_replaces;
  return v_old;
end;
$$;

-- p_date is null when the minutes have not been distributed.
create or replace function public.meeting_set_distribution(p_meeting uuid, p_date date, p_to text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  m public.meetings := private.open_meeting(p_meeting);
begin
  if p_date is not null then
    perform private.check_date(p_date);
    if p_date < m.meeting_date then
      raise exception 'The distribution date is before the meeting.';
    end if;
  end if;
  update public.meetings set distributed_on = p_date,
    distributed_to = case when p_date is not null then nullif(trim(p_to), '') end where id = m.id;
end;
$$;

revoke all on function private.open_meeting(uuid), private.meeting_view(public.meetings),
  private.can_use_meeting(text), private.can_remove_minutes(text) from public, anon, authenticated;
grant execute on function private.can_use_meeting(text), private.can_remove_minutes(text) to authenticated;
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname like 'meeting\_%'
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end;
$$;

-- 4. Minutes files -----------------------------------------------------------
-- Private, 20 MB a file. Path: <meeting>/<uploader>/<random name>. There is no
-- update rule: replacing a document uploads a new file.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('meeting-minutes', 'meeting-minutes', false, 20971520, array['application/pdf', 'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict (id) do nothing;

drop policy if exists "members upload minutes" on storage.objects;
create policy "members upload minutes" on storage.objects for insert to authenticated
  with check (
    bucket_id = 'meeting-minutes'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and private.can_use_meeting((storage.foldername(name))[1])
  );
-- Removing a file also needs read access to it.
drop policy if exists "members read minutes" on storage.objects;
create policy "members read minutes" on storage.objects for select to authenticated
  using (
    bucket_id = 'meeting-minutes'
    and (private.can_use_meeting((storage.foldername(name))[1]) or private.can_remove_minutes(name))
  );
drop policy if exists "remove minutes taken off a record" on storage.objects;
create policy "remove minutes taken off a record" on storage.objects for delete to authenticated
  using (bucket_id = 'meeting-minutes' and private.can_remove_minutes(name));

commit;
