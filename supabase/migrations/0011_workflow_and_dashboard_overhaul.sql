-- Migration 0011: Strict 4-Stage Approval Workflow & Role-Aware Dashboard Stats
-- Enforces:
-- 1. AWAITING_APPROVAL_EDC -> PENDING_DEAN (Forwarded by EDC)
-- 2. PENDING_DEAN -> APPROVED_BY_DEAN (Approved by Dean)
-- 3. APPROVED_BY_DEAN -> APPROVED (CONFIRMED) (Final Approval by EDC)
-- Rejection & Cancellation:
-- - REJECTED_BY_EDC, CANCELLED_BY_EDC
-- - REJECTED_BY_DEAN, CANCELLED_BY_DEAN

-- 1. Update status constraint on booking_requests
alter table public.booking_requests drop constraint if exists booking_requests_status_check;
alter table public.booking_requests add constraint booking_requests_status_check
  check (status in (
    'submitted',
    'AWAITING_APPROVAL_EDC',
    'pending_edc',
    'PENDING_DEAN',
    'pending_dean',
    'APPROVED_BY_DEAN',
    'dean_approved',
    'APPROVED',
    'confirmed',
    'approved',
    'REJECTED_BY_EDC',
    'rejected_by_edc',
    'CANCELLED_BY_EDC',
    'cancelled_by_edc',
    'REJECTED_BY_DEAN',
    'rejected_by_dean',
    'CANCELLED_BY_DEAN',
    'cancelled_by_dean',
    'cancelled_by_user',
    'cancelled',
    'checked_in',
    'checked_out',
    'completed'
  ));

-- 2. Safe Migration of existing bookings to standardized canonical stages
update public.booking_requests
   set status = case 
     when status in ('submitted', 'pending', 'pending_edc') then 'AWAITING_APPROVAL_EDC'
     when status in ('awaiting_approval', 'pending_dean') then 'PENDING_DEAN'
     when status in ('dean_approved') then 'APPROVED_BY_DEAN'
     when status in ('confirmed', 'approved') then 'APPROVED'
     when status in ('rejected', 'rejected_by_edc') then 'REJECTED_BY_EDC'
     when status in ('rejected_by_dean') then 'REJECTED_BY_DEAN'
     when status in ('cancelled_by_edc') then 'CANCELLED_BY_EDC'
     when status in ('cancelled_by_dean') then 'CANCELLED_BY_DEAN'
     when status in ('cancelled', 'cancelled_by_user') then 'cancelled_by_user'
     else status
   end
 where status in (
   'submitted', 'pending', 'pending_edc',
   'awaiting_approval', 'pending_dean',
   'dean_approved', 'confirmed', 'approved',
   'rejected', 'rejected_by_edc', 'rejected_by_dean',
   'cancelled_by_edc', 'cancelled_by_dean', 'cancelled'
 );

-- 3. Strict Server-Enforced State Machine: transition_booking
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

  -- Canonicalize statuses for evaluation
  v_norm_current := upper(v_booking.status);
  v_norm_target := upper(p_target_status);

  -- Handle alias matching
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

  -- 1. EDC Action: Forward to Dean
  if v_norm_target = 'PENDING_DEAN' then
    if v_norm_current <> 'AWAITING_APPROVAL_EDC' then
      raise exception 'Illegal transition: only requests awaiting EDC approval can be forwarded to Dean (current: %).', v_booking.status;
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can forward requests to Dean.';
    end if;

  -- 2. EDC Action: Reject
  elsif v_norm_target = 'REJECTED_BY_EDC' then
    if v_norm_current not in ('AWAITING_APPROVAL_EDC', 'APPROVED_BY_DEAN') then
      raise exception 'Illegal transition: request cannot be rejected by EDC at stage %.', v_booking.status;
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can reject at EDC review.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 3 then
      raise exception 'A rejection reason is mandatory.';
    end if;

  -- 3. EDC Action: Cancel
  elsif v_norm_target = 'CANCELLED_BY_EDC' then
    if v_norm_current in ('APPROVED', 'CHECKED_IN', 'CHECKED_OUT', 'COMPLETED') then
      raise exception 'Cannot cancel a finalized booking.';
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can cancel requests.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 3 then
      raise exception 'A cancellation reason is mandatory.';
    end if;

  -- 4. Dean Action: Approve
  elsif v_norm_target = 'APPROVED_BY_DEAN' then
    if v_norm_current <> 'PENDING_DEAN' then
      raise exception 'Illegal transition: request must be pending Dean approval (current: %).', v_booking.status;
    end if;
    if v_actor_role not in ('dean_admin', 'super_admin') then
      raise exception 'Permission denied: only Dean can approve at this stage.';
    end if;

  -- 5. Dean Action: Reject
  elsif v_norm_target = 'REJECTED_BY_DEAN' then
    if v_norm_current <> 'PENDING_DEAN' then
      raise exception 'Illegal transition: request must be pending Dean approval (current: %).', v_booking.status;
    end if;
    if v_actor_role not in ('dean_admin', 'super_admin') then
      raise exception 'Permission denied: only Dean can reject at this stage.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 3 then
      raise exception 'A rejection reason is mandatory.';
    end if;

  -- 6. Dean Action: Cancel
  elsif v_norm_target = 'CANCELLED_BY_DEAN' then
    if v_norm_current <> 'PENDING_DEAN' then
      raise exception 'Illegal transition: request must be pending Dean approval (current: %).', v_booking.status;
    end if;
    if v_actor_role not in ('dean_admin', 'super_admin') then
      raise exception 'Permission denied: only Dean can cancel at this stage.';
    end if;
    if p_comment is null or length(trim(p_comment)) < 3 then
      raise exception 'A cancellation reason is mandatory.';
    end if;

  -- 7. EDC Final Action: Final Approve -> APPROVED
  elsif v_norm_target = 'APPROVED' then
    if v_norm_current <> 'APPROVED_BY_DEAN' then
      raise exception 'Illegal transition: EDC can only give final approval to Dean-approved requests (current: %).', v_booking.status;
    end if;
    if v_actor_role not in ('edc_admin', 'super_admin') then
      raise exception 'Permission denied: only EDC Admin can give final confirmation.';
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

  -- 8. User Cancel Action
  elsif v_norm_target in ('CANCELLED_BY_USER', 'CANCELLED') then
    if v_norm_current in ('APPROVED', 'CHECKED_IN', 'CHECKED_OUT', 'COMPLETED') then
      raise exception 'Cannot cancel an approved booking directly.';
    end if;
    if v_actor_id <> v_booking.created_by and v_actor_role not in ('super_admin') then
      raise exception 'Permission denied: you can only cancel your own booking.';
    end if;
    v_norm_target := 'cancelled_by_user';

  else
    raise exception 'Unrecognized target status: %', p_target_status;
  end if;

  -- Update booking status
  update public.booking_requests
     set status = v_norm_target,
         rejection_reason = case 
           when v_norm_target in ('REJECTED_BY_EDC', 'CANCELLED_BY_EDC', 'REJECTED_BY_DEAN', 'CANCELLED_BY_DEAN') 
           then trim(p_comment) 
           else rejection_reason 
         end,
         updated_at = now()
   where id = p_booking_id;

  -- Record audit log and transition history
  insert into public.booking_transitions (booking_id, actor_id, actor_role, from_status, to_status, comment)
  values (p_booking_id, v_actor_id, v_actor_role, v_booking.status, v_norm_target, p_comment);

  insert into public.audit_logs (actor_id, action, entity_type, entity_id, details)
  values (v_actor_id, 'booking.status_change', 'booking_requests', p_booking_id,
          jsonb_build_object('from', v_booking.status, 'to', v_norm_target, 'comment', p_comment));

  return jsonb_build_object('success', true, 'from_status', v_booking.status, 'to_status', v_norm_target);
end;
$$;

grant execute on function public.transition_booking(uuid, text, text, jsonb) to authenticated;

-- 4. Role-Aware Dashboard Stats RPC
create or replace function public.dashboard_stats() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_role text;
  v_result jsonb;
begin
  select role into v_role from public.profiles where id = auth.uid();
  v_role := coalesce(v_role, 'alumni');

  if v_role = 'dean_admin' then
    -- Dean sees Dean-relevant counts
    select jsonb_build_object(
      'published_notices', (select count(*) from public.notices
          where status = 'published' and publish_date <= current_date
            and (expiry_date is null or expiry_date >= current_date)),
      'pending', (select count(*) from public.booking_requests 
          where status in ('PENDING_DEAN', 'pending_dean')),
      'awaiting_my_decision', (select count(*) from public.booking_requests 
          where status in ('PENDING_DEAN', 'pending_dean')),
      'approved', (select count(*) from public.booking_requests 
          where status in ('APPROVED_BY_DEAN', 'dean_approved', 'APPROVED', 'confirmed', 'approved')),
      'rejected', (select count(*) from public.booking_requests 
          where status in ('REJECTED_BY_DEAN', 'rejected_by_dean')),
      'cancelled', (select count(*) from public.booking_requests 
          where status in ('CANCELLED_BY_DEAN', 'cancelled_by_dean')),
      'upcoming_arrivals', (select count(*) from public.booking_requests
          where status in ('APPROVED', 'confirmed', 'approved') and arrival_at >= now() and arrival_at < now() + interval '7 days')
    ) into v_result;

  else
    -- EDC Admin / Super Admin counts
    select jsonb_build_object(
      'published_notices', (select count(*) from public.notices
          where status = 'published' and publish_date <= current_date
            and (expiry_date is null or expiry_date >= current_date)),
      'pending', (select count(*) from public.booking_requests 
          where status in ('AWAITING_APPROVAL_EDC', 'pending_edc', 'submitted', 'pending')),
      'forwarded_dean', (select count(*) from public.booking_requests 
          where status in ('PENDING_DEAN', 'pending_dean')),
      'dean_approved', (select count(*) from public.booking_requests 
          where status in ('APPROVED_BY_DEAN', 'dean_approved')),
      'awaiting_my_decision', (select count(*) from public.booking_requests 
          where status in ('AWAITING_APPROVAL_EDC', 'pending_edc', 'submitted', 'pending', 'APPROVED_BY_DEAN', 'dean_approved')),
      'approved', (select count(*) from public.booking_requests 
          where status in ('APPROVED', 'confirmed', 'approved')),
      'rejected', (select count(*) from public.booking_requests 
          where status in ('REJECTED_BY_EDC', 'rejected_by_edc', 'REJECTED_BY_DEAN', 'rejected_by_dean')),
      'cancelled', (select count(*) from public.booking_requests 
          where status in ('CANCELLED_BY_EDC', 'cancelled_by_edc', 'CANCELLED_BY_DEAN', 'cancelled_by_dean', 'cancelled_by_user', 'cancelled')),
      'upcoming_arrivals', (select count(*) from public.booking_requests
          where status in ('APPROVED', 'confirmed', 'approved') and arrival_at >= now() and arrival_at < now() + interval '7 days')
    ) into v_result;
  end if;

  return v_result;
end;
$$;

grant execute on function public.dashboard_stats() to authenticated;
