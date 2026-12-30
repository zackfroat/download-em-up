-- InsideTeam: user profiles, projects and staff assignments.
-- Run once in the Supabase SQL Editor. Safe to run again: it deletes no data.
begin;

-- 1. Tables ------------------------------------------------------------------
create table if not exists public.user_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null unique,
  full_name text not null,
  employee_id text not null unique,
  role text not null default 'staff' check (role in ('staff', 'admin')),
  department text,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.projects (
  id uuid primary key default gen_random_uuid(),
  code text not null check (char_length(trim(code)) between 1 and 30),
  name text not null check (char_length(trim(name)) between 1 and 150),
  client text,
  location text,
  start_date date,
  end_date date,
  status text not null default 'planning'
    check (status in ('planning', 'active', 'on_hold', 'completed')),
  created_by uuid default auth.uid() references public.user_profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint projects_dates_in_order check (end_date >= start_date)
);
create unique index if not exists projects_code_unique on public.projects (lower(code));

create table if not exists public.project_members (
  project_id uuid not null references public.projects(id) on delete cascade,
  user_id uuid not null references public.user_profiles(id) on delete cascade,
  added_at timestamptz not null default now(),
  primary key (project_id, user_id)
);
create index if not exists project_members_user on public.project_members (user_id);

-- 2. Helpers -----------------------------------------------------------------
-- Kept outside "public" so they are not callable through the API. They bypass
-- RLS on purpose: a policy that queries its own table recurses forever.
create schema if not exists private;
grant usage on schema private to authenticated;

create or replace function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_profiles where id = auth.uid() and role = 'admin'
  );
$$;

create or replace function private.is_member(p_project uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.project_members
    where project_id = p_project and user_id = auth.uid()
  );
$$;

-- Every new account starts as staff with no projects. The role is never read
-- from sign-up data, because whoever signs up controls that data.
create or replace function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.user_profiles (id, email, full_name, employee_id)
  values (
    new.id,
    new.email,
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''), split_part(new.email, '@', 1)),
    'IT-' || upper(right(replace(new.id::text, '-', ''), 12))
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

create or replace function private.touch_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

revoke all on all functions in schema private from public, anon;
grant execute on function private.is_admin(), private.is_member(uuid) to authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function private.handle_new_user();

drop trigger if exists touch_user_profiles on public.user_profiles;
create trigger touch_user_profiles before update on public.user_profiles
  for each row execute function private.touch_updated_at();

drop trigger if exists touch_projects on public.projects;
create trigger touch_projects before update on public.projects
  for each row execute function private.touch_updated_at();

-- Profiles for accounts that existed before this script.
insert into public.user_profiles (id, email, full_name, employee_id)
select id, email, split_part(email, '@', 1), 'IT-' || upper(right(replace(id::text, '-', ''), 12))
from auth.users where email is not null
on conflict do nothing;

-- 3. Access rules ------------------------------------------------------------
alter table public.user_profiles enable row level security;
alter table public.projects enable row level security;
alter table public.project_members enable row level security;

revoke all on public.user_profiles, public.projects, public.project_members from anon, authenticated;
grant select on public.user_profiles, public.projects, public.project_members to authenticated;
grant update (full_name, employee_id, role, department) on public.user_profiles to authenticated;
grant insert (code, name, client, location, start_date, end_date, status),
      update (code, name, client, location, start_date, end_date, status)
  on public.projects to authenticated;
grant insert (project_id, user_id), delete on public.project_members to authenticated;

drop policy if exists "read own profile or admin" on public.user_profiles;
create policy "read own profile or admin" on public.user_profiles for select to authenticated
  using (id = (select auth.uid()) or (select private.is_admin()));
drop policy if exists "admin updates profiles" on public.user_profiles;
create policy "admin updates profiles" on public.user_profiles for update to authenticated
  using ((select private.is_admin())) with check ((select private.is_admin()));

drop policy if exists "read assigned projects or admin" on public.projects;
create policy "read assigned projects or admin" on public.projects for select to authenticated
  using ((select private.is_admin()) or private.is_member(id));
drop policy if exists "admin creates projects" on public.projects;
create policy "admin creates projects" on public.projects for insert to authenticated
  with check ((select private.is_admin()));
drop policy if exists "admin updates projects" on public.projects;
create policy "admin updates projects" on public.projects for update to authenticated
  using ((select private.is_admin())) with check ((select private.is_admin()));

drop policy if exists "read own assignments or admin" on public.project_members;
create policy "read own assignments or admin" on public.project_members for select to authenticated
  using (user_id = (select auth.uid()) or (select private.is_admin()));
drop policy if exists "admin assigns staff" on public.project_members;
create policy "admin assigns staff" on public.project_members for insert to authenticated
  with check ((select private.is_admin()));
drop policy if exists "admin unassigns staff" on public.project_members;
create policy "admin unassigns staff" on public.project_members for delete to authenticated
  using ((select private.is_admin()));

commit;
