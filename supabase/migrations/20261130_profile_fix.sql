-- ============================================================================
-- Migration: 20261130_profile_fix.sql
-- Description: Self-contained fix for missing profiles columns, courses & branches
-- ============================================================================

-- 1. Ensure courses and branches tables exist
create table if not exists public.courses (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  code text not null unique,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.branches (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses(id) on delete cascade,
  name text not null,
  normalized_name text not null,
  is_discontinued boolean not null default false,
  is_active boolean not null default true,
  sort_order integer not null default 0,
  source text not null default 'official' check (source in ('official', 'user_submitted')),
  years_offered_approx text,
  created_at timestamptz not null default now(),
  constraint branches_course_norm_unique unique (course_id, normalized_name)
);

alter table public.courses enable row level security;
alter table public.branches enable row level security;

grant select on public.courses to anon, authenticated;
grant select on public.branches to anon, authenticated;

drop policy if exists "courses_read_all" on public.courses;
create policy "courses_read_all" on public.courses for select using (true);

drop policy if exists "branches_read_all" on public.branches;
create policy "branches_read_all" on public.branches for select using (true);

-- Seed standard courses if empty
insert into public.courses (id, name, code, sort_order) values
  ('c1000000-0000-0000-0000-000000000001', 'B.Tech', 'BTECH', 1),
  ('c1000000-0000-0000-0000-000000000002', 'M.Tech', 'MTECH', 2),
  ('c1000000-0000-0000-0000-000000000003', 'B.Tech + M.Tech (Dual Degree)', 'DUAL', 3),
  ('c1000000-0000-0000-0000-000000000004', 'Integrated M.Tech', 'INT_MTECH', 4),
  ('c1000000-0000-0000-0000-000000000005', 'M.Sc.', 'MSC', 5),
  ('c1000000-0000-0000-0000-000000000006', 'Integrated M.Sc.', 'INT_MSC', 6),
  ('c1000000-0000-0000-0000-000000000007', 'M.Sc. Tech', 'MSC_TECH', 7),
  ('c1000000-0000-0000-0000-000000000008', 'MBA', 'MBA', 8),
  ('c1000000-0000-0000-0000-000000000009', 'Executive MBA', 'EMBA', 9),
  ('c1000000-0000-0000-0000-000000000010', 'Ph.D.', 'PHD', 10),
  ('c1000000-0000-0000-0000-000000000011', 'Other Degree / Diploma', 'OTHER', 99)
on conflict (code) do nothing;

-- 2. Add all missing profile columns
alter table public.profiles
  add column if not exists alt_email text,
  add column if not exists alternate_email text,
  add column if not exists alt_phone text,
  add column if not exists alternate_phone text,
  add column if not exists alt_phone_e164 text,
  add column if not exists course text,
  add column if not exists course_name text,
  add column if not exists course_id uuid references public.courses(id) on delete set null,
  add column if not exists course_custom text,
  add column if not exists branch text,
  add column if not exists branch_name text,
  add column if not exists branch_id uuid references public.branches(id) on delete set null,
  add column if not exists branch_custom text,
  add column if not exists is_retired boolean default false,
  add column if not exists retirement_year integer,
  add column if not exists previous_designation text,
  add column if not exists previous_organisation text,
  add column if not exists address text,
  add column if not exists city text,
  add column if not exists state text,
  add column if not exists country text,
  add column if not exists pin text,
  add column if not exists postal_code text;

-- 3. Sync alias columns bidirectionally
create or replace function public.sync_profile_column_aliases()
returns trigger language plpgsql as $$
begin
  if new.alt_email is not null and new.alternate_email is null then
    new.alternate_email := new.alt_email;
  elsif new.alternate_email is not null and new.alt_email is null then
    new.alt_email := new.alternate_email;
  end if;

  if new.alt_phone is not null and new.alternate_phone is null then
    new.alternate_phone := new.alt_phone;
  elsif new.alternate_phone is not null and new.alt_phone is null then
    new.alt_phone := new.alternate_phone;
  end if;

  if new.alt_phone_e164 is null then
    new.alt_phone_e164 := coalesce(new.alternate_phone, new.alt_phone);
  end if;

  if new.course is not null and new.course_name is null then
    new.course_name := new.course;
  elsif new.course_name is not null and new.course is null then
    new.course := new.course_name;
  end if;

  if new.branch is not null and new.branch_name is null then
    new.branch_name := new.branch;
  elsif new.branch_name is not null and new.branch is null then
    new.branch := new.branch_name;
  end if;

  if new.pin is not null and new.postal_code is null then
    new.postal_code := new.pin;
  elsif new.postal_code is not null and new.pin is null then
    new.pin := new.postal_code;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_profiles_sync_column_aliases on public.profiles;
create trigger trg_profiles_sync_column_aliases
  before insert or update on public.profiles
  for each row execute function public.sync_profile_column_aliases();

-- Backfill existing rows
update public.profiles
   set alternate_email = coalesce(alternate_email, alt_email),
       alt_email = coalesce(alt_email, alternate_email),
       alternate_phone = coalesce(alternate_phone, alt_phone),
       alt_phone = coalesce(alt_phone, alternate_phone),
       course_name = coalesce(course_name, course),
       course = coalesce(course, course_name),
       branch_name = coalesce(branch_name, branch),
       branch = coalesce(branch, branch_name),
       pin = coalesce(pin, postal_code),
       postal_code = coalesce(postal_code, pin)
 where alternate_email is null or alt_email is null or course_name is null or branch_name is null;

-- 4. Ensure RLS policies on profiles
alter table public.profiles enable row level security;

drop policy if exists "Users can read own profile" on public.profiles;
create policy "Users can read own profile"
  on public.profiles for select
  using (
    auth.uid() = id or exists (
      select 1 from public.profiles admin_p
      where admin_p.id = auth.uid() and admin_p.role in ('edc_admin', 'super_admin', 'dean_admin')
    )
  );

drop policy if exists "Users can update own profile" on public.profiles;
create policy "Users can update own profile"
  on public.profiles for update
  using (auth.uid() = id);

-- 5. Reload PostgREST schema cache
notify pgrst, 'reload schema';

-- Verification query
select column_name, data_type
  from information_schema.columns
 where table_name = 'profiles'
   and column_name in (
     'alt_email', 'alternate_email', 'alt_phone', 'alternate_phone',
     'course', 'course_name', 'branch', 'branch_name',
     'is_retired', 'retirement_year', 'previous_designation', 'previous_organisation'
   );
