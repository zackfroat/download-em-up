-- InsideTeam: drawings sent in a project, approved by an admin and downloaded
-- with an access code. Run after 0001_projects.sql in the Supabase SQL Editor.
-- Safe to run again: it deletes no data.
begin;

-- 1. Tables ------------------------------------------------------------------
create table if not exists public.project_drawings (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references public.projects(id) on delete cascade,
  file_name text not null
    check (char_length(file_name) <= 200 and file_name ~* '\.(pdf|dwg|dxf|png|jpe?g)$'),
  file_path text not null unique,
  submitted_by uuid default auth.uid() references public.user_profiles(id) on delete set null,
  submitted_at timestamptz not null default now(),
  approved_by uuid references public.user_profiles(id) on delete set null,
  approved_at timestamptz
);
create index if not exists project_drawings_project on public.project_drawings (project_id);

-- Codes live apart from the drawings so staff can never read them.
create table if not exists public.drawing_access_codes (
  drawing_id uuid primary key references public.project_drawings(id) on delete cascade,
  project_id uuid not null references public.projects(id) on delete cascade,
  code text not null check (char_length(code) between 6 and 40)
);
create unique index if not exists drawing_codes_unique
  on public.drawing_access_codes (project_id, lower(code));

-- Who has entered the right code for which drawing.
create table if not exists public.drawing_unlocks (
  drawing_id uuid not null references public.project_drawings(id) on delete cascade,
  user_id uuid not null references public.user_profiles(id) on delete cascade,
  unlocked_at timestamptz not null default now(),
  primary key (drawing_id, user_id)
);

-- 2. Helpers -----------------------------------------------------------------
-- Takes text because storage paths are text.
create or replace function private.can_use_project(p_project text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_admin() or exists (
    select 1 from public.project_members
    where project_id::text = p_project and user_id = auth.uid()
  );
$$;

create or replace function private.has_unlocked(p_path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.project_drawings d
    join public.drawing_unlocks u on u.drawing_id = d.id
    where d.file_path = p_path and u.user_id = auth.uid()
  );
$$;

revoke all on function private.can_use_project(text), private.has_unlocked(text) from public, anon;
grant execute on function private.can_use_project(text), private.has_unlocked(text) to authenticated;

-- Admin approves the file that was sent and gives it an access code.
create or replace function public.approve_drawing(p_drawing uuid, p_code text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  d public.project_drawings;
begin
  if not private.is_admin() then
    raise exception 'Only an admin can approve drawings.' using errcode = '42501';
  end if;
  select * into d from public.project_drawings where id = p_drawing for update;
  if d.id is null then
    raise exception 'Drawing not found.';
  end if;
  if d.approved_at is not null then
    raise exception 'This drawing is already approved.';
  end if;
  if not exists (select 1 from storage.objects where bucket_id = 'drawings' and name = d.file_path) then
    raise exception 'The file for this drawing is missing.';
  end if;
  insert into public.drawing_access_codes (drawing_id, project_id, code)
  values (d.id, d.project_id, trim(p_code));
  update public.project_drawings
  set approved_at = now(), approved_by = auth.uid() where id = d.id;
end;
$$;

-- Finds the approved drawing for a code and lets the caller download it.
create or replace function public.find_drawing_by_code(p_project uuid, p_code text)
returns table (id uuid, project_id uuid, file_name text, file_path text, submitted_at timestamptz, approved_at timestamptz)
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
begin
  if not private.can_use_project(p_project::text) then
    raise exception 'You are not assigned to this project.' using errcode = '42501';
  end if;
  select c.drawing_id into v_id from public.drawing_access_codes c
  where c.project_id = p_project and lower(c.code) = lower(trim(p_code));
  if v_id is null then
    return;
  end if;
  insert into public.drawing_unlocks (drawing_id, user_id) values (v_id, auth.uid())
  on conflict do nothing;
  return query
    select d.id, d.project_id, d.file_name, d.file_path, d.submitted_at, d.approved_at
    from public.project_drawings d where d.id = v_id;
end;
$$;

revoke all on function public.approve_drawing(uuid, text), public.find_drawing_by_code(uuid, text)
  from public, anon;
grant execute on function public.approve_drawing(uuid, text), public.find_drawing_by_code(uuid, text)
  to authenticated;

-- 3. Access rules ------------------------------------------------------------
alter table public.project_drawings enable row level security;
alter table public.drawing_access_codes enable row level security;
alter table public.drawing_unlocks enable row level security;

revoke all on public.project_drawings, public.drawing_access_codes, public.drawing_unlocks
  from anon, authenticated;
grant select on public.project_drawings, public.drawing_access_codes, public.drawing_unlocks
  to authenticated;
grant insert (project_id, file_name, file_path) on public.project_drawings to authenticated;

drop policy if exists "read own drawings or admin" on public.project_drawings;
create policy "read own drawings or admin" on public.project_drawings for select to authenticated
  using ((select private.is_admin())
    or (submitted_by = (select auth.uid()) and private.is_member(project_id)));
drop policy if exists "members send drawings" on public.project_drawings;
create policy "members send drawings" on public.project_drawings for insert to authenticated
  with check (
    submitted_by = (select auth.uid())
    and private.can_use_project(project_id::text)
    and file_path like project_id::text || '/' || (select auth.uid())::text || '/%'
  );

drop policy if exists "admin reads codes" on public.drawing_access_codes;
create policy "admin reads codes" on public.drawing_access_codes for select to authenticated
  using ((select private.is_admin()));
drop policy if exists "admin reads unlocks" on public.drawing_unlocks;
create policy "admin reads unlocks" on public.drawing_unlocks for select to authenticated
  using ((select private.is_admin()));

-- 4. Files -------------------------------------------------------------------
-- Private bucket, 50 MB a file. Path: <project>/<sender>/<random name>.
-- No update or delete rule: an approved file cannot be swapped afterwards.
insert into storage.buckets (id, name, public, file_size_limit)
values ('drawings', 'drawings', false, 52428800)
on conflict (id) do nothing;

drop policy if exists "members upload drawings" on storage.objects;
create policy "members upload drawings" on storage.objects for insert to authenticated
  with check (
    bucket_id = 'drawings'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and private.can_use_project((storage.foldername(name))[1])
  );
drop policy if exists "download own, unlocked or admin" on storage.objects;
create policy "download own, unlocked or admin" on storage.objects for select to authenticated
  using (
    bucket_id = 'drawings'
    and private.can_use_project((storage.foldername(name))[1])
    and (
      (select private.is_admin())
      or (storage.foldername(name))[2] = (select auth.uid())::text
      or private.has_unlocked(name)
    )
  );

commit;
