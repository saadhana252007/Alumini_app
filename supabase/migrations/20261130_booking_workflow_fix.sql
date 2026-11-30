-- ==============================================================================
-- IIT (ISM) DHANBAD ALUMNI & EDC PORTAL
-- MIGRATION: 20261130_booking_workflow_fix.sql
-- DESCRIPTION: Consolidated, idempotent, re-runnable database migration for
--              the 4-stage booking workflow, official tariffs, role-aware dashboard,
--              user cancellation, and guest requisition extensions.
-- SAFE TO RUN REPEATEDLY (Uses IF NOT EXISTS, DROP IF EXISTS, CREATE OR REPLACE).
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- PART 1: EXTEND TABLES & MISSING COLUMNS
-- ------------------------------------------------------------------------------

-- Ensure profiles table has verification, contact & retirement extensions
alter table if exists public.profiles
  add column if not exists alternate_email text,
  add column if not exists alternate_email_verified boolean default false,
  add column if not exists alternate_phone text,
  add column if not exists is_retired boolean default false,
  add column if not exists retirement_year integer,
  add column if not exists previous_position text,
  add column if not exists previous_organisation text,
  add column if not exists admission_no_normalised text;

-- Ensure booking_requests table has all guest, cause, and facility fields
alter table if exists public.booking_requests
  add column if not exists facility_type text default 'edc',
  add column if not exists booked_for_type text default 'self',
  add column if not exists guest_name text,
  add column if not exists guest_email text,
  add column if not exists guest_phone text,
  add column if not exists guest_relationship text,
  add column if not exists guest_id_type text,
  add column if not exists guest_id_number text,
  add column if not exists booking_cause text,
  add column if not exists guest_cause text,
  add column if not exists sah_project_number text,
  add column if not exists room_no text,
  add column if not exists allotted_room_no text,
  add column if not exists reporting_date_time text,
  add column if not exists reporting_instructions text,
  add column if not exists confirmed_at timestamptz,
  add column if not exists rejection_reason text,
  add column if not exists availability text default 'available';

-- Canonicalize guest_cause into booking_cause if any exist
update public.booking_requests
   set booking_cause = coalesce(booking_cause, guest_cause)
 where booking_cause is null and guest_cause is not null;

-- Booking transitions audit log table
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

create index if not exists idx_booking_transitions_booking_id on public.booking_transitions (booking_id);
create index if not exists idx_booking_transitions_created_at on public.booking_transitions (created_at desc);

alter table public.booking_transitions enable row level security;
drop policy if exists "booking_transitions_select" on public.booking_transitions;
create policy "booking_transitions_select" on public.booking_transitions for select using (
  exists (select 1 from public.booking_requests b where b.id = booking_id and (b.created_by = auth.uid() or auth.role() = 'authenticated'))
);

-- Official Tariffs Table (Seeded directly from Official EDC & SAH Requisition PDFs)
create table if not exists public.tariffs (
  id uuid primary key default gen_random_uuid(),
  facility_type text not null check (facility_type in ('edc', 'senior_academic_hostel', 'all')),
  visitor_category text not null check (visitor_category in ('A', 'B', 'C', 'D', 'E')),
  room_type text not null check (room_type in ('standard', 'suite')),
  category_description text not null,
  rate_per_day numeric(10, 2) not null,
  gst_percent numeric(5, 2) not null default 12.00,
  is_active boolean not null default true,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(facility_type, visitor_category, room_type)
);

alter table public.tariffs enable row level security;
drop policy if exists "tariffs_read_policy" on public.tariffs;
create policy "tariffs_read_policy" on public.tariffs for select using (true);

-- Seed Tariffs from Official Documents
insert into public.tariffs (facility_type, visitor_category, room_type, category_description, rate_per_day, gst_percent, notes)
values
  -- Category A: Free Boarding & Lodging
  ('all', 'A', 'standard', 'Institute Guests (BOG, Examiners, Convocation, Invited)', 0.00, 0.00, 'Free boarding and lodging'),
  ('all', 'A', 'suite', 'Institute Guests (BOG, Examiners, Convocation, Invited)', 0.00, 0.00, 'Free boarding and lodging'),

  -- Category B: Concession Rate (Retired faculty, relatives of serving faculty)
  ('all', 'B', 'standard', 'Retired IIT(ISM) Faculty / Relatives of Serving Faculty', 600.00, 12.00, 'Concession Rate (Plus 12% GST)'),
  ('all', 'B', 'suite', 'Retired IIT(ISM) Faculty / Relatives of Serving Faculty', 950.00, 12.00, 'Concession Rate (Plus 12% GST)'),

  -- Category C: Official Rate (Parents / Guardian / Spouse of Students / Alumni)
  ('all', 'C', 'standard', 'Parents / Guardian / Spouse of Students / Scholars / Alumni', 1000.00, 12.00, 'Official Rate (Plus 12% GST)'),
  ('all', 'C', 'suite', 'Parents / Guardian / Spouse of Students / Scholars / Alumni', 1500.00, 12.00, 'Official Rate (Plus 12% GST)'),

  -- Category D: Full Rate (External guests, other IITs/Govt/PSU, Alumni Personal)
  ('all', 'D', 'standard', 'External Guests / EDP Participants / External Faculty / General', 1200.00, 12.00, 'Full Rate (Plus 12% GST)'),
  ('all', 'D', 'suite', 'External Guests / EDP Participants / External Faculty / General', 2000.00, 12.00, 'Full Rate (Plus 12% GST)'),

  -- Category E: Special / Foreign Guests
  ('all', 'E', 'suite', 'Foreign Guest / Participants', 3000.00, 12.00, 'Per day plus 12% GST')
on conflict (facility_type, visitor_category, room_type) do update
  set rate_per_day = excluded.rate_per_day,
      gst_percent = excluded.gst_percent,
      category_description = excluded.category_description,
      notes = excluded.notes,
      updated_at = now();

-- ------------------------------------------------------------------------------
-- PART 2: STATUS MIGRATION & CONSTRAINT STANDARDIZATION
-- ------------------------------------------------------------------------------

-- Temporarily drop check constraints on booking_requests to allow safe in-place status conversion
alter table public.booking_requests drop constraint if exists booking_requests_status_check;
alter table public.booking_requests drop constraint if exists booking_requests_status_check_v2;

-- Standardize status strings across all historical bookings (no data loss)
update public.booking_requests
   set status = case 
     when lower(status) in ('submitted', 'pending', 'pending_edc', 'awaiting_approval_edc') then 'AWAITING_APPROVAL_EDC'
     when lower(status) in ('awaiting_approval', 'pending_dean') then 'PENDING_DEAN'
     when lower(status) in ('dean_approved', 'approved_by_dean') then 'APPROVED_BY_DEAN'
     when lower(status) in ('approved', 'confirmed') then 'APPROVED'
     when lower(status) in ('rejected_by_edc') then 'REJECTED_BY_EDC'
     when lower(status) in ('rejected_by_dean') then 'REJECTED_BY_DEAN'
     when lower(status) in ('rejected') then 'REJECTED_BY_EDC'
     when lower(status) in ('cancelled_by_edc') then 'CANCELLED_BY_EDC'
     when lower(status) in ('cancelled_by_dean') then 'CANCELLED_BY_DEAN'
     when lower(status) in ('cancelled', 'cancelled_by_user') then 'cancelled_by_user'
     when lower(status) in ('checked_in') then 'checked_in'
     when lower(status) in ('checked_out', 'completed') then 'checked_out'
     else status
   end;

-- Re-apply standardized check constraint
alter table public.booking_requests add constraint booking_requests_status_check
  check (status in (
    -- Canonical 4-stage active statuses
    'AWAITING_APPROVAL_EDC',
    'PENDING_DEAN',
    'APPROVED_BY_DEAN',
    'APPROVED',
    -- Rejection & Cancellation
    'REJECTED_BY_EDC',
    'REJECTED_BY_DEAN',
    'CANCELLED_BY_EDC',
    'CANCELLED_BY_DEAN',
    'cancelled_by_user',
    -- Stay execution
    'checked_in',
    'checked_out',
    -- Tolerant lowercase aliases for backward compatibility
    'submitted',
    'pending_edc',
    'pending_dean',
    'dean_approved',
    'confirmed',
    'approved',
    'rejected_by_edc',
    'rejected_by_dean',
    'cancelled'
  ));

-- ------------------------------------------------------------------------------
-- PART 3: SERVER-SIDE STATE MACHINE & TRANSITION RULES
-- ------------------------------------------------------------------------------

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
  v_norm_target text;
  v_norm_current text;
begin
  select * into v_booking from public.booking_requests where id = p_booking_id for update;
  if v_booking.id is null then
    raise exception 'Booking request not found.';
  end if;

  v_actor_id := auth.uid();
  select role into v_actor_role from public.profiles where id = v_actor_id;
  v_actor_role := coalesce(v_actor_role, 'alumni');

  -- Canonicalize current & target statuses for evaluation
  v_norm_current := upper(v_booking.status);
  v_norm_target := upper(p_target_status);

  if v_norm_current in ('PENDING_EDC', 'SUBMITTED', 'PENDING') then
    v_norm_current := 'AWAITING_APPROVAL_EDC';
  elsif v_norm_current in ('DEAN_APPROVED') then
    v_norm_current := 'APPROVED_BY_DEAN';
  elsif v_norm_current in ('CONFIRMED') then
    v_norm_current := 'APPROVED';
  end if;

  if v_norm_target in ('PENDING_EDC', 'SUBMITTED') then
    v_norm_target := 'AWAITING_APPROVAL_EDC';
  elsif v_norm_target in ('DEAN_APPROVED') then
    v_norm_target := 'APPROVED_BY_DEAN';
  elsif v_norm_target in ('CONFIRMED') then
    v_norm_target := 'APPROVED';
  end if;

  -- 1. EDC Action: Approve (Forward to Dean)
  if v_norm_target = 'PENDING_DEAN' then
    if v_norm_current <> 'AWAITING_APPROVAL_EDC' then
      raise exception 'Invalid status transition % -> PENDING_DEAN (request must be awaiting EDC review).', v_booking.status;
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can forward requests to Dean.';
    end if;

  -- 2. EDC Action: Reject
  elsif v_norm_target = 'REJECTED_BY_EDC' then
    if v_norm_current not in ('AWAITING_APPROVAL_EDC', 'APPROVED_BY_DEAN') then
      raise exception 'Invalid status transition % -> REJECTED_BY_EDC.', v_booking.status;
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can reject requests.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 3 then
      raise exception 'A rejection reason is mandatory.';
    end if;

  -- 3. Dean Action: Approve (Send back to EDC for final confirmation)
  elsif v_norm_target = 'APPROVED_BY_DEAN' then
    if v_norm_current <> 'PENDING_DEAN' then
      raise exception 'Invalid status transition % -> APPROVED_BY_DEAN (request must be pending Dean review).', v_booking.status;
    end if;
    if v_actor_role not in ('dean_admin', 'super_admin') then
      raise exception 'Permission denied: only Dean can approve at this stage.';
    end if;

  -- 4. Dean Action: Reject
  elsif v_norm_target = 'REJECTED_BY_DEAN' then
    if v_norm_current <> 'PENDING_DEAN' then
      raise exception 'Invalid status transition % -> REJECTED_BY_DEAN.', v_booking.status;
    end if;
    if v_actor_role not in ('dean_admin', 'super_admin') then
      raise exception 'Permission denied: only Dean can reject at this stage.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 3 then
      raise exception 'A rejection reason is mandatory.';
    end if;

  -- 5. EDC Action: Final Approve (Allot room & confirm stay)
  elsif v_norm_target = 'APPROVED' then
    if v_norm_current <> 'APPROVED_BY_DEAN' then
      raise exception 'Invalid status transition % -> APPROVED (EDC can only confirm Dean-approved requests).', v_booking.status;
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can give final approval.';
    end if;

    if p_allotment_details is not null then
      v_new_room_no := p_allotment_details ->> 'room_no';
      update public.booking_requests
         set room_no = coalesce(v_new_room_no, room_no),
             allotted_room_no = coalesce(v_new_room_no, allotted_room_no),
             reporting_date_time = p_allotment_details ->> 'reporting_date_time',
             reporting_instructions = p_allotment_details ->> 'reporting_instructions',
             confirmed_at = now()
       where id = p_booking_id;
    end if;

  -- 6. User Action: Cancel
  elsif v_norm_target in ('CANCELLED_BY_USER', 'CANCELLED') then
    if v_norm_current in ('APPROVED', 'CHECKED_IN', 'CHECKED_OUT', 'COMPLETED') then
      raise exception 'Cannot cancel a finalized or completed booking.';
    end if;
    if v_norm_current in ('REJECTED_BY_EDC', 'REJECTED_BY_DEAN') then
      raise exception 'Cannot cancel an already rejected booking.';
    end if;
    if v_actor_id <> v_booking.created_by and v_actor_role not in ('super_admin') then
      raise exception 'Permission denied: only the user who created this booking can cancel it.';
    end if;
    v_norm_target := 'cancelled_by_user';

  else
    raise exception 'Unrecognized target status: %', p_target_status;
  end if;

  -- Update booking status
  update public.booking_requests
     set status = v_norm_target,
         rejection_reason = case 
           when v_norm_target in ('REJECTED_BY_EDC', 'REJECTED_BY_DEAN') 
           then trim(p_comment) 
           else rejection_reason 
         end,
         updated_at = now()
   where id = p_booking_id;

  -- Record audit trail
  insert into public.booking_transitions (booking_id, actor_id, actor_role, from_status, to_status, comment)
  values (p_booking_id, v_actor_id, v_actor_role, v_booking.status, v_norm_target, p_comment);

  insert into public.audit_logs (actor_id, action, entity_type, entity_id, details)
  values (v_actor_id, 'booking.status_change', 'booking_requests', p_booking_id,
          jsonb_build_object('from', v_booking.status, 'to', v_norm_target, 'comment', p_comment));

  return jsonb_build_object('success', true, 'from_status', v_booking.status, 'to_status', v_norm_target);
end;
$$;

grant execute on function public.transition_booking(uuid, text, text, jsonb) to authenticated;

-- Compatibility RPC for older client calls
create or replace function public.decide_request(
  p_request_id   uuid,
  p_decision     text,
  p_reason       text default null,
  p_room_no      text default null,
  p_availability text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_booking public.booking_requests;
  v_target text;
  v_role text;
begin
  select * into v_booking from public.booking_requests where id = p_request_id;
  if v_booking.id is null then raise exception 'Booking request not found.'; end if;

  select role into v_role from public.profiles where id = auth.uid();

  if p_decision = 'reject' then
    v_target := case when v_role = 'dean_admin' then 'REJECTED_BY_DEAN' else 'REJECTED_BY_EDC' end;
  else
    -- approve
    if upper(v_booking.status) in ('AWAITING_APPROVAL_EDC', 'PENDING_EDC', 'SUBMITTED', 'PENDING') then
      v_target := 'PENDING_DEAN';
    elsif upper(v_booking.status) in ('PENDING_DEAN', 'AWAITING_APPROVAL') then
      v_target := 'APPROVED_BY_DEAN';
    else
      v_target := 'APPROVED';
    end if;
  end if;

  return public.transition_booking(
    p_request_id,
    v_target,
    p_reason,
    case when p_room_no is not null then jsonb_build_object('room_no', p_room_no, 'availability', p_availability) else null end
  );
end;
$$;

grant execute on function public.decide_request(uuid, text, text, text, text) to authenticated;

-- ------------------------------------------------------------------------------
-- PART 4: REAL-TIME & ROLE-AWARE DASHBOARD STATS
-- ------------------------------------------------------------------------------

create or replace function public.dashboard_stats() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_role text;
  v_result jsonb;
begin
  select role into v_role from public.profiles where id = auth.uid();
  v_role := coalesce(v_role, 'alumni');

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
          where upper(status) in ('APPROVED', 'CONFIRMED') and arrival_at >= now() and arrival_at < now() + interval '7 days')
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
          where upper(status) in ('APPROVED', 'CONFIRMED') and arrival_at >= now() and arrival_at < now() + interval '7 days')
    ) into v_result;
  end if;

  return v_result;
end;
$$;

grant execute on function public.dashboard_stats() to authenticated;

-- Enable Realtime publication for immediate UI updates
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'booking_requests') then
    alter publication supabase_realtime add table public.booking_requests;
  end if;
exception when others then
  null;
end $$;

-- ------------------------------------------------------------------------------
-- PART 5: VERIFICATION CHECKS
-- ------------------------------------------------------------------------------
-- Run these queries after applying to confirm state:
-- 1. Check distinct statuses in use:
--    SELECT status, count(*) FROM public.booking_requests GROUP BY status;
-- 2. Verify functions exist:
--    SELECT proname, prosecdef FROM pg_proc WHERE proname in ('transition_booking', 'dashboard_stats', 'decide_request');
-- 3. Verify tariffs:
--    SELECT facility_type, visitor_category, room_type, rate_per_day, gst_percent FROM public.tariffs;
-- 4. Verify RLS policies:
--    SELECT tablename, policyname FROM pg_policies WHERE tablename in ('booking_requests', 'booking_transitions', 'tariffs');
