// Edge Function: send-booking-confirmation
// Sends official email confirmation with check-in instructions upon booking confirmation.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const admin = createClient(url, service);

    const body = await req.json();
    const bookingId = body.booking_id ?? body.request_id ?? body.id;

    if (!bookingId) {
      return json({ error: "booking_id is required." }, 400);
    }

    const { data: b, error } = await admin
      .from("booking_requests")
      .select("*")
      .eq("id", bookingId)
      .maybeSingle();

    if (error || !b) {
      return json({ error: "Booking request not found." }, 404);
    }

    const isSah = b.facility_type === "sah" || b.facility_type === "senior_academic_hostel";
    const facilityName = isSah ? "Senior Academic Hostel (SAH)" : "Executive Development Centre (EDC)";
    const receptionContact = isSah ? "+91-326-2235100 / sah@iitism.ac.in" : "+91-326-2235000 / edc@iitism.ac.in";
    const workingHours = "24x7 operational | Check-in window: 06:00 to 22:00 | For arrivals after 22:00 notify reception in advance.";

    const fmt = (d: string) => {
      try {
        return new Date(d).toLocaleString("en-IN", { timeZone: "Asia/Kolkata", dateStyle: "medium", timeStyle: "short" });
      } catch (_) {
        return d;
      }
    };

    const isGuest = b.booked_for_type === "someone_else" || b.booked_for_type === "other";
    const primaryGuest = isGuest ? (b.guest_name ?? b.visitor_name) : b.visitor_name;
    const room = b.room_type === "suite" ? "Executive Suite" : "Standard Deluxe";

    const subject = `Your room has been booked - ${facilityName} (${b.reference})`;

    const emailBody = `Dear ${b.visitor_name},

Your accommodation booking at IIT (ISM) Dhanbad has been CONFIRMED.

==================================================
CONFIRMATION SUMMARY
==================================================
Booking Reference: ${b.reference}
Facility: ${facilityName}
Room(s): ${b.num_rooms} × ${room}
Allotted Room Number: ${b.allotted_room_no ?? b.room_number ?? "Will be provided at reception"}
Check-in / Arrival: ${fmt(b.arrival_at)}
Check-out / Departure: ${fmt(b.departure_at)}
${isGuest ? `Guest Name: ${primaryGuest} (${b.guest_relationship ?? "Guest"})\nBooked by Alumnus: ${b.visitor_name}\nGuest Cause: ${b.booking_cause ?? "-"}` : `Alumnus: ${b.visitor_name}\nMobile: ${b.mobile}`}

==================================================
REPORTING & RECEPTION INSTRUCTIONS
==================================================
Reporting Time: 12:00 PM on arrival date
Check-out Time: 11:00 AM on departure date
Reception Desk: ${workingHours}
Reception Helpline: ${receptionContact}
Mandatory: Please carry a valid Government-issued photo ID (Aadhaar / Passport / Voter ID) for all guests upon arrival.

You can download your official PDF confirmation anytime through the IIT (ISM) Alumni App under "My Bookings".

Warm regards,
Office of Dean (Alumni Relations) & EDC Administration
Indian Institute of Technology (Indian School of Mines), Dhanbad
`;

    const recipients = [...new Set([b.email, b.guest_email].filter((x): x is string => !!x && x.includes("@")))];

    const apiKey = Deno.env.get("RESEND_API_KEY");
    const from = Deno.env.get("EMAIL_FROM") ?? "IIT (ISM) Dhanbad <no-reply@iitism.ac.in>";

    let sendMode: "sent" | "simulated" | "failed" = "simulated";
    let lastError: string | null = null;

    for (const to of recipients) {
      if (apiKey) {
        try {
          const res = await fetch("https://api.resend.com/emails", {
            method: "POST",
            headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
            body: JSON.stringify({ from, to: [to], subject, text: emailBody }),
          });
          if (res.ok) {
            sendMode = "sent";
          } else {
            sendMode = "failed";
            lastError = `Mail provider returned ${res.status}`;
          }
        } catch (e) {
          sendMode = "failed";
          lastError = String(e);
        }
      }
    }

    // Safely log in notification_logs if available
    try {
      await admin.from("notification_logs").insert({
        request_id: b.id,
        event: "booking_confirmation",
        recipient: recipients.join(", "),
        subject,
        body: emailBody,
        mode: sendMode,
        error: lastError,
      });
    } catch (_) {}

    return json({
      ok: true,
      reference: b.reference,
      mode: sendMode,
      recipients,
      error: lastError,
    });
  } catch (err) {
    return json({ error: String(err) }, 500);
  }
});
