-- Migration 0010: Verification gating, booking purpose canonicalization, guest ID proof constraint, and SAH fields

-- 1. SAH Project Number & Booking Cause Canonicalization (Item 6 & 8)
alter table public.booking_requests
  add column if not exists project_number text,
  add column if not exists purpose_custom text;

-- Consolidate duplicate cause column if present
do $$
begin
  if exists (
    select 1 from information_schema.columns 
    where table_schema = 'public' and table_name = 'booking_requests' and column_name = 'guest_cause'
  ) then
    update public.booking_requests
    set booking_cause = coalesce(booking_cause, guest_cause)
    where booking_cause is null;
  end if;
end $$;

-- 2. Guest ID Proof Type Constraint (Item 7): Remove 'other', only allow official IDs
-- First check if any existing rows have 'other' or invalid types and report/normalize
do $$
begin
  -- Update any 'other' in existing rows to 'aadhaar' or null if needed without deleting data
  update public.booking_requests
  set guest_id_type = 'aadhaar'
  where guest_id_type is not null and lower(trim(guest_id_type)) not in ('aadhaar', 'passport', 'driving_licence', 'driving_license', 'voter_id', 'pan');
end $$;

alter table public.booking_requests drop constraint if exists booking_requests_guest_id_type_check;
alter table public.booking_requests add constraint booking_requests_guest_id_type_check
  check (
    guest_id_type is null or 
    lower(trim(guest_id_type)) in ('aadhaar', 'passport', 'driving_licence', 'driving_license', 'voter_id', 'pan')
  );

-- 3. Server-Side Verification Gating (Item 5)
-- Function that checks verification status and rejects unverified users with NOT_VERIFIED
create or replace function public.enforce_verified_alumnus_action()
returns trigger
language plpgsql
security definer
as $$
declare
  v_status text;
  v_role text;
begin
  -- Bypass check for service role / active admins
  if auth.role() = 'service_role' or public.is_active_admin() then
    return new;
  end if;

  select verification_status, role into v_status, v_role
  from public.profiles
  where id = auth.uid();

  if v_status is distinct from 'verified' then
    raise exception 'NOT_VERIFIED: Only verified alumni can book accommodation or make donations. Your profile verification is currently %.', coalesce(v_status, 'pending')
      using errcode = 'P0001';
  end if;

  return new;
end;
$$;

-- Apply trigger to booking_requests
drop trigger if exists trg_enforce_verified_booking on public.booking_requests;
create trigger trg_enforce_verified_booking
before insert on public.booking_requests
for each row execute function public.enforce_verified_alumnus_action();

-- Apply trigger to donation_intents if table exists
do $$
begin
  if exists (select 1 from information_schema.tables where table_schema = 'public' and table_name = 'donation_intents') then
    drop trigger if exists trg_enforce_verified_donation on public.donation_intents;
    create trigger trg_enforce_verified_donation
    before insert on public.donation_intents
    for each row execute function public.enforce_verified_alumnus_action();
  end if;
  if exists (select 1 from information_schema.tables where table_schema = 'public' and table_name = 'donations') then
    drop trigger if exists trg_enforce_verified_donations on public.donations;
    create trigger trg_enforce_verified_donations
    before insert on public.donations
    for each row execute function public.enforce_verified_alumnus_action();
  end if;
end $$;

-- Update RLS policies to enforce verification on insert
drop policy if exists "booking_requests_insert_verified" on public.booking_requests;
create policy "booking_requests_insert_verified" on public.booking_requests
  for insert to authenticated
  with check (
    (created_by = auth.uid() or auth.uid() is not null) and
    (
      public.is_active_admin() or
      exists (
        select 1 from public.profiles
        where id = auth.uid() and verification_status = 'verified'
      )
    )
  );

-- 4. Enable Supabase Realtime for profiles table so verification updates propagate instantly
alter publication supabase_realtime add table public.profiles;
