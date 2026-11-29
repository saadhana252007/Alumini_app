-- Migration 0009: Registration fixes (RLS for Courses & Branches, App Settings for Admission No)
-- Ensures anonymous registration can read active courses and branches without failure.

-- 1. Explicit Permissions & RLS for courses and branches
grant usage on schema public to anon, authenticated;
grant select on public.courses to anon, authenticated;
grant select on public.branches to anon, authenticated;

alter table public.courses enable row level security;
alter table public.branches enable row level security;

drop policy if exists "courses_read_public" on public.courses;
drop policy if exists "courses_read_active" on public.courses;
create policy "courses_read_public" on public.courses
  for select to anon, authenticated
  using (is_active = true);

drop policy if exists "branches_read_public" on public.branches;
drop policy if exists "branches_read_active" on public.branches;
create policy "branches_read_public" on public.branches
  for select to anon, authenticated
  using (is_active = true);

-- 2. App Settings for Admission Number validation rules (Bug 3)
create table if not exists public.app_settings (
  key text primary key,
  value jsonb not null,
  description text,
  updated_at timestamptz not null default now()
);

alter table public.app_settings enable row level security;
grant select on public.app_settings to anon, authenticated;

drop policy if exists "app_settings_read_public" on public.app_settings;
create policy "app_settings_read_public" on public.app_settings
  for select to anon, authenticated
  using (true);

insert into public.app_settings (key, value, description)
values
  ('admission_no_pattern', '"^[A-Za-z0-9/-]+$"', 'Regex pattern for lenient admission number format check'),
  ('admission_no_min_len', '4', 'Minimum length for admission number validation'),
  ('admission_no_max_len', '20', 'Maximum length for admission number validation')
on conflict (key) do update set
  value = excluded.value,
  description = excluded.description,
  updated_at = now();

-- 3. Notify PostgREST to reload schema cache
notify pgrst, 'reload schema';
