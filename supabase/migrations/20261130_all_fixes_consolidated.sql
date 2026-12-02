-- ============================================================================
-- CONSOLIDATED ALL-IN-ONE FIX MIGRATION: 20261130_all_fixes_consolidated.sql
-- Run this ONCE in Supabase Dashboard -> SQL Editor
-- Completely idempotent: safe to run multiple times without errors.
-- ============================================================================

-- STEP 1: CREATE COURSES & BRANCHES CATALOG TABLES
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

-- Seed standard courses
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


-- STEP 2: ADD ALL MISSING COLUMNS TO PROFILES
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

-- Sync profile alias columns bidirectionally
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

-- Backfill profile alias columns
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

-- RLS for profiles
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


-- STEP 3: ENSURE BOOKING_REQUESTS SYNCS USER_ID & CREATED_BY
alter table public.booking_requests
  add column if not exists user_id uuid references auth.users(id);

do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'booking_requests' and column_name = 'created_by'
  ) then
    update public.booking_requests
       set user_id = created_by
     where user_id is null;
  end if;
end $$;


-- STEP 4: BOOKING FLOW TRANSITIONS AUDIT TABLE
create table if not exists public.booking_flow_transitions (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.booking_requests(id) on delete cascade,
  from_status text not null,
  to_status text not null,
  actor_id uuid references auth.users(id),
  actor_role text,
  action text not null,
  reason text,
  metadata jsonb default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_booking_flow_transitions_booking_id
  on public.booking_flow_transitions(booking_id);

alter table public.booking_flow_transitions enable row level security;

drop policy if exists "Transitions readable by authenticated staff and booking owner" on public.booking_flow_transitions;
create policy "Transitions readable by authenticated staff and booking owner"
  on public.booking_flow_transitions for select
  using (
    auth.role() = 'authenticated' and (
      exists (
        select 1 from public.profiles
        where profiles.id = auth.uid() and profiles.role in ('edc_admin', 'dean_admin', 'super_admin')
      )
      or exists (
        select 1 from public.booking_requests
        where booking_requests.id = booking_flow_transitions.booking_id
          and (booking_requests.created_by = auth.uid() or booking_requests.user_id = auth.uid())
      )
    )
  );


-- STEP 5: REPLACE OLD RESTRICTIVE TRIGGER FUNCTION
-- Allows transitions to PENDING_DEAN, APPROVED_BY_DEAN, APPROVED, etc.
create or replace function public.booking_guard_update() returns trigger
language plpgsql as $$
declare
  v_old_status text := lower(trim(old.status));
  v_new_status text := lower(trim(new.status));
begin
  if v_old_status = v_new_status then
    new.updated_at := now();
    return new;
  end if;

  if not (
    -- Stage 1: From initial / pending EDC
    (v_old_status in ('pending', 'submitted', 'pending_edc', 'awaiting_approval_edc') and
     v_new_status in ('pending_dean', 'awaiting_approval', 'approved', 'confirmed', 'rejected', 'rejected_by_edc', 'cancelled', 'cancelled_by_user', 'cancelled_by_edc'))
    -- Stage 2: From pending Dean
    or (v_old_status in ('pending_dean', 'awaiting_approval') and
        v_new_status in ('approved_by_dean', 'dean_approved', 'approved', 'confirmed', 'rejected', 'rejected_by_dean', 'cancelled', 'cancelled_by_user'))
    -- Stage 3: From Dean approved
    or (v_old_status in ('approved_by_dean', 'dean_approved') and
        v_new_status in ('approved', 'confirmed', 'rejected', 'rejected_by_edc', 'cancelled', 'cancelled_by_user'))
    -- Final stages: From Approved / Confirmed
    or (v_old_status in ('approved', 'confirmed') and
        v_new_status in ('completed', 'checked_in', 'checked_out', 'cancelled', 'cancelled_by_user'))
  ) then
    raise exception 'Invalid status transition % -> %', old.status, new.status;
  end if;

  new.updated_at := now();
  return new;
end $$;

drop trigger if exists booking_guard_update on public.booking_requests;
create trigger booking_guard_update
  before update on public.booking_requests
  for each row execute function public.booking_guard_update();


-- STEP 6: STRICT ROLE-ENFORCED TRANSITION RPC
create or replace function public.transition_booking(
  p_booking_id uuid,
  p_target_status text,
  p_comment text default null,
  p_allotment_details jsonb default null
) returns jsonb
language plpgsql security definer as $$
declare
  v_booking public.booking_requests%rowtype;
  v_actor_id uuid;
  v_actor_role text;
  v_actor_name text;
  v_norm_current text;
  v_norm_target text;
  v_action text;
  v_new_room_no text;
  v_owner_id uuid;
begin
  select * into v_booking from public.booking_requests where id = p_booking_id for update;
  if v_booking.id is null then
    raise exception 'Booking request not found.';
  end if;

  v_actor_id := auth.uid();
  select role, full_name into v_actor_role, v_actor_name from public.profiles where id = v_actor_id;
  v_actor_role := coalesce(v_actor_role, 'alumni');
  v_actor_name := coalesce(v_actor_name, 'System');

  v_norm_current := upper(trim(v_booking.status));
  v_norm_target := upper(trim(p_target_status));

  -- Normalize synonyms
  if v_norm_current in ('PENDING', 'SUBMITTED', 'PENDING_EDC') then
    v_norm_current := 'AWAITING_APPROVAL_EDC';
  elsif v_norm_current in ('AWAITING_APPROVAL') then
    v_norm_current := 'PENDING_DEAN';
  elsif v_norm_current in ('DEAN_APPROVED') then
    v_norm_current := 'APPROVED_BY_DEAN';
  elsif v_norm_current in ('CONFIRMED') then
    v_norm_current := 'APPROVED';
  end if;

  if v_norm_target in ('PENDING', 'SUBMITTED', 'PENDING_EDC') then
    v_norm_target := 'AWAITING_APPROVAL_EDC';
  elsif v_norm_target in ('AWAITING_APPROVAL') then
    v_norm_target := 'PENDING_DEAN';
  elsif v_norm_target in ('DEAN_APPROVED') then
    v_norm_target := 'APPROVED_BY_DEAN';
  elsif v_norm_target in ('CONFIRMED') then
    v_norm_target := 'APPROVED';
  end if;

  -- Stage 1: EDC Action -> Forward to Dean
  if v_norm_target = 'PENDING_DEAN' then
    if v_norm_current <> 'AWAITING_APPROVAL_EDC' then
      raise exception 'Invalid status transition % -> PENDING_DEAN (request must be awaiting EDC review).', v_booking.status;
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can forward requests to Dean.';
    end if;
    v_action := 'forward_to_dean';

  -- Stage 1 / 3: EDC Action -> Reject
  elsif v_norm_target = 'REJECTED_BY_EDC' or (v_norm_target = 'REJECTED' and v_actor_role = 'edc_admin') then
    v_norm_target := 'REJECTED_BY_EDC';
    if v_norm_current not in ('AWAITING_APPROVAL_EDC', 'APPROVED_BY_DEAN') then
      raise exception 'Invalid status transition % -> REJECTED_BY_EDC.', v_booking.status;
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can reject at this stage.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 3 then
      raise exception 'A rejection reason is mandatory.';
    end if;
    v_action := 'reject';

  -- Stage 2: Dean Action -> Approve
  elsif v_norm_target = 'APPROVED_BY_DEAN' then
    if v_norm_current <> 'PENDING_DEAN' then
      raise exception 'Invalid status transition % -> APPROVED_BY_DEAN (request must be pending Dean review).', v_booking.status;
    end if;
    if v_actor_role not in ('dean_admin', 'super_admin') then
      raise exception 'Permission denied: only Dean can approve at this stage.';
    end if;
    v_action := 'dean_approve';

  -- Stage 2: Dean Action -> Reject
  elsif v_norm_target = 'REJECTED_BY_DEAN' or (v_norm_target = 'REJECTED' and v_actor_role = 'dean_admin') then
    v_norm_target := 'REJECTED_BY_DEAN';
    if v_norm_current <> 'PENDING_DEAN' then
      raise exception 'Invalid status transition % -> REJECTED_BY_DEAN.', v_booking.status;
    end if;
    if v_actor_role not in ('dean_admin', 'super_admin') then
      raise exception 'Permission denied: only Dean can reject at this stage.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 3 then
      raise exception 'A rejection reason is mandatory.';
    end if;
    v_action := 'reject';

  -- Stage 3: EDC Action -> Final Approve
  elsif v_norm_target = 'APPROVED' then
    if v_norm_current <> 'APPROVED_BY_DEAN' then
      raise exception 'Invalid status transition % -> APPROVED (EDC can only give final approval to Dean-approved requests).', v_booking.status;
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can give final approval.';
    end if;
    v_action := 'final_approve';

    if p_allotment_details is not null then
      v_new_room_no := p_allotment_details ->> 'room_no';
    end if;

  -- User Cancellation
  elsif v_norm_target in ('CANCELLED_BY_USER', 'CANCELLED') then
    v_norm_target := 'cancelled_by_user';
    if v_norm_current in ('APPROVED', 'CHECKED_IN', 'CHECKED_OUT', 'COMPLETED') then
      raise exception 'Cannot cancel a booking that has already received final approval.';
    end if;
    v_owner_id := coalesce(v_booking.user_id, v_booking.created_by);
    if v_actor_id <> v_owner_id and v_actor_role not in ('super_admin') then
      raise exception 'Permission denied: only the booking owner can cancel this booking.';
    end if;
    v_action := 'cancel';

  else
    raise exception 'Unsupported target status transition: %', p_target_status;
  end if;

  -- Update booking_requests
  update public.booking_requests
     set status = v_norm_target,
         room_no = coalesce(v_new_room_no, room_no),
         allotted_room_no = coalesce(v_new_room_no, allotted_room_no),
         rejection_reason = case when v_action = 'reject' then p_comment else rejection_reason end,
         decided_at = case when v_action in ('final_approve', 'reject') then now() else decided_at end,
         decided_by = case when v_action in ('final_approve', 'reject') then v_actor_id else decided_by end,
         updated_at = now()
   where id = p_booking_id;

  -- Record audit transition
  insert into public.booking_flow_transitions (
    booking_id, from_status, to_status, actor_id, actor_role, action, reason, metadata
  ) values (
    p_booking_id, v_booking.status, v_norm_target, v_actor_id, v_actor_role, v_action, p_comment,
    coalesce(p_allotment_details, '{}'::jsonb)
  );

  return jsonb_build_object(
    'success', true,
    'status', v_norm_target,
    'action', v_action,
    'message', 'Booking transitioned to ' || v_norm_target
  );
end;
$$;

grant execute on function public.transition_booking to authenticated;


-- STEP 7: RLS POLICY FOR DEAN REQUEST GATING
drop policy if exists "Dean only sees forwarded and subsequent requests" on public.booking_requests;
create policy "Dean only sees forwarded and subsequent requests"
  on public.booking_requests for select
  using (
    auth.role() = 'authenticated' and (
      exists (
        select 1 from public.profiles
        where profiles.id = auth.uid()
          and profiles.role in ('edc_admin', 'super_admin')
      )
      or (
        exists (
          select 1 from public.profiles
          where profiles.id = auth.uid()
            and profiles.role = 'dean_admin'
        )
        and upper(trim(booking_requests.status)) not in ('PENDING', 'SUBMITTED', 'PENDING_EDC', 'AWAITING_APPROVAL_EDC')
      )
      or (
        booking_requests.created_by = auth.uid() or booking_requests.user_id = auth.uid()
      )
    )
  );

-- Reload schema cache
notify pgrst, 'reload schema';

-- Verification output
select 'SUCCESS: Consolidated migration applied cleanly' as result;
