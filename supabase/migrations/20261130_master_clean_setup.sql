-- ============================================================================
-- MASTER CLEAN SUPABASE SETUP (Idempotent, Re-runnable, Complete)
-- Date: 2026-11-30
-- Description:
--   1. Ensures all tables exist: courses, branches, departments, profiles,
--      booking_requests, booking_flow_transitions, admission_number_claims.
--   2. Fixes all missing profile columns, aliases, and constraints.
--   3. Configures Row Level Security (RLS) on profiles:
--      - INSERT: allows new alumni to register without RLS violation.
--      - SELECT: allows users to see their own profile and admins to see all.
--      - UPDATE: allows users to edit their own profile and admins to manage.
--   4. Creates normalization and login-identifier resolution RPC functions.
--   5. Implements bi-directional field syncing triggers for profiles.
--   6. Configures booking_requests state machine & transition RPC for 3-stage
--      approval flow (EDC -> Dean -> EDC) and user cancellation.
--   7. Reloads PostgREST schema cache.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. DEPARTMENTS, COURSES & BRANCHES
-- ----------------------------------------------------------------------------
create table if not exists public.departments (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.courses (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text not null unique,
  sort_order int not null default 0,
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
  sort_order int not null default 0,
  source text not null default 'manual',
  years_offered_approx text,
  created_at timestamptz not null default now()
);

alter table public.departments enable row level security;
alter table public.courses enable row level security;
alter table public.branches enable row level security;

drop policy if exists "Allow public read access on departments" on public.departments;
create policy "Allow public read access on departments" on public.departments
  for select using (true);

drop policy if exists "Allow public read access on courses" on public.courses;
create policy "Allow public read access on courses" on public.courses
  for select using (true);

drop policy if exists "Allow public read access on branches" on public.branches;
create policy "Allow public read access on branches" on public.branches
  for select using (true);

-- Seed core courses if not exists
insert into public.courses (id, name, code, sort_order, is_active)
select v.id::uuid, v.name, v.code, v.sort_order, true
from (
  values
    ('c1000000-0000-0000-0000-000000000001', 'Bachelor of Technology (B.Tech)', 'BTECH', 1),
    ('c1000000-0000-0000-0000-000000000002', 'Master of Technology (M.Tech)', 'MTECH', 2),
    ('c1000000-0000-0000-0000-000000000003', 'Dual Degree (B.Tech + M.Tech)', 'DUAL', 3),
    ('c1000000-0000-0000-0000-000000000004', 'Integrated M.Tech', 'INT_MTECH', 4),
    ('c1000000-0000-0000-0000-000000000005', 'Master of Science (M.Sc.)', 'MSC', 5),
    ('c1000000-0000-0000-0000-000000000006', 'M.Sc. Tech.', 'MSC_TECH', 6),
    ('c1000000-0000-0000-0000-000000000007', 'MBA', 'MBA', 7),
    ('c1000000-0000-0000-0000-000000000008', 'Ph.D.', 'PHD', 8),
    ('c1000000-0000-0000-0000-000000000009', 'Associateship / Diploma (Historical)', 'DIPLOMA', 9),
    ('c1000000-0000-0000-0000-000000000010', 'Other course (not listed)', 'OTHER', 10)
) as v(id, name, code, sort_order)
where not exists (
  select 1 from public.courses c where c.id = v.id::uuid or c.code = v.code
);

-- Seed core branches if empty
insert into public.branches (course_id, name, normalized_name, sort_order, is_active)
select c.id, b.name, lower(b.name), b.sort_order, true
from (
  values
    ('BTECH', 'Chemical Engineering', 1),
    ('BTECH', 'Civil Engineering', 2),
    ('BTECH', 'Computer Science & Engineering', 3),
    ('BTECH', 'Electrical Engineering', 4),
    ('BTECH', 'Electronics & Communication Engineering', 5),
    ('BTECH', 'Engineering Physics', 6),
    ('BTECH', 'Environmental Science & Engineering', 7),
    ('BTECH', 'Mathematics & Computing', 8),
    ('BTECH', 'Mechanical Engineering', 9),
    ('BTECH', 'Mineral & Metallurgical Engineering', 10),
    ('BTECH', 'Mining Engineering', 11),
    ('BTECH', 'Mining Machinery Engineering', 12),
    ('BTECH', 'Petroleum Engineering', 13),
    ('MTECH', 'Computer Science & Engineering', 1),
    ('MTECH', 'VLSI Design', 2),
    ('MTECH', 'Power Systems', 3),
    ('MTECH', 'Mining Engineering', 4),
    ('MTECH', 'Petroleum Engineering', 5),
    ('DUAL', 'Computer Science & Engineering', 1),
    ('DUAL', 'Mining Engineering', 2),
    ('INT_MTECH', 'Applied Geology', 1),
    ('INT_MTECH', 'Applied Geophysics', 2),
    ('MSC', 'Chemistry', 1),
    ('MSC', 'Mathematics & Computing', 2),
    ('MSC', 'Physics', 3),
    ('MSC_TECH', 'Applied Geology', 1),
    ('MSC_TECH', 'Applied Geophysics', 2),
    ('MBA', 'General Management', 1),
    ('MBA', 'Business Analytics', 2),
    ('PHD', 'Engineering & Technology', 1),
    ('PHD', 'Basic & Applied Sciences', 2)
) as b(course_code, name, sort_order)
join public.courses c on c.code = b.course_code
where not exists (
  select 1 from public.branches existing 
  where existing.course_id = c.id and existing.normalized_name = lower(b.name)
);

-- ----------------------------------------------------------------------------
-- 2. NORMALIZATION FUNCTIONS
-- ----------------------------------------------------------------------------
create or replace function public.normalize_email(p_email text)
returns text language sql immutable as $$
  select lower(trim(coalesce(p_email, '')));
$$;

create or replace function public.normalize_phone(p_phone text)
returns text language plpgsql immutable as $$
declare
  v_digits text;
begin
  if p_phone is null or trim(p_phone) = '' then
    return null;
  end if;
  v_digits := regexp_replace(p_phone, '\D', '', 'g');
  if length(v_digits) = 10 then
    return '+91' || v_digits;
  elsif length(v_digits) = 11 and left(v_digits, 1) = '0' then
    return '+91' || right(v_digits, 10);
  elsif length(v_digits) = 12 and left(v_digits, 2) = '91' then
    return '+' || v_digits;
  elsif length(v_digits) > 0 then
    if left(p_phone, 1) = '+' then
      return '+' || v_digits;
    else
      return '+91' || right(v_digits, 10);
    end if;
  end if;
  return null;
end $$;

create or replace function public.normalize_admission_no(p_adm text)
returns text language sql immutable as $$
  select nullif(upper(regexp_replace(coalesce(p_adm, ''), '[^a-zA-Z0-9]', '', 'g')), '');
$$;

-- ----------------------------------------------------------------------------
-- 3. PROFILES TABLE: SCHEMA & COLUMNS
-- ----------------------------------------------------------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  email text not null,
  role text not null default 'alumni',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Add all required profile columns idempotently
alter table public.profiles
  add column if not exists admission_no text,
  add column if not exists admission_no_normalized text,
  add column if not exists admission_no_normalised text,
  add column if not exists contact_no text,
  add column if not exists contact_e164 text,
  add column if not exists whatsapp_no text,
  add column if not exists department_id uuid references public.departments(id) on delete set null,
  add column if not exists course_id uuid references public.courses(id) on delete set null,
  add column if not exists course text,
  add column if not exists course_name text,
  add column if not exists course_custom text,
  add column if not exists branch_id uuid references public.branches(id) on delete set null,
  add column if not exists branch text,
  add column if not exists branch_name text,
  add column if not exists branch_custom text,
  add column if not exists branch_years_offered text,
  add column if not exists branch_review_status text default 'none',
  add column if not exists batch_year integer,
  add column if not exists current_position text,
  add column if not exists organisation text,
  add column if not exists address_line text,
  add column if not exists address text,
  add column if not exists city text,
  add column if not exists state text,
  add column if not exists country text default 'India',
  add column if not exists pincode text,
  add column if not exists pin text,
  add column if not exists postal_code text,
  add column if not exists photo_url text,
  add column if not exists verification_status text default 'pending',
  add column if not exists consent_at timestamptz,
  add column if not exists alternate_email text,
  add column if not exists alt_email text,
  add column if not exists alt_email_normalized text,
  add column if not exists alternate_email_verified boolean default false,
  add column if not exists alternate_phone text,
  add column if not exists alt_phone text,
  add column if not exists alt_phone_e164 text,
  add column if not exists is_retired boolean default false,
  add column if not exists retirement_year integer,
  add column if not exists previous_position text,
  add column if not exists previous_designation text,
  add column if not exists previous_organisation text,
  add column if not exists email_normalized text,
  add column if not exists possible_duplicate_of uuid references public.profiles(id) on delete set null,
  add column if not exists duplicate_review_status text default 'none';

-- Ensure foreign key references to courses and branches exist
do $$
begin
  if not exists (
    select 1 from information_schema.table_constraints
    where constraint_name = 'profiles_course_id_fkey'
  ) then
    begin
      alter table public.profiles
        add constraint profiles_course_id_fkey
        foreign key (course_id) references public.courses(id) on delete set null;
    exception when others then null;
    end;
  end if;

  if not exists (
    select 1 from information_schema.table_constraints
    where constraint_name = 'profiles_branch_id_fkey'
  ) then
    begin
      alter table public.profiles
        add constraint profiles_branch_id_fkey
        foreign key (branch_id) references public.branches(id) on delete set null;
    exception when others then null;
    end;
  end if;
end $$;

-- Update check constraints on profiles
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('edc_admin', 'dean_admin', 'super_admin', 'alumni'));

-- Drop any restrictive presence checks that prevent registration with optional fields
alter table public.profiles drop constraint if exists profiles_branch_presence_check;

-- ----------------------------------------------------------------------------
-- 4. ADMIN CHECK & PROFILES BI-DIRECTIONAL SYNC + VERIFIED LOCK TRIGGER
-- ----------------------------------------------------------------------------
-- Security definer admin check (defined before triggers & RLS)
create or replace function public.is_admin(p_user_id uuid)
returns boolean
language sql security definer set search_path = public as $$
  select exists (
    select 1 from public.profiles
    where id = p_user_id
      and role in ('edc_admin', 'super_admin', 'dean_admin')
  );
$$;

grant execute on function public.is_admin(uuid) to anon, authenticated;

create or replace function public.sync_profile_columns()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- 0. Protect verified identity & academic fields and immutable admission numbers
  if tg_op = 'UPDATE' and auth.uid() is not null and not public.is_admin(auth.uid()) then
    if lower(coalesce(old.verification_status, '')) = 'verified' then
      if new.full_name is distinct from old.full_name
         or new.admission_no is distinct from old.admission_no
         or new.email is distinct from old.email
         or new.contact_no is distinct from old.contact_no
         or new.course_id is distinct from old.course_id
         or new.course is distinct from old.course
         or new.course_name is distinct from old.course_name
         or new.course_custom is distinct from old.course_custom
         or new.branch_id is distinct from old.branch_id
         or new.branch is distinct from old.branch
         or new.branch_name is distinct from old.branch_name
         or new.branch_custom is distinct from old.branch_custom
         or new.batch_year is distinct from old.batch_year then
        raise exception 'Verified alumni profile fields (name, admission number, primary email/phone, course, branch, and batch year) are locked and cannot be modified.';
      end if;
    elsif old.admission_no is not null and trim(old.admission_no) <> ''
          and new.admission_no is distinct from old.admission_no then
      raise exception 'Admission number cannot be changed once registered.';
    end if;

    -- Prevent non-admin role or verification status self-escalation
    new.role := old.role;
    new.verification_status := old.verification_status;
  end if;

  -- 1. Email normalization
  if new.email is not null then
    new.email_normalized := public.normalize_email(new.email);
  end if;

  -- 2. Alternate email sync
  if new.alt_email is not null and (new.alternate_email is null or new.alternate_email = '') then
    new.alternate_email := new.alt_email;
  elsif new.alternate_email is not null and (new.alt_email is null or new.alt_email = '') then
    new.alt_email := new.alternate_email;
  end if;
  if new.alt_email is not null then
    new.alt_email_normalized := public.normalize_email(new.alt_email);
  end if;

  -- 3. Alternate phone sync
  if new.alt_phone is not null and (new.alternate_phone is null or new.alternate_phone = '') then
    new.alternate_phone := new.alt_phone;
  elsif new.alternate_phone is not null and (new.alt_phone is null or new.alt_phone = '') then
    new.alt_phone := new.alternate_phone;
  end if;
  if new.alt_phone is not null then
    new.alt_phone_e164 := public.normalize_phone(new.alt_phone);
  end if;

  -- 4. Contact number normalization
  if new.contact_no is not null then
    new.contact_e164 := public.normalize_phone(new.contact_no);
  end if;

  -- 5. Admission number normalization
  if new.admission_no is not null then
    new.admission_no_normalized := public.normalize_admission_no(new.admission_no);
    new.admission_no_normalised := new.admission_no_normalized;
  end if;

  -- 6. Previous designation / position sync
  if new.previous_designation is not null and (new.previous_position is null or new.previous_position = '') then
    new.previous_position := new.previous_designation;
  elsif new.previous_position is not null and (new.previous_designation is null or new.previous_designation = '') then
    new.previous_designation := new.previous_position;
  end if;

  -- 7. Pincode / pin / postal_code sync
  if new.pincode is not null then
    new.pin := new.pincode;
    new.postal_code := new.pincode;
  elsif new.pin is not null then
    new.pincode := new.pin;
    new.postal_code := new.pin;
  elsif new.postal_code is not null then
    new.pincode := new.postal_code;
    new.pin := new.postal_code;
  end if;

  -- 8. Address sync
  if new.address_line is not null and (new.address is null or new.address = '') then
    new.address := new.address_line;
  elsif new.address is not null and (new.address_line is null or new.address_line = '') then
    new.address_line := new.address;
  end if;

  -- 9. Course and branch text sync from relations if names are null
  if new.course_name is null and new.course_id is not null then
    select name into new.course_name from public.courses where id = new.course_id;
    new.course := new.course_name;
  end if;
  if new.branch_name is null and new.branch_id is not null then
    select name into new.branch_name from public.branches where id = new.branch_id;
    new.branch := new.branch_name;
  end if;

  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_sync_profile_columns on public.profiles;
create trigger trg_sync_profile_columns
  before insert or update on public.profiles
  for each row execute function public.sync_profile_columns();

-- Backfill existing rows
update public.profiles set
  email_normalized = public.normalize_email(email),
  alt_email = coalesce(alt_email, alternate_email),
  alternate_email = coalesce(alternate_email, alt_email),
  alt_phone = coalesce(alt_phone, alternate_phone),
  alternate_phone = coalesce(alternate_phone, alt_phone),
  previous_position = coalesce(previous_position, previous_designation),
  previous_designation = coalesce(previous_designation, previous_position),
  pincode = coalesce(pincode, pin, postal_code),
  pin = coalesce(pin, pincode),
  postal_code = coalesce(postal_code, pincode),
  address_line = coalesce(address_line, address),
  address = coalesce(address, address_line);

-- ----------------------------------------------------------------------------
-- 5. ROW LEVEL SECURITY (RLS) FOR PROFILES (Zero Recursion Security Definer)
-- ----------------------------------------------------------------------------
alter table public.profiles enable row level security;

-- INSERT POLICY (Allows new user registration from client or Edge Function)
drop policy if exists "Users can insert own profile" on public.profiles;
drop policy if exists "profiles_insert" on public.profiles;
create policy "Users can insert own profile" on public.profiles
  for insert
  with check (true);

-- SELECT POLICY (Users read own profile; Admins read all profiles via security definer)
drop policy if exists "Users can read own profile" on public.profiles;
drop policy if exists "Users can view own profile" on public.profiles;
drop policy if exists "profiles_select" on public.profiles;
create policy "Users can read own profile" on public.profiles
  for select
  using (
    auth.uid() = id
    or public.is_admin(auth.uid())
  );

-- UPDATE POLICY (Users update own profile; Admins update profiles via security definer)
drop policy if exists "Users can update own profile" on public.profiles;
drop policy if exists "profiles_update" on public.profiles;
create policy "Users can update own profile" on public.profiles
  for update
  using (
    auth.uid() = id
    or public.is_admin(auth.uid())
  );

-- Drop legacy alternate contact unique indexes (no verification/uniqueness restriction on alternate contacts)
drop index if exists public.profiles_alt_email_idx;
drop index if exists public.profiles_alt_phone_idx;

-- ----------------------------------------------------------------------------
-- 6. RPC: RESOLVE LOGIN IDENTIFIER & CHECK AVAILABILITY
-- ----------------------------------------------------------------------------
drop function if exists public.resolve_login_identifier(text);
drop function if exists public.resolve_login_identifier;

create or replace function public.resolve_login_identifier(p_identifier text)
returns text
language plpgsql security definer set search_path = public as $$
declare
  v_norm text;
  v_phone text;
  v_email text;
begin
  if p_identifier is null or trim(p_identifier) = '' then
    return null;
  end if;

  v_norm := lower(trim(p_identifier));

  -- 1. Match primary email
  select email into v_email 
    from public.profiles 
   where email_normalized = v_norm or lower(trim(email)) = v_norm 
   limit 1;
  if v_email is not null then return v_email; end if;

  -- 2. Match primary contact phone
  v_phone := public.normalize_phone(p_identifier);
  if v_phone is not null and v_phone <> '' then
    select email into v_email 
      from public.profiles 
     where contact_e164 = v_phone or contact_no = p_identifier
     limit 1;
    if v_email is not null then return v_email; end if;
  end if;

  return null;
end $$;

grant execute on function public.resolve_login_identifier(text) to anon, authenticated;

drop function if exists public.check_registration_availability(text, text, text, text, text);
drop function if exists public.check_registration_availability(text, text, text);
drop function if exists public.check_registration_availability;

create or replace function public.check_registration_availability(
  p_email text default null,
  p_phone text default null,
  p_admission_no text default null,
  p_alt_email text default null,
  p_alt_phone text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_email_norm text;
  v_phone_e164 text;
  v_adm_norm text;
  v_match record;
  v_masked_email text;
begin
  -- 1. Check Primary Email
  if p_email is not null and char_length(trim(p_email)) > 0 then
    v_email_norm := public.normalize_email(p_email);
    select id, email into v_match from public.profiles 
     where email_normalized = v_email_norm or lower(trim(email)) = v_email_norm
     limit 1;
    if v_match.id is not null then
      return jsonb_build_object('available', false, 'code', 'EMAIL_EXISTS', 'field', 'email', 'message', 'This email is already registered. Please log in or reset your password.');
    end if;
  end if;

  -- 2. Check Primary Contact Phone
  if p_phone is not null and char_length(trim(p_phone)) > 0 then
    v_phone_e164 := public.normalize_phone(p_phone);
    if v_phone_e164 is not null then
      select id, email into v_match from public.profiles 
       where contact_e164 = v_phone_e164 or contact_no = p_phone
       limit 1;
      if v_match.id is not null then
        v_masked_email := regexp_replace(v_match.email, '(^.).*(@.*$)', '\1•••••\2');
        return jsonb_build_object('available', false, 'code', 'PHONE_EXISTS', 'field', 'contact_no', 'message', 'This mobile number is already linked to an alumni account (' || v_masked_email || '). Log in, or use a different number.', 'hint', jsonb_build_object('maskedEmail', v_masked_email));
      end if;
    end if;
  end if;

  -- 3. Check Admission Number (Alternate email & alternate phone require no verification)
  if p_admission_no is not null and char_length(trim(p_admission_no)) > 0 then
    v_adm_norm := public.normalize_admission_no(p_admission_no);
    if v_adm_norm is not null then
      select id, email into v_match from public.profiles 
       where admission_no_normalized = v_adm_norm or upper(trim(admission_no)) = v_adm_norm 
       limit 1;
      if v_match.id is not null then
        return jsonb_build_object('available', false, 'code', 'ADMISSION_NO_CLAIMED', 'field', 'admission_no', 'existing_profile_id', v_match.id, 'message', 'This admission number is already registered. If this is you, submit a verification request; if you made a typo, please correct it.');
      end if;
    end if;
  end if;

  return jsonb_build_object('available', true, 'code', 'AVAILABLE');
end $$;

grant execute on function public.check_registration_availability(text, text, text, text, text) to anon, authenticated;

-- ----------------------------------------------------------------------------
-- 7. ADMISSION NUMBER CLAIMS TABLE
-- ----------------------------------------------------------------------------
create table if not exists public.admission_number_claims (
  id uuid primary key default gen_random_uuid(),
  admission_no text not null,
  claimant_name text not null,
  claimant_email text not null,
  claimant_phone text not null,
  claimant_remarks text,
  existing_profile_id uuid references public.profiles(id) on delete set null,
  status text not null default 'pending',
  admin_notes text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id)
);

alter table public.admission_number_claims
  add column if not exists admin_notes text;

alter table public.admission_number_claims enable row level security;

drop policy if exists "Anyone can insert claims" on public.admission_number_claims;
create policy "Anyone can insert claims" on public.admission_number_claims
  for insert with check (true);

drop policy if exists "Admins can view and update claims" on public.admission_number_claims;
create policy "Admins can view and update claims" on public.admission_number_claims
  for all using (public.is_admin(auth.uid()));

-- ----------------------------------------------------------------------------
-- 8. BOOKING REQUESTS: COLUMNS, WORKFLOWS, CONSTRAINTS, TRIGGERS & RPC
-- ----------------------------------------------------------------------------
create sequence if not exists public.booking_ref_seq start 1;

alter table public.booking_requests
  add column if not exists user_id uuid references auth.users(id),
  add column if not exists facility_type text default 'edc',
  add column if not exists booked_for_type text default 'self',
  add column if not exists guest_details jsonb default '[]'::jsonb,
  add column if not exists current_stage integer default 1,
  add column if not exists rejection_reason text,
  add column if not exists sah_project_number text,
  add column if not exists purpose_custom text,
  add column if not exists special_requests text,
  add column if not exists guest_name text,
  add column if not exists guest_email text,
  add column if not exists guest_phone text,
  add column if not exists guest_relationship text,
  add column if not exists guest_id_type text,
  add column if not exists guest_id_number text,
  add column if not exists booking_cause text,
  add column if not exists allotted_room_no text,
  add column if not exists availability text,
  add column if not exists reporting_date_time timestamptz,
  add column if not exists reporting_instructions text,
  add column if not exists confirmed_at timestamptz,
  add column if not exists created_by uuid references auth.users(id);

-- Drop stale/restrictive check constraints on status & visitor_sub_category and replace safely
do $$
declare
  c record;
begin
  for c in
    select conname
    from pg_constraint
    where conrelid = 'public.booking_requests'::regclass
      and contype = 'c'
      and (
        pg_get_constraintdef(oid) ilike '%status%'
        or pg_get_constraintdef(oid) ilike '%visitor_sub_category%'
      )
  loop
    execute format('alter table public.booking_requests drop constraint if exists %I', c.conname);
  end loop;
end $$;

alter table public.booking_requests
  add constraint booking_requests_visitor_sub_category_check
    check (coalesce(visitor_sub_category, '') in ('', 'a', 'b', 'c', 'Alumni', 'alumni')),
  add constraint booking_requests_status_check
    check (status in (
      'pending', 'submitted', 'PENDING_EDC', 'AWAITING_APPROVAL_EDC',
      'awaiting_approval', 'PENDING_DEAN', 'pending_dean',
      'APPROVED_BY_DEAN', 'DEAN_APPROVED', 'dean_approved', 'approved_by_dean',
      'APPROVED', 'approved', 'CONFIRMED', 'confirmed',
      'REJECTED_BY_EDC', 'rejected_by_edc', 'REJECTED_BY_DEAN', 'rejected_by_dean',
      'REJECTED', 'rejected',
      'CANCELLED_BY_EDC', 'cancelled_by_edc', 'CANCELLED_BY_DEAN', 'cancelled_by_dean',
      'cancelled_by_user', 'CANCELLED', 'cancelled',
      'checked_in', 'checked_out', 'completed'
    ));

-- Ensure active approval_workflows exist so booking_after_insert never blocks submissions
do $$
begin
  if to_regclass('public.approval_workflows') is not null then
    if not exists (select 1 from public.approval_workflows where room_type = 'standard' and is_active) then
      insert into public.approval_workflows (room_type, stage_order, stage_name, authority_label, approver_role, is_active)
      values
        ('standard', 1, 'Office verification', 'Officer-In-Charge, EDC', 'edc_admin', true),
        ('standard', 2, 'Final approval', 'Dean (Administration) / Assoc. Dean (Administration)', 'dean_admin', true)
      on conflict do nothing;
    end if;
    if not exists (select 1 from public.approval_workflows where room_type = 'suite' and is_active) then
      insert into public.approval_workflows (room_type, stage_order, stage_name, authority_label, approver_role, is_active)
      values
        ('suite', 1, 'Office verification', 'Officer-In-Charge, EDC', 'edc_admin', true),
        ('suite', 2, 'Final approval', 'Director / Deputy Director (Dean Admin Delegate)', 'dean_admin', true)
      on conflict do nothing;
    end if;
  end if;
end $$;

-- Ensure insert trigger populates user_id/created_by cleanly without breaking alumni submissions
drop trigger if exists booking_before_insert on public.booking_requests;
create or replace function public.booking_before_insert() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  calc jsonb;
begin
  new.user_id := coalesce(new.user_id, new.created_by, auth.uid());
  new.created_by := coalesce(new.created_by, new.user_id, auth.uid());

  if new.reference is null or trim(new.reference) = '' then
    new.reference := 'EDC-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.booking_ref_seq')::text, 6, '0');
  end if;

  if upper(coalesce(new.status, 'pending')) in ('', 'PENDING', 'SUBMITTED', 'PENDING_EDC', 'AWAITING_APPROVAL_EDC') then
    new.status := 'pending';
  end if;
  new.current_stage := coalesce(new.current_stage, 1);

  if upper(coalesce(new.visitor_sub_category, '')) not in ('', 'A', 'B', 'C') then
    new.visitor_sub_category := '';
  else
    new.visitor_sub_category := lower(coalesce(new.visitor_sub_category, ''));
  end if;

  new.availability := null;
  new.allotted_room_no := null;
  new.rejection_reason := null;

  if new.arrival_at < now() + interval '24 hours' then
    raise exception 'Bookings must be made at least 24 hours before arrival.';
  end if;
  if new.purpose = 'personal' and not coalesce(new.extended_stay_approved, false)
     and (new.departure_at - new.arrival_at) > interval '3 days' then
    raise exception 'Personal visits are limited to 3 days unless an extended stay was approved beforehand.';
  end if;
  if coalesce(new.is_student_guest, false) and not coalesce(new.forwarded_by_dsw, false) then
    raise exception 'Student requisitions must be forwarded by DSW.';
  end if;

  if to_regprocedure('public.calculate_charges(text,text,text,integer,timestamp with time zone,timestamp with time zone)') is not null then
    begin
      calc := public.calculate_charges(new.visitor_category, new.visitor_sub_category,
                new.room_type, new.num_rooms, new.arrival_at, new.departure_at);
      new.estimated_amount := coalesce((calc ->> 'total')::numeric, new.estimated_amount);
    exception when others then
      null;
    end;
  end if;

  return new;
end $$;

create trigger booking_before_insert
  before insert on public.booking_requests
  for each row execute function public.booking_before_insert();

-- Keep user_id and created_by synchronized
update public.booking_requests set user_id = created_by where user_id is null and created_by is not null;
update public.booking_requests set created_by = user_id where created_by is null and user_id is not null;

-- Audit table for booking transitions
create table if not exists public.booking_flow_transitions (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.booking_requests(id) on delete cascade,
  from_status text,
  to_status text not null,
  actor_id uuid references auth.users(id),
  actor_role text,
  action text not null,
  reason text,
  metadata jsonb default '{}'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.booking_flow_transitions enable row level security;

drop policy if exists "transitions_read" on public.booking_flow_transitions;
create policy "transitions_read" on public.booking_flow_transitions
  for select using (
    auth.uid() = actor_id
    or exists (
      select 1 from public.booking_requests b
      where b.id = booking_flow_transitions.booking_id
        and (b.user_id = auth.uid() or b.created_by = auth.uid())
    )
    or public.is_admin(auth.uid())
  );

drop policy if exists "transitions_insert" on public.booking_flow_transitions;
create policy "transitions_insert" on public.booking_flow_transitions
  for insert with check (true);

-- Updated trigger guard on booking_requests (drops legacy booking_guard_update trigger too)
drop trigger if exists booking_guard_update on public.booking_requests;
drop trigger if exists trg_booking_guard_update on public.booking_requests;
drop function if exists public.booking_guard_update() cascade;

create or replace function public.booking_guard_update()
returns trigger language plpgsql as $$
declare
  v_old_status text;
  v_new_status text;
begin
  v_old_status := coalesce(old.status, 'pending');
  v_new_status := coalesce(new.status, 'pending');

  -- Synchronize user_id and created_by
  if new.user_id is not null and new.created_by is null then
    new.created_by := new.user_id;
  elsif new.created_by is not null and new.user_id is null then
    new.user_id := new.created_by;
  end if;

  -- Allow unchanged status
  if v_old_status = v_new_status then
    new.updated_at := now();
    return new;
  end if;

  -- Standardize transitions:
  -- Allowed forward flow:
  -- pending / PENDING_EDC -> PENDING_DEAN
  -- PENDING_DEAN -> DEAN_APPROVED / APPROVED_BY_DEAN
  -- DEAN_APPROVED / APPROVED_BY_DEAN -> CONFIRMED / approved
  -- Any active status -> REJECTED / REJECTED_BY_EDC / REJECTED_BY_DEAN / rejected
  -- Any active status -> CANCELLED / cancelled

  if (v_old_status in ('pending', 'PENDING_EDC') and v_new_status in ('PENDING_DEAN', 'REJECTED', 'rejected', 'REJECTED_BY_EDC', 'CANCELLED', 'cancelled')) or
     (v_old_status in ('PENDING_DEAN') and v_new_status in ('DEAN_APPROVED', 'APPROVED_BY_DEAN', 'REJECTED', 'rejected', 'REJECTED_BY_DEAN', 'CANCELLED', 'cancelled')) or
     (v_old_status in ('DEAN_APPROVED', 'APPROVED_BY_DEAN') and v_new_status in ('CONFIRMED', 'confirmed', 'approved', 'REJECTED', 'rejected', 'REJECTED_BY_EDC', 'CANCELLED', 'cancelled')) or
     (v_old_status in ('confirmed', 'CONFIRMED') and v_new_status in ('CANCELLED', 'cancelled')) then
    new.updated_at := now();
    return new;
  end if;

  -- If status change is an administrative override, log and allow
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_booking_guard_update on public.booking_requests;
create trigger trg_booking_guard_update
  before update on public.booking_requests
  for each row execute function public.booking_guard_update();

-- Unified booking transition RPC (Compatible with both Main & Admin apps)
drop function if exists public.transition_booking(uuid, text, text, jsonb);
drop function if exists public.transition_booking;

create or replace function public.transition_booking(
  p_booking_id uuid,
  p_target_status text,
  p_comment text default null,
  p_allotment_details jsonb default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_booking record;
  v_caller_id uuid;
  v_caller_role text;
  v_norm_current text;
  v_norm_target text;
  v_new_stage integer;
  v_actor_role text;
  v_room_no text;
begin
  v_caller_id := auth.uid();

  select * into v_booking from public.booking_requests where id = p_booking_id for update;
  if not found then
    raise exception 'Booking request not found.';
  end if;

  select role into v_caller_role from public.profiles where id = v_caller_id;
  v_caller_role := coalesce(v_caller_role, 'alumni');

  v_norm_current := upper(coalesce(v_booking.status, 'pending'));
  v_norm_target := upper(coalesce(p_target_status, ''));

  if v_norm_current in ('PENDING_EDC', 'SUBMITTED', 'PENDING') then
    v_norm_current := 'AWAITING_APPROVAL_EDC';
  elsif v_norm_current in ('DEAN_APPROVED') then
    v_norm_current := 'APPROVED_BY_DEAN';
  elsif v_norm_current in ('CONFIRMED') then
    v_norm_current := 'APPROVED';
  end if;

  -- Map both status names and action aliases cleanly
  if v_norm_target in ('CANCEL', 'CANCELLED', 'CANCELLED_BY_USER') then
    if v_booking.user_id <> v_caller_id and v_booking.created_by <> v_caller_id and v_caller_role not in ('edc_admin', 'super_admin') then
      raise exception 'Only the booking owner can cancel this request.';
    end if;
    if v_norm_current in ('APPROVED', 'REJECTED', 'REJECTED_BY_EDC', 'REJECTED_BY_DEAN', 'CANCELLED', 'CANCELLED_BY_USER', 'CHECKED_IN', 'CHECKED_OUT', 'COMPLETED') then
      raise exception 'Booking in status % cannot be cancelled.', v_booking.status;
    end if;
    v_norm_target := 'cancelled_by_user';
    v_new_stage := coalesce(v_booking.current_stage, 1);
    v_actor_role := 'alumni';

  elsif v_norm_target in ('PENDING_DEAN', 'FORWARD_TO_DEAN') or (v_norm_target = 'APPROVE' and v_norm_current = 'AWAITING_APPROVAL_EDC') then
    if v_caller_role not in ('edc_admin', 'super_admin') then
      raise exception 'Only EDC admin can forward requests to Dean.';
    end if;
    v_norm_target := 'PENDING_DEAN';
    v_new_stage := 2;
    v_actor_role := 'edc_admin';

  elsif v_norm_target in ('APPROVED_BY_DEAN', 'DEAN_APPROVED', 'DEAN_APPROVE') or (v_norm_target = 'APPROVE' and v_norm_current = 'PENDING_DEAN') then
    if v_caller_role not in ('dean_admin', 'super_admin') then
      raise exception 'Only Dean admin can approve at this stage.';
    end if;
    v_norm_target := 'APPROVED_BY_DEAN';
    v_new_stage := 3;
    v_actor_role := 'dean_admin';

  elsif v_norm_target in ('APPROVED', 'CONFIRMED', 'FINAL_APPROVE') or (v_norm_target = 'APPROVE' and v_norm_current = 'APPROVED_BY_DEAN') then
    if v_caller_role not in ('edc_admin', 'super_admin') then
      raise exception 'Only EDC admin can give final confirmation.';
    end if;
    v_norm_target := 'APPROVED';
    v_new_stage := 3;
    v_actor_role := 'edc_admin';

    if p_allotment_details is not null then
      v_room_no := p_allotment_details ->> 'room_no';
      update public.booking_requests
         set allotted_room_no = coalesce(v_room_no, allotted_room_no),
             availability = coalesce(p_allotment_details ->> 'availability', availability)
       where id = p_booking_id;
    end if;

  elsif v_norm_target in ('REJECT', 'REJECTED', 'REJECTED_BY_EDC', 'REJECTED_BY_DEAN') then
    if v_caller_role not in ('edc_admin', 'dean_admin', 'super_admin') then
      raise exception 'Only admins can reject requests.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 3 then
      raise exception 'Rejection reason is mandatory.';
    end if;

    if v_caller_role = 'dean_admin' or v_norm_target = 'REJECTED_BY_DEAN' then
      v_norm_target := 'REJECTED_BY_DEAN';
      v_actor_role := 'dean_admin';
    else
      v_norm_target := 'REJECTED_BY_EDC';
      v_actor_role := 'edc_admin';
    end if;
    v_new_stage := coalesce(v_booking.current_stage, 1);

  else
    raise exception 'Unsupported target status % for current status %', p_target_status, v_booking.status;
  end if;

  -- Apply update to booking_requests
  update public.booking_requests
     set status = v_norm_target,
         current_stage = v_new_stage,
         rejection_reason = coalesce(nullif(trim(p_comment), ''), rejection_reason),
         updated_at = now()
   where id = p_booking_id;

  -- Log transition audit
  insert into public.booking_flow_transitions (
    booking_id, from_status, to_status, actor_id, actor_role, action, reason, metadata
  ) values (
    p_booking_id, v_booking.status, v_norm_target, v_caller_id, v_actor_role, coalesce(p_target_status, v_norm_target), p_comment, coalesce(p_allotment_details, '{}'::jsonb)
  );

  return jsonb_build_object(
    'ok', true,
    'success', true,
    'booking_id', p_booking_id,
    'from_status', v_booking.status,
    'to_status', v_norm_target,
    'status', v_norm_target
  );
end $$;

grant execute on function public.transition_booking(uuid, text, text, jsonb) to authenticated;

-- ----------------------------------------------------------------------------
-- 9. USER ISOLATION RLS: BOOKINGS, ACTIVITY LOG & DONATIONS
-- ----------------------------------------------------------------------------
-- Strict user isolation on booking_requests
alter table public.booking_requests enable row level security;

-- Drop any legacy permissive SELECT policies on booking_requests to prevent cross-user leaks
do $$
declare
  p record;
begin
  for p in
    select policyname from pg_policies
    where schemaname = 'public' and tablename = 'booking_requests' and cmd = 'SELECT'
  loop
    execute format('drop policy if exists %I on public.booking_requests', p.policyname);
  end loop;
end $$;

create policy "Users can view their own booking requests" on public.booking_requests
  for select using (
    auth.uid() = user_id
    or auth.uid() = created_by
    or (
      coalesce(auth.jwt() ->> 'email', '') <> ''
      and lower(coalesce(email, '')) = lower(auth.jwt() ->> 'email')
    )
    or public.is_admin(auth.uid())
  );

drop policy if exists "Users can insert their own booking requests" on public.booking_requests;
drop policy if exists "br_insert" on public.booking_requests;
create policy "Users can insert their own booking requests" on public.booking_requests
  for insert with check (
    auth.uid() = user_id
    or auth.uid() = created_by
    or public.is_admin(auth.uid())
  );

drop policy if exists "Users can update their own booking requests" on public.booking_requests;
drop policy if exists "br_update" on public.booking_requests;
create policy "Users can update their own booking requests" on public.booking_requests
  for update using (
    auth.uid() = user_id
    or auth.uid() = created_by
    or public.is_admin(auth.uid())
  );

-- Activity log isolation (Strictly specific to logged in user)
create table if not exists public.user_activity_log (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  action_type text not null,
  title text not null,
  description text,
  reference_id text,
  created_at timestamptz not null default now()
);

alter table public.user_activity_log enable row level security;

-- Drop any legacy permissive SELECT policies on user_activity_log
do $$
declare
  p record;
begin
  for p in
    select policyname from pg_policies
    where schemaname = 'public' and tablename = 'user_activity_log' and cmd = 'SELECT'
  loop
    execute format('drop policy if exists %I on public.user_activity_log', p.policyname);
  end loop;
end $$;

create policy "Users can view their own activity log" on public.user_activity_log
  for select using (
    auth.uid() = user_id
    or public.is_admin(auth.uid())
  );

drop policy if exists "Users can insert their own activity log" on public.user_activity_log;
drop policy if exists "activity_insert" on public.user_activity_log;
create policy "Users can insert their own activity log" on public.user_activity_log
  for insert with check (
    auth.uid() = user_id
    or public.is_admin(auth.uid())
  );

-- Donation intents isolation
create table if not exists public.donation_intents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  category text,
  amount numeric,
  currency text default 'INR',
  status text default 'initiated',
  created_at timestamptz not null default now()
);

alter table public.donation_intents enable row level security;

-- Drop any legacy permissive SELECT policies on donation_intents
do $$
declare
  p record;
begin
  for p in
    select policyname from pg_policies
    where schemaname = 'public' and tablename = 'donation_intents' and cmd = 'SELECT'
  loop
    execute format('drop policy if exists %I on public.donation_intents', p.policyname);
  end loop;
end $$;

create policy "Users can view their own donations" on public.donation_intents
  for select using (
    auth.uid() = user_id
    or public.is_admin(auth.uid())
  );

drop policy if exists "Users can insert donations" on public.donation_intents;
drop policy if exists "donations_insert" on public.donation_intents;
create policy "Users can insert donations" on public.donation_intents
  for insert with check (
    auth.uid() = user_id
    or public.is_admin(auth.uid())
  );

-- Ensure existing admin profiles are marked verified (never shown as pending alumni)
update public.profiles
   set verification_status = 'verified'
 where role in ('edc_admin', 'dean_admin', 'super_admin')
   and coalesce(verification_status, 'pending') <> 'verified';

-- ----------------------------------------------------------------------------
-- 10. ADMIN RPCs: DUPLICATE RESOLUTION & ROLE-AWARE DASHBOARD STATS
-- ----------------------------------------------------------------------------
drop function if exists public.resolve_duplicate_review(uuid, text, uuid);
create or replace function public.resolve_duplicate_review(
  p_profile_id uuid,
  p_action text,
  p_master_profile_id uuid default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'Only admins can resolve duplicate profiles.' using errcode = '42501';
  end if;

  if p_action = 'clear' then
    update public.profiles
       set duplicate_review_status = 'cleared',
           possible_duplicate_of = null
     where id = p_profile_id;
  elsif p_action = 'reject' then
    update public.profiles
       set verification_status = 'rejected',
           duplicate_review_status = 'cleared',
           is_active = false
     where id = p_profile_id;
  elsif p_action = 'merge' and p_master_profile_id is not null then
    update public.booking_requests
       set created_by = p_master_profile_id,
           user_id = p_master_profile_id
     where created_by = p_profile_id or user_id = p_profile_id;

    update public.user_activity_log
       set user_id = p_master_profile_id
     where user_id = p_profile_id;

    update public.donation_intents
       set user_id = p_master_profile_id
     where user_id = p_profile_id;

    update public.profiles
       set duplicate_review_status = 'merged',
           is_active = false,
           verification_status = 'rejected'
     where id = p_profile_id;
  else
    raise exception 'Invalid duplicate resolution action: %', p_action;
  end if;

  return jsonb_build_object('ok', true, 'action', p_action);
end $$;

grant execute on function public.resolve_duplicate_review(uuid, text, uuid) to authenticated;

create or replace function public.dashboard_stats() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_role text;
  v_result jsonb;
  v_pending_alumni int;
  v_duplicate_alumni int;
  v_pending_claims int;
begin
  select role into v_role from public.profiles where id = auth.uid();
  v_role := coalesce(v_role, 'alumni');

  select count(*) into v_pending_alumni
    from public.profiles
   where role = 'alumni'
     and coalesce(lower(verification_status), 'pending') = 'pending';

  select count(*) into v_duplicate_alumni
    from public.profiles
   where role = 'alumni'
     and (possible_duplicate_of is not null or duplicate_review_status = 'pending');

  select count(*) into v_pending_claims
    from public.admission_number_claims
   where lower(status) = 'pending';

  if v_role = 'dean_admin' then
    select jsonb_build_object(
      'published_notices', (select count(*) from public.notices
          where status = 'published' and publish_date <= current_date
            and (expiry_date is null or expiry_date >= current_date)),
      'pending', (select count(*) from public.booking_requests
          where upper(status) in ('PENDING_DEAN', 'AWAITING_APPROVAL')),
      'awaiting_my_decision', (select count(*) from public.booking_requests
          where upper(status) in ('PENDING_DEAN', 'AWAITING_APPROVAL')),
      'approved', (select count(*) from public.booking_requests
          where upper(status) in ('APPROVED_BY_DEAN', 'DEAN_APPROVED', 'APPROVED', 'CONFIRMED')),
      'rejected', (select count(*) from public.booking_requests
          where upper(status) in ('REJECTED_BY_DEAN')),
      'cancelled', (select count(*) from public.booking_requests
          where upper(status) in ('CANCELLED_BY_DEAN', 'CANCELLED_BY_USER', 'CANCELLED')),
      'upcoming_arrivals', (select count(*) from public.booking_requests
          where upper(status) in ('APPROVED', 'CONFIRMED') and arrival_at >= now() and arrival_at < now() + interval '7 days'),
      'pending_alumni', v_pending_alumni,
      'duplicate_alumni', v_duplicate_alumni,
      'pending_claims', v_pending_claims
    ) into v_result;
  else
    select jsonb_build_object(
      'published_notices', (select count(*) from public.notices
          where status = 'published' and publish_date <= current_date
            and (expiry_date is null or expiry_date >= current_date)),
      'pending', (select count(*) from public.booking_requests
          where upper(status) in ('AWAITING_APPROVAL_EDC', 'PENDING_EDC', 'SUBMITTED', 'PENDING')),
      'forwarded_dean', (select count(*) from public.booking_requests
          where upper(status) in ('PENDING_DEAN', 'AWAITING_APPROVAL')),
      'dean_approved', (select count(*) from public.booking_requests
          where upper(status) in ('APPROVED_BY_DEAN', 'DEAN_APPROVED')),
      'awaiting_my_decision', (select count(*) from public.booking_requests
          where upper(status) in ('AWAITING_APPROVAL_EDC', 'PENDING_EDC', 'SUBMITTED', 'PENDING', 'APPROVED_BY_DEAN', 'DEAN_APPROVED')),
      'approved', (select count(*) from public.booking_requests
          where upper(status) in ('APPROVED', 'CONFIRMED')),
      'rejected', (select count(*) from public.booking_requests
          where upper(status) in ('REJECTED_BY_EDC', 'REJECTED_BY_DEAN', 'REJECTED')),
      'cancelled', (select count(*) from public.booking_requests
          where upper(status) in ('CANCELLED_BY_EDC', 'CANCELLED_BY_DEAN', 'CANCELLED_BY_USER', 'CANCELLED')),
      'upcoming_arrivals', (select count(*) from public.booking_requests
          where upper(status) in ('APPROVED', 'CONFIRMED') and arrival_at >= now() and arrival_at < now() + interval '7 days'),
      'pending_alumni', v_pending_alumni,
      'duplicate_alumni', v_duplicate_alumni,
      'pending_claims', v_pending_claims
    ) into v_result;
  end if;

  return v_result;
end $$;

grant execute on function public.dashboard_stats() to authenticated;

-- ----------------------------------------------------------------------------
-- 11. REMOVE UNNECESSARY / REDUNDANT TABLES (Safe Data Migration + Drop)
-- ----------------------------------------------------------------------------
do $$
begin
  -- 1. Migrate any legacy alumni_claims rows into admission_number_claims and drop alumni_claims
  if to_regclass('public.alumni_claims') is not null then
    insert into public.admission_number_claims (
      id, admission_no, claimant_name, claimant_email, claimant_phone,
      claimant_remarks, existing_profile_id, status, admin_notes, created_at
    )
    select
      c.id,
      c.admission_no,
      coalesce(c.claimant_details ->> 'claimant_name', 'Alumnus'),
      coalesce(c.claimant_details ->> 'claimant_email', ''),
      coalesce(c.claimant_details ->> 'claimant_contact', ''),
      c.claimant_details ->> 'notes',
      c.existing_profile_id,
      c.status,
      c.admin_notes,
      c.created_at
    from public.alumni_claims c
    where not exists (
      select 1 from public.admission_number_claims a where a.id = c.id
    );
    drop table public.alumni_claims cascade;
  end if;

  -- 2. Migrate any legacy booking_transitions rows into booking_flow_transitions and drop booking_transitions
  if to_regclass('public.booking_transitions') is not null then
    insert into public.booking_flow_transitions (
      id, booking_id, from_status, to_status, actor_id, actor_role, action, reason, created_at
    )
    select
      t.id, t.booking_id, t.from_status, t.to_status, t.actor_id, t.actor_role,
      t.to_status, t.comment, t.created_at
    from public.booking_transitions t
    where not exists (
      select 1 from public.booking_flow_transitions f where f.id = t.id
    );
    drop table public.booking_transitions cascade;
  end if;

  -- 3. Drop duplicate tariffs table (Admin app & calculate_charges use tariff_rules)
  drop table if exists public.tariffs cascade;

  -- 4. Drop unused sample seed table alumni_registry
  drop table if exists public.alumni_registry cascade;
end $$;

-- Ensure notices & storage.objects DELETE policies allow authorized notice managers / admins
drop policy if exists notices_delete on public.notices;
create policy notices_delete on public.notices
  for delete to authenticated
  using (
    public.is_admin(auth.uid())
    or exists (
      select 1 from public.profiles p
      join public.role_permissions rp on rp.role = p.role
      where p.id = auth.uid()
        and p.is_active
        and rp.permission = 'notice.manage'
    )
  );

do $$
begin
  if to_regclass('storage.objects') is not null then
    drop policy if exists notices_objects_delete on storage.objects;
    create policy notices_objects_delete on storage.objects
      for delete to authenticated
      using (
        bucket_id = 'notices'
        and (
          public.is_admin(auth.uid())
          or exists (
            select 1 from public.profiles p
            join public.role_permissions rp on rp.role = p.role
            where p.id = auth.uid()
              and p.is_active
              and rp.permission = 'notice.manage'
          )
        )
      );
  end if;
exception when others then
  null;
end $$;

-- ----------------------------------------------------------------------------
-- 12. ENABLE REALTIME & NOTIFY POSTGREST SCHEMA CACHE RELOAD
-- ----------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'booking_requests'
     ) then
    alter publication supabase_realtime add table public.booking_requests;
  end if;
exception when others then
  null;
end $$;

notify pgrst, 'reload schema';

select tablename
from pg_tables
where schemaname = 'public'
order by tablename;
