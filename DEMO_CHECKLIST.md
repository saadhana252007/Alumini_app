# IIT (ISM) Dhanbad Alumni App + EDC Admin App — Change Batch Verification & Demo Checklist

## 1. Profile Full Details Display
- [x] Identity Card: Photo avatar, full name, verification status pill (`Verified`, `Pending`, `Rejected`).
- [x] Contact Details: Primary email, primary contact number, WhatsApp number, alternate email (with verified check badge), alternate phone.
- [x] Alumni Record: Admission number, degree/course, branch/specialisation (custom branches labeled `(as entered)`), batch/passout year.
- [x] Professional Details: Current/Previous Designation, Organisation, Retirement status & Retirement year (when `is_retired: true`).
- [x] Address Details: Street address, city, state, country, PIN code.
- [x] Account Details: Membership registration date, data consent timestamp.
- [x] Inline Tap-to-Edit Mode: Inline editors with full validation for email, phone, and duplicate checks.

## 2. Admission Number UI Cleanup
- [x] Green checkmark tick (✓) removed from Admission Number field across registration wizard and profile editing.
- [x] Red ✗ indicator retained for invalid format errors.
- [x] Amber warning indicator retained for claimed/duplicate numbers with fix actions.
- [x] Neutral/empty state when valid format.

## 3. Logout Renaming & Confirmation Dialog
- [x] Renamed all "Sign out" strings to "Logout" across Alumni App and Admin App.
- [x] Tapping Logout triggers a modal dialog (Title: "Logout?", Body: "Are you sure you want to logout?", Actions: Cancel outline & Logout primary navy/gold).
- [x] Session and tokens cleared upon confirmation; navigation stack reset to `/login` with feedback snackbar.

## 4. "Alma Matters" Renamed to "Alumni Record"
- [x] All occurrences of "Alma Matters" in UI labels, cards, models, and docs renamed to "Alumni Record".

## 5. Verification Gating & Real-Time Sync
- [x] Unverified alumni (`pending`, `rejected`) blocked from booking accommodation (`/booking`) and making donations (`/donate`).
- [x] Home Dashboard displays gold "Verification pending" banner when verification is not `verified`.
- [x] Gating modal displayed on tab tap, quick action tiles, and submit buttons ("Verification pending" dialog with "View profile" and "Dismiss").
- [x] Server-side database trigger `enforce_verified_alumnus_action()` rejects unverified insert attempts with error `NOT_VERIFIED`.
- [x] Supabase Realtime publication includes `profiles` table for instantaneous state unlock when status changes to `verified`.

## 6. Booking Form Single Canonical Purpose
- [x] Duplicate guest cause field removed.
- [x] Canonical `booking_cause` field implemented with standard options: Reunion, Convocation, Alumni Meet, Official visit, Personal visit, Medical, Academic, Other (specify).
- [x] Selecting "Other (specify)" reveals custom text field requiring 3 to 200 characters.

## 7. Guest ID Proof Dropdown Options
- [x] "Others" option removed from ID proof dropdown.
- [x] Allowed options strictly limited to: `Aadhaar`, `Passport`, `Driving Licence`, `Voter ID`, `PAN Card`.

## 8. Booking Experience Redesign & Requisition PDF
- [x] 5-Section Stepper matching printed official forms:
  - Section 1: Visitor & Booking Details (Facility selection EDC vs SAH, room type, Category C tariff banner, dates, times, nationality, guest details).
  - Section 2: Bill Settled By (Visitor, Indenter, Department, Institute, Project Coordinator; `Project No.` for SAH).
  - Section 3: Indenter Details (Prefilled Alumnus details, indenter responsibility undertaking).
  - Section 4: Rules / Undertakings (5 checkboxes matching printed form back page + Select All).
  - Section 5: Review & Confirmation (Structured review summary, Category C tariff quote, submit CTA).
- [x] Official Requisition & Allotment PDF:
  - Page 1: Requisition form with Bilingual IIT (ISM) Dhanbad header, facility title, reference ID, "YOUR ROOM HAS BEEN BOOKED & CONFIRMED" banner, Section 1-4 tables, and Section 5 Digital Approval Stamps (EDC vs SAH authorities).
  - Page 2: General rules and conditions from official form back page.
- [x] Admin App review screen updated to mirror Sections 1 to 5 with facility-specific approval routes.

## Test Verification
- Alumni App: `flutter analyze` clean (0 issues), `flutter test` clean (71/71 passed).
- Admin App: `flutter analyze` clean (0 issues), `flutter test` clean (27/27 passed).
