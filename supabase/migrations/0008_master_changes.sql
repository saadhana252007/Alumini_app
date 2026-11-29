-- Migration 0008_master_changes.sql
-- Master Changes: Batch Year 1930, Courses & Branches, Alternate Email/Phone,
-- Retired Alumni, Facility Choice (EDC vs SAH), 3-Stage Approval Workflow,
-- Book for Someone Else, and Custom Donation Cause.

-- 1. BATCH YEAR CONSTRAINT ON PROFILES (Item 4)
-- Passout year starts at 1930. Valid range: 1930 to current year + 1.
alter table public.profiles drop constraint if exists profiles_batch_year_check;
alter table public.profiles add constraint profiles_batch_year_check 
  check (batch_year is null or (batch_year >= 1930 and batch_year <= extract(year from now()) + 1));

-- 2. COURSES & BRANCHES CATALOG (Item 5)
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

-- RLS for Courses & Branches
alter table public.courses enable row level security;
alter table public.branches enable row level security;

drop policy if exists "courses_read_active" on public.courses;
create policy "courses_read_active" on public.courses for select using (is_active = true or auth.role() = 'authenticated');

drop policy if exists "courses_manage_admin" on public.courses;
create policy "courses_manage_admin" on public.courses for all using (
  exists (select 1 from public.profiles where id = auth.uid() and role in ('super_admin', 'edc_admin'))
);

drop policy if exists "branches_read_active" on public.branches;
create policy "branches_read_active" on public.branches for select using (is_active = true or auth.role() = 'authenticated');

drop policy if exists "branches_manage_admin" on public.branches;
create policy "branches_manage_admin" on public.branches for all using (
  exists (select 1 from public.profiles where id = auth.uid() and role in ('super_admin', 'edc_admin'))
);

-- Extend profiles for Courses & Branches (Item 5)
alter table public.profiles
  add column if not exists course_id uuid references public.courses(id) on delete set null,
  add column if not exists branch_id uuid references public.branches(id) on delete set null,
  add column if not exists course_custom text,
  add column if not exists branch_custom text,
  add column if not exists branch_years_offered text,
  add column if not exists branch_review_status text default 'none' check (branch_review_status in ('none', 'pending', 'approved', 'rejected'));

-- Ensure branch_id or branch_custom or department_id is present
alter table public.profiles drop constraint if exists profiles_branch_presence_check;
alter table public.profiles add constraint profiles_branch_presence_check
  check (branch_id is not null or branch_custom is not null or department_id is not null or role <> 'alumni');

-- Seed Courses & Branches (Editable data, institute can verify)
insert into public.courses (id, name, code, sort_order) values
  ('c1000000-0000-0000-0000-000000000001', 'B.Tech', 'BTECH', 1),
  ('c1000000-0000-0000-0000-000000000002', 'M.Tech', 'MTECH', 2),
  ('c1000000-0000-0000-0000-000000000003', 'B.Tech + M.Tech (Dual Degree)', 'DUAL', 3),
  ('c1000000-0000-0000-0000-000000000004', 'Integrated M.Tech', 'INT_MTECH', 4),
  ('c1000000-0000-0000-0000-000000000005', 'M.Sc.', 'MSC', 5),
  ('c1000000-0000-0000-0000-000000000006', 'M.Sc. Tech.', 'MSC_TECH', 6),
  ('c1000000-0000-0000-0000-000000000007', 'MBA', 'MBA', 7),
  ('c1000000-0000-0000-0000-000000000008', 'Ph.D.', 'PHD', 8),
  ('c1000000-0000-0000-0000-000000000009', 'Associateship / Diploma (Historical)', 'DIPLOMA', 9),
  ('c1000000-0000-0000-0000-000000000010', 'Other course (not listed)', 'OTHER', 10)
on conflict (code) do update set name = excluded.name, sort_order = excluded.sort_order;

-- Helper function to seed branch safely
create or replace function public.seed_branch(p_course_code text, p_name text, p_discontinued boolean default false, p_years text default null)
returns void language plpgsql as $$
declare
  v_cid uuid;
  v_norm text;
begin
  select id into v_cid from public.courses where code = p_course_code;
  if v_cid is null then return; end if;
  v_norm := lower(regexp_replace(trim(p_name), '\s+', ' ', 'g'));
  insert into public.branches (course_id, name, normalized_name, is_discontinued, years_offered_approx, source)
  values (v_cid, trim(p_name), v_norm, p_discontinued, p_years, 'official')
  on conflict (course_id, normalized_name) do update 
    set is_discontinued = excluded.is_discontinued, years_offered_approx = excluded.years_offered_approx;
end;
$$;

-- Seed Branches for B.Tech
select public.seed_branch('BTECH', 'Chemical Engineering');
select public.seed_branch('BTECH', 'Civil Engineering');
select public.seed_branch('BTECH', 'Computer Science & Engineering');
select public.seed_branch('BTECH', 'Electrical Engineering');
select public.seed_branch('BTECH', 'Electronics & Communication Engineering');
select public.seed_branch('BTECH', 'Engineering Physics');
select public.seed_branch('BTECH', 'Environmental Science & Engineering');
select public.seed_branch('BTECH', 'Mathematics & Computing');
select public.seed_branch('BTECH', 'Mechanical Engineering');
select public.seed_branch('BTECH', 'Mineral & Metallurgical Engineering');
select public.seed_branch('BTECH', 'Mining Engineering');
select public.seed_branch('BTECH', 'Mining Machinery Engineering');
select public.seed_branch('BTECH', 'Petroleum Engineering');

-- Dual Degree
select public.seed_branch('DUAL', 'Computer Science & Engineering');
select public.seed_branch('DUAL', 'Mining Engineering');
select public.seed_branch('DUAL', 'Mineral Engineering');
select public.seed_branch('DUAL', 'Petroleum Engineering');

-- Integrated M.Tech
select public.seed_branch('INT_MTECH', 'Applied Geology');
select public.seed_branch('INT_MTECH', 'Applied Geophysics');

-- M.Tech Specialisations
select public.seed_branch('MTECH', 'Computer Science & Engineering');
select public.seed_branch('MTECH', 'VLSI Design');
select public.seed_branch('MTECH', 'Power Systems');
select public.seed_branch('MTECH', 'Mining Engineering');
select public.seed_branch('MTECH', 'Mineral Engineering');
select public.seed_branch('MTECH', 'Petroleum Engineering');
select public.seed_branch('MTECH', 'Geoexploration');
select public.seed_branch('MTECH', 'Environmental Science & Engineering');
select public.seed_branch('MTECH', 'Remote Sensing & GIS');

-- M.Sc. & M.Sc. Tech.
select public.seed_branch('MSC', 'Chemistry');
select public.seed_branch('MSC', 'Mathematics & Computing');
select public.seed_branch('MSC', 'Physics');
select public.seed_branch('MSC_TECH', 'Applied Geology');
select public.seed_branch('MSC_TECH', 'Applied Geophysics');

-- MBA
select public.seed_branch('MBA', 'Business Analytics');
select public.seed_branch('MBA', 'General Management');
select public.seed_branch('MBA', 'Operations & Supply Chain');

-- Ph.D.
select public.seed_branch('PHD', 'Engineering & Technology');
select public.seed_branch('PHD', 'Basic & Applied Sciences');
select public.seed_branch('PHD', 'Management & Humanities');

-- Historical Diploma / Discontinued
select public.seed_branch('DIPLOMA', 'Associateship in Mining (AISM Mining)', true, '1926-1960');
select public.seed_branch('DIPLOMA', 'Associateship in Geology (AISM Geology)', true, '1926-1960');
select public.seed_branch('DIPLOMA', 'Associateship in Geophysics', true, '1926-1960');
select public.seed_branch('DIPLOMA', 'Fuel Technology', true, '1950-1980');
select public.seed_branch('DIPLOMA', 'Metallurgy', true, '1950-1985');
select public.seed_branch('BTECH', 'Fuel Engineering (Discontinued)', true, '1970-2005');

drop function public.seed_branch(text, text, boolean, text);

-- 3. ALTERNATE EMAIL AND PHONE (Item 6)
alter table public.profiles
  add column if not exists alt_email text,
  add column if not exists alt_email_normalized text,
  add column if not exists alt_phone_e164 text,
  add column if not exists alt_email_verified boolean default false;

-- Update trigger for alternate normalization
create or replace function public.trg_profiles_normalize_identity() returns trigger
language plpgsql as $$
begin
  new.email_normalized := public.normalize_email(new.email);
  new.contact_e164 := public.normalize_phone(new.contact_no);
  new.admission_no_normalized := public.normalize_admission_no(new.admission_no);
  new.alt_email_normalized := public.normalize_email(new.alt_email);
  new.alt_phone_e164 := public.normalize_phone(new.alt_phone_e164);
  return new;
end $$;

create unique index if not exists profiles_alt_email_idx
  on public.profiles (alt_email_normalized)
  where alt_email_normalized is not null;

create unique index if not exists profiles_alt_phone_idx
  on public.profiles (alt_phone_e164)
  where alt_phone_e164 is not null;

-- SERVER-SIDE IDENTIFIER TO PRIMARY EMAIL RESOLUTION (Item 2 & 6)
-- Resolves Email, Mobile Number, or Verified Alternate Email to the primary Supabase Auth email.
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

  -- 2. Match verified alternate email
  select email into v_email 
    from public.profiles 
   where (alt_email_normalized = v_norm or lower(trim(alt_email)) = v_norm)
     and alt_email_verified = true
   limit 1;
  if v_email is not null then return v_email; end if;

  -- 3. Match contact number or alternate phone
  v_phone := public.normalize_phone(p_identifier);
  if v_phone is not null and v_phone <> '' then
    select email into v_email 
      from public.profiles 
     where contact_e164 = v_phone or contact_no = p_identifier or alt_phone_e164 = v_phone
     limit 1;
    if v_email is not null then return v_email; end if;
  end if;

  return null;
end $$;

grant execute on function public.resolve_login_identifier(text) to anon, authenticated;

-- Update availability check to verify alternate email and phone collisions (Item 6)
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
  v_alt_email_norm text;
  v_alt_phone_e164 text;
  v_match record;
  v_masked_email text;
begin
  -- 1. Check Primary Email
  if p_email is not null and char_length(trim(p_email)) > 0 then
    v_email_norm := public.normalize_email(p_email);
    select id, email into v_match from public.profiles 
     where email_normalized = v_email_norm or lower(trim(email)) = v_email_norm or alt_email_normalized = v_email_norm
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
       where contact_e164 = v_phone_e164 or contact_no = p_phone or alt_phone_e164 = v_phone_e164
       limit 1;
      if v_match.id is not null then
        v_masked_email := regexp_replace(v_match.email, '(^.).*(@.*$)', '\1•••••\2');
        return jsonb_build_object('available', false, 'code', 'PHONE_EXISTS', 'field', 'contact_no', 'message', 'This mobile number is already linked to an alumni account (' || v_masked_email || '). Log in, or use a different number.', 'hint', jsonb_build_object('maskedEmail', v_masked_email));
      end if;
    end if;
  end if;

  -- 3. Check Alternate Email
  if p_alt_email is not null and char_length(trim(p_alt_email)) > 0 then
    v_alt_email_norm := public.normalize_email(p_alt_email);
    select id, email into v_match from public.profiles 
     where email_normalized = v_alt_email_norm or alt_email_normalized = v_alt_email_norm
     limit 1;
    if v_match.id is not null then
      return jsonb_build_object('available', false, 'code', 'ALT_EMAIL_EXISTS', 'field', 'alt_email', 'message', 'This alternate email is already linked to an account.');
    end if;
  end if;

  -- 4. Check Alternate Phone
  if p_alt_phone is not null and char_length(trim(p_alt_phone)) > 0 then
    v_alt_phone_e164 := public.normalize_phone(p_alt_phone);
    if v_alt_phone_e164 is not null then
      select id, email into v_match from public.profiles 
       where contact_e164 = v_alt_phone_e164 or alt_phone_e164 = v_alt_phone_e164
       limit 1;
      if v_match.id is not null then
        return jsonb_build_object('available', false, 'code', 'ALT_PHONE_EXISTS', 'field', 'alt_phone', 'message', 'This alternate phone is already linked to an account.');
      end if;
    end if;
  end if;

  -- 5. Check Admission Number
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

-- 4. RETIRED ALUMNI (Item 7)
alter table public.profiles
  add column if not exists is_retired boolean default false,
  add column if not exists retirement_year integer check (retirement_year is null or (retirement_year >= 1950 and retirement_year <= extract(year from now())));

-- 5. BOOKING EXTENSIONS: Facility, Guest Booking, 3-Stage Approval (Items 8 & 9)
alter table public.booking_requests
  add column if not exists facility_type text default 'edc' check (facility_type in ('edc', 'senior_academic_hostel')),
  add column if not exists booked_for_type text default 'self' check (booked_for_type in ('self', 'other')),
  add column if not exists guest_name text,
  add column if not exists guest_email text,
  add column if not exists guest_phone text,
  add column if not exists guest_relationship text,
  add column if not exists booking_cause text,
  add column if not exists guest_id_type text,
  add column if not exists guest_id_number text,
  add column if not exists guest_org text,
  add column if not exists guest_count_adults integer default 1,
  add column if not exists guest_count_children integer default 0,
  add column if not exists confirmation_pdf_path text,
  add column if not exists confirmed_at timestamptz,
  add column if not exists reporting_date_time text,
  add column if not exists reporting_instructions text;

-- Update status constraint on booking_requests
alter table public.booking_requests drop constraint if exists booking_requests_status_check;
alter table public.booking_requests add constraint booking_requests_status_check
  check (status in (
    'submitted',
    'pending_edc',
    'pending_dean',
    'dean_approved',
    'confirmed',
    'rejected_by_edc',
    'rejected_by_dean',
    'cancelled_by_user',
    'checked_in',
    'checked_out'
  ));

-- Booking Transitions Audit Table (Item 8B)
create table if not exists public.booking_transitions (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.booking_requests(id) on delete cascade,
  actor_id uuid references public.profiles(id) on delete set null,
  actor_role text not null,
  from_status text not null,
  to_status text not null,
  comment text,
  created_at timestamptz not null default now()
);

alter table public.booking_transitions enable row level security;
drop policy if exists "booking_transitions_select" on public.booking_transitions;
create policy "booking_transitions_select" on public.booking_transitions for select using (
  exists (select 1 from public.booking_requests b where b.id = booking_id and (b.created_by = auth.uid() or auth.role() = 'authenticated'))
);

-- Strict Server-Enforced State Machine transition_booking (Item 8B)
create or replace function public.transition_booking(
  p_booking_id uuid,
  p_target_status text,
  p_comment text default null,
  p_allotment_details jsonb default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_booking public.booking_requests;
  v_actor_role text;
  v_actor_id uuid;
  v_new_room_no text;
begin
  select * into v_booking from public.booking_requests where id = p_booking_id for update;
  if v_booking.id is null then
    raise exception 'Booking request not found.';
  end if;

  v_actor_id := auth.uid();
  select role into v_actor_role from public.profiles where id = v_actor_id;
  v_actor_role := coalesce(v_actor_role, 'alumni');

  -- Enforce Allowed State Transitions
  if p_target_status = 'pending_dean' then
    if v_booking.status not in ('submitted', 'pending_edc') then
      raise exception 'Illegal transition: only pending_edc bookings can be forwarded to Dean.';
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can forward to Dean.';
    end if;

  elsif p_target_status = 'rejected_by_edc' then
    if v_booking.status not in ('submitted', 'pending_edc') then
      raise exception 'Illegal transition: booking is not awaiting EDC review.';
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can reject at EDC review.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 10 then
      raise exception 'Rejection reason is required (minimum 10 characters).';
    end if;

  elsif p_target_status = 'dean_approved' then
    if v_booking.status <> 'pending_dean' then
      raise exception 'Illegal transition: booking must be pending_dean to be approved by Dean.';
    end if;
    if v_actor_role not in ('dean_admin', 'super_admin') then
      raise exception 'Permission denied: only Dean Admin can approve Dean review.';
    end if;

  elsif p_target_status = 'rejected_by_dean' then
    if v_booking.status <> 'pending_dean' then
      raise exception 'Illegal transition: booking must be pending_dean to be rejected by Dean.';
    end if;
    if v_actor_role not in ('dean_admin', 'super_admin') then
      raise exception 'Permission denied: only Dean Admin can reject at Dean review.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 10 then
      raise exception 'Rejection reason is required (minimum 10 characters).';
    end if;

  elsif p_target_status = 'confirmed' then
    if v_booking.status not in ('dean_approved', 'pending_edc') then
      raise exception 'Illegal transition: EDC can only confirm dean_approved bookings.';
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can confirm and allot rooms.';
    end if;

    -- Extract room allotment & reporting instructions if provided
    if p_allotment_details is not null then
      v_new_room_no := p_allotment_details ->> 'room_no';
      update public.booking_requests
         set room_no = coalesce(v_new_room_no, room_no),
             reporting_date_time = p_allotment_details ->> 'reporting_date_time',
             reporting_instructions = p_allotment_details ->> 'reporting_instructions',
             confirmed_at = now()
       where id = p_booking_id;
    end if;

  elsif p_target_status = 'cancelled_by_user' then
    if v_booking.status in ('confirmed', 'checked_in', 'checked_out') then
      raise exception 'Cannot cancel a confirmed or completed booking directly.';
    end if;
    if v_actor_id <> v_booking.created_by and v_actor_role not in ('super_admin') then
      raise exception 'Permission denied: you can only cancel your own booking.';
    end if;

  elsif p_target_status in ('checked_in', 'checked_out') then
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can check-in or check-out guests.';
    end if;

  else
    raise exception 'Unrecognized target status: %', p_target_status;
  end if;

  -- Update booking status
  update public.booking_requests
     set status = p_target_status,
         updated_at = now()
   where id = p_booking_id;

  -- Audit log transition
  insert into public.booking_transitions (booking_id, actor_id, actor_role, from_status, to_status, comment)
  values (p_booking_id, v_actor_id, v_actor_role, v_booking.status, p_target_status, p_comment);

  return jsonb_build_object('success', true, 'from_status', v_booking.status, 'to_status', p_target_status);
end $$;

grant execute on function public.transition_booking(uuid, text, text, jsonb) to authenticated;

-- 6. DONATION EXTENSIONS: Custom Cause & Configuration (Items 10 & 11)
alter table public.donation_intents
  add column if not exists cause_category text default 'General',
  add column if not exists cause_custom text;

-- App Settings Seeds for Facilities and Donations (Item 8C & 11)
insert into public.app_settings (key, value, description) values
  ('facility_edc_name', '"Executive Development Centre (EDC)"', 'Display name for EDC'),
  ('facility_edc_reporting_hours', '"09:00 AM - 08:00 PM"', 'Reporting working hours for EDC reception'),
  ('facility_edc_contacts', '"Reception: +91-326-2235000 / edc@iitism.ac.in"', 'EDC reception contact information'),
  ('facility_sah_name', '"Senior Academic Hostel (SAH)"', 'Display name for SAH'),
  ('facility_sah_reporting_hours', '"08:00 AM - 09:00 PM"', 'Reporting working hours for SAH reception'),
  ('facility_sah_contacts', '"Reception: +91-326-2235100 / sah@iitism.ac.in"', 'SAH reception contact information'),
  ('donation_min_amount', '100', 'Minimum donation amount in INR'),
  ('donation_max_amount', '100000000', 'Maximum donation amount in INR (10 Crore)')
on conflict (key) do update set value = excluded.value;

notify pgrst, 'reload schema';
