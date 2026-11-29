// Supabase Edge Function: alumni-register
// Enforces strict identity rules, duplicate detection, atomic creation, and insert-only profile creation.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.21.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

// Rate limiter: max 15 registration attempts per IP per hour
const ipAttempts = new Map<string, { count: number; resetAt: number }>();

function checkRateLimit(ip: string): boolean {
  const now = Date.now();
  const record = ipAttempts.get(ip);
  if (!record || now > record.resetAt) {
    ipAttempts.set(ip, { count: 1, resetAt: now + 3600 * 1000 });
    return true;
  }
  if (record.count >= 15) {
    return false;
  }
  record.count++;
  return true;
}

// Normalizers
function normalizeEmail(email?: string): string {
  return (email || "").trim().toLowerCase();
}

function normalizePhone(phone?: string): string {
  if (!phone) return "";
  const raw = phone.trim();
  if (raw.startsWith("+")) {
    const digits = raw.substring(1).replace(/\D/g, "");
    return `+${digits}`;
  }
  const digits = raw.replace(/\D/g, "");
  if (digits.length === 10) {
    return `+91${digits}`;
  } else if (digits.length === 11 && digits.startsWith("0")) {
    return `+91${digits.substring(1)}`;
  } else if (digits.length === 12 && digits.startsWith("91")) {
    return `+${digits}`;
  } else if (digits.length > 0) {
    return `+${digits}`;
  }
  return "";
}

function normalizeAdmissionNo(adm?: string): string | null {
  if (!adm) return null;
  const cleaned = adm.replace(/[^a-zA-Z0-9]/g, "").toUpperCase().trim();
  return cleaned.length > 0 ? cleaned : null;
}

function maskEmail(email?: string): string {
  if (!email || !email.includes("@")) return "•••••@email.com";
  const [user, domain] = email.trim().toLowerCase().split("@");
  if (!user) return `•••••@${domain}`;
  return `${user[0]}•••••@${domain}`;
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const clientIp =
    req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "unknown";
  if (!checkRateLimit(clientIp)) {
    return new Response(
      JSON.stringify({
        ok: false,
        code: "RATE_LIMITED",
        message: "Too many registration attempts. Please try again in an hour.",
      }),
      { status: 429, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }

  let createdAuthUserId: string | null = null;
  let supabaseAdmin: any = null;

  try {
    supabaseAdmin = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""
    );

    const body = await req.json();

    // Support both camelCase and snake_case robustly
    const email = body.email;
    const password = body.password;
    const fullName = body.fullName ?? body.full_name;
    const admissionNo = body.admissionNo ?? body.admission_no;
    const contactNo = body.contactNo ?? body.contact_no;
    const whatsappNo = body.whatsappNo ?? body.whatsapp_no;
    const departmentId = body.departmentId ?? body.department_id;
    const courseId = body.courseId ?? body.course_id;
    const branchId = body.branchId ?? body.branch_id;
    const courseCustom = body.courseCustom ?? body.course_custom;
    const branchCustom = body.branchCustom ?? body.branch_custom;
    const branchYearsOffered = body.branchYearsOffered ?? body.branch_years_offered;
    const altEmail = body.altEmail ?? body.alt_email;
    const altPhone = body.altPhone ?? body.alt_phone ?? body.alt_phone_e164;
    const isRetired = body.isRetired ?? body.is_retired ?? false;
    const retirementYear = body.retirementYear ?? body.retirement_year;
    const batchYear = body.batchYear ?? body.batch_year;
    const currentPosition = body.currentPosition ?? body.current_position;
    const organisation = body.organisation ?? body.organisation;
    const addressLine = body.addressLine ?? body.address_line;
    const city = body.city ?? body.city;
    const state = body.state ?? body.state;
    const country = body.country ?? body.country ?? "India";
    const pincode = body.pincode ?? body.pincode;
    const photoUrl = body.photoUrl ?? body.photo_url;

    // Required fields check
    if (!email || !password || !fullName || !contactNo) {
      return new Response(
        JSON.stringify({
          ok: false,
          code: "VALIDATION_ERROR",
          message: "Email, password, full name, and mobile number are required.",
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    const emailNorm = normalizeEmail(email);
    const phoneE164 = normalizePhone(contactNo);
    const admNorm = normalizeAdmissionNo(admissionNo);
    const nameClean = (fullName || "").trim();
    const whatsappClean = normalizePhone(whatsappNo || contactNo);
    const altEmailNorm = altEmail ? normalizeEmail(altEmail) : null;
    const altPhoneE164 = altPhone ? normalizePhone(altPhone) : null;
    const parsedBatch = batchYear ? parseInt(batchYear.toString(), 10) : null;
    const parsedRetirement = retirementYear ? parseInt(retirementYear.toString(), 10) : null;

    // Batch Year validation: 1930 to current year
    const currentYear = new Date().getFullYear();
    if (parsedBatch) {
      if (parsedBatch < 1930 || parsedBatch > currentYear) {
        return new Response(
          JSON.stringify({
            ok: false,
            code: "VALIDATION_ERROR",
            field: "batch_year",
            message: `Please select a year between 1930 and ${currentYear}`,
          }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }
    }

    // Alternate Email must not equal primary email
    if (altEmailNorm && altEmailNorm === emailNorm) {
      return new Response(
        JSON.stringify({
          ok: false,
          code: "VALIDATION_ERROR",
          field: "alt_email",
          message: "Alternate email cannot be the same as your primary email.",
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Alternate Phone must not equal primary phone
    if (altPhoneE164 && altPhoneE164 === phoneE164) {
      return new Response(
        JSON.stringify({
          ok: false,
          code: "VALIDATION_ERROR",
          field: "alt_phone",
          message: "Alternate phone cannot be the same as your primary phone.",
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // =========================================================================
    // AUTHORITATIVE DECISION FLOW (Evaluated in strict order)
    // =========================================================================

    // 1. EMAIL_EXISTS (Primary Email)
    const { data: emailMatch } = await supabaseAdmin
      .from("profiles")
      .select("id, email")
      .or(`email_normalized.eq.${emailNorm},email.ilike.${emailNorm},alt_email_normalized.eq.${emailNorm}`)
      .maybeSingle();

    if (emailMatch) {
      return new Response(
        JSON.stringify({
          ok: false,
          code: "EMAIL_EXISTS",
          field: "email",
          message: "This email is already registered. Please log in or reset your password.",
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // 2. PHONE_EXISTS (Primary Contact Phone)
    const { data: phoneMatch } = await supabaseAdmin
      .from("profiles")
      .select("id, email, contact_no, contact_e164")
      .or(`contact_e164.eq.${phoneE164},contact_no.eq.${contactNo.trim()},alt_phone_e164.eq.${phoneE164}`)
      .maybeSingle();

    if (phoneMatch) {
      const masked = maskEmail(phoneMatch.email);
      return new Response(
        JSON.stringify({
          ok: false,
          code: "PHONE_EXISTS",
          field: "contact_no",
          message: `This mobile number is already linked to an alumni account (${masked}). Log in, or use a different number.`,
          hint: { maskedEmail: masked },
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // 3. ALT_EMAIL_EXISTS
    if (altEmailNorm) {
      const { data: altEmailMatch } = await supabaseAdmin
        .from("profiles")
        .select("id, email")
        .or(`email_normalized.eq.${altEmailNorm},alt_email_normalized.eq.${altEmailNorm}`)
        .maybeSingle();

      if (altEmailMatch) {
        return new Response(
          JSON.stringify({
            ok: false,
            code: "ALT_EMAIL_EXISTS",
            field: "alt_email",
            message: "This alternate email is already linked to an existing account.",
          }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }
    }

    // 4. ALT_PHONE_EXISTS
    if (altPhoneE164) {
      const { data: altPhoneMatch } = await supabaseAdmin
        .from("profiles")
        .select("id, email")
        .or(`contact_e164.eq.${altPhoneE164},alt_phone_e164.eq.${altPhoneE164}`)
        .maybeSingle();

      if (altPhoneMatch) {
        return new Response(
          JSON.stringify({
            ok: false,
            code: "ALT_PHONE_EXISTS",
            field: "alt_phone",
            message: "This alternate phone number is already linked to an existing account.",
          }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }
    }

    // 5. ADMISSION_NO_CLAIMED (Only checked if admissionNo was provided)
    if (admNorm) {
      const { data: admMatch } = await supabaseAdmin
        .from("profiles")
        .select("id, email, contact_e164, full_name")
        .or(`admission_no_normalized.eq.${admNorm},admission_no.ilike.${admNorm}`)
        .maybeSingle();

      if (admMatch) {
        return new Response(
          JSON.stringify({
            ok: false,
            code: "ADMISSION_NO_CLAIMED",
            field: "admission_no",
            existingProfileId: admMatch.id,
            message:
              "This admission number is already registered. If this is you, submit a verification request; if you made a typo, please correct it.",
          }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }
    }

    // 6. SOFT MATCH: Name + Course/Dept + Branch + Batch Year all match
    let possibleDuplicateOf: string | null = null;
    let duplicateReviewStatus: "none" | "pending" = "none";
    let verificationStatus = "pending";

    if (parsedBatch) {
      let query = supabaseAdmin
        .from("profiles")
        .select("id, full_name, department_id, course_id, branch_id, batch_year")
        .eq("batch_year", parsedBatch);

      if (branchId) {
        query = query.eq("branch_id", branchId);
      } else if (departmentId) {
        query = query.eq("department_id", departmentId);
      }

      const { data: softMatches } = await query;

      if (softMatches && softMatches.length > 0) {
        const exactNameSoftMatch = softMatches.find(
          (p: any) =>
            p.full_name &&
            p.full_name.trim().toLowerCase() === nameClean.toLowerCase()
        );
        if (exactNameSoftMatch) {
          possibleDuplicateOf = exactNameSoftMatch.id;
          duplicateReviewStatus = "pending";
          verificationStatus = "pending";
        }
      }
    }

    // Auto-verify if admission number is authenticated in the official registry
    if (!possibleDuplicateOf && admNorm) {
      const { data: regMatch } = await supabaseAdmin
        .from("alumni_registry")
        .select("id, full_name, batch_year, department_code")
        .eq("admission_no", admNorm)
        .maybeSingle();

      if (regMatch) {
        verificationStatus = "verified";
      }
    }

    // Custom branch review status
    const branchReviewStatus = branchCustom || courseCustom ? "pending" : "none";

    // =========================================================================
    // ATOMIC EXECUTION: Create Auth User & Insert Profile
    // =========================================================================
    const { data: authData, error: authError } = await supabaseAdmin.auth.admin.createUser({
      email: emailNorm,
      password: password,
      email_confirm: true,
      user_metadata: {
        full_name: nameClean,
        role: "alumni",
        contact_no: phoneE164,
        admission_no: admNorm,
      },
    });

    if (authError || !authData.user) {
      return new Response(
        JSON.stringify({
          ok: false,
          code: "AUTH_ERROR",
          message: authError?.message || "User creation failed",
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    createdAuthUserId = authData.user.id;

    // Profile insertion: INSERT ONLY.
    const { error: profileError } = await supabaseAdmin.from("profiles").insert({
      id: createdAuthUserId,
      full_name: nameClean,
      email: emailNorm,
      email_normalized: emailNorm,
      role: "alumni",
      is_active: true,
      admission_no: admNorm,
      admission_no_normalized: admNorm,
      contact_no: phoneE164,
      contact_e164: phoneE164,
      whatsapp_no: whatsappClean,
      alt_email: altEmailNorm,
      alt_email_normalized: altEmailNorm,
      alt_phone_e164: altPhoneE164,
      alt_email_verified: false,
      department_id: departmentId || null,
      course_id: courseId || null,
      branch_id: branchId || null,
      course_custom: courseCustom?.trim() || null,
      branch_custom: branchCustom?.trim() || null,
      branch_years_offered: branchYearsOffered?.trim() || null,
      branch_review_status: branchReviewStatus,
      batch_year: parsedBatch,
      is_retired: Boolean(isRetired),
      retirement_year: parsedRetirement,
      current_position: currentPosition?.trim() || null,
      organisation: organisation?.trim() || null,
      address_line: addressLine?.trim() || null,
      city: city?.trim() || null,
      state: state?.trim() || null,
      country: country || "India",
      pincode: pincode?.trim() || null,
      photo_url: photoUrl || null,
      verification_status: verificationStatus,
      possible_duplicate_of: possibleDuplicateOf,
      duplicate_review_status: duplicateReviewStatus,
      consent_at: new Date().toISOString(),
    });

    if (profileError) {
      // Atomic rollback of Auth user
      await supabaseAdmin.auth.admin.deleteUser(createdAuthUserId);
      createdAuthUserId = null;

      if (profileError.code === "23505" || profileError.message.includes("unique")) {
        if (profileError.message.includes("email")) {
          return new Response(
            JSON.stringify({
              ok: false,
              code: "EMAIL_EXISTS",
              field: "email",
              message: "This email is already registered. Please log in or reset your password.",
            }),
            { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        } else if (profileError.message.includes("contact")) {
          return new Response(
            JSON.stringify({
              ok: false,
              code: "PHONE_EXISTS",
              field: "contact_no",
              message: "This mobile number is already linked to an alumni account.",
            }),
            { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        } else if (profileError.message.includes("admission")) {
          return new Response(
            JSON.stringify({
              ok: false,
              code: "ADMISSION_NO_CLAIMED",
              field: "admission_no",
              message: "This admission number is already registered.",
            }),
            { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        }
      }

      return new Response(
        JSON.stringify({ ok: false, code: "DATABASE_ERROR", message: profileError.message }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Log registration in activity log
    await supabaseAdmin.from("user_activity_log").insert({
      user_id: createdAuthUserId,
      action_type: "registration",
      title: "Welcome to the IIT (ISM) Alumni Family",
      description: possibleDuplicateOf
        ? "Registration submitted. Flagged for identity review."
        : `Registration submitted (${verificationStatus === "verified" ? "Auto-verified via Registry" : "Verification in progress"}).`,
    });

    return new Response(
      JSON.stringify({
        ok: true,
        userId: createdAuthUserId,
        verificationStatus: verificationStatus,
        flagged: possibleDuplicateOf !== null,
        message: possibleDuplicateOf
          ? "Your registration is under review."
          : "Registration completed successfully.",
      }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  } catch (err: any) {
    if (createdAuthUserId && supabaseAdmin) {
      try {
        await supabaseAdmin.auth.admin.deleteUser(createdAuthUserId);
      } catch (_) {}
    }
    return new Response(
      JSON.stringify({ ok: false, code: "SERVER_ERROR", message: err.message || "Internal server error" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});
