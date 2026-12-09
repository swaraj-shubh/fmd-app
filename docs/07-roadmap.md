# After Phase 1

The prototype's "Full idea" mode (about 140 screens, 5 roles) is the long-term map. Build each part only when
its backend exists. Ask the backend team for the order; this is a suggestion.

| Phase | What | Backend today | App status (29 Nov 2026) |
|---|---|---|---|
| 1 | Sign-in, account, Find a dentist, dentist verification and profile, Clinic OS basics | **Ready** (03-phase1-screens.md) | ✅ Built; works against the real local backend or demo data |
| 2 | Booking and appointments (patient), clinic locations and timings | Missing | 🟡 Demo only (apis-phase2.md) |
| 3 | Clinic OS: today, calendar, patients, tasks | Missing | 🟡 Demo only (apis-phase3.md) |
| 4 | Patient records and sharing (vault, access history) | Missing | 🟡 Demo only (apis-phase4.md) |
| 5 | Notifications and push | Missing | 🟡 In-app only, demo (apis-phase5.md); no push yet |
| 6 | Explore (posts, clips, Moments), chat, FMD AI assistant | Missing | 🟡 Demo only, scripted AI (apis-phase6.md) |
| 6b | FMD Edge (human concierge: request, options, choose and book) | Missing (the website has it as sample data) | 🟡 Demo only (`/me/edge`, `lib/core/api/demo/demo_edge.dart`) |
| 6c | Appointment page (manage one visit) and payments: Razorpay-style checkout, receipts, refunds, SaveIN no-cost EMI | Missing (no payment or appointment-detail endpoints) | 🟡 Demo only (`/me/payments`, `/me/appointments/{id}`, `lib/core/api/demo/demo_payments.dart`, docs/apis-payments.md) |
| 7 | Jobs and consultations, billing, reports, memberships and payments | Missing | 🟡 Demo only, no real payments (apis-phase7-8.md). Jobs match the website (Consultation not yet) |
| 8 | Dental students (FMD Scholar), dental companies | Missing | 🟡 Demo only (apis-phase7-8.md) |

✅ done · 🟡 screens work on demo data, waiting for the backend API · ⬜ not started

**Keep this table up to date** whenever a phase changes.

### Status in detail

**Phase 1** — built. Left: backend changes before production (`../BLOCKERS.md`), iOS never built on a device,
release signing key.

**Phase 2** — book, reschedule, cancel; clinic location and weekly timings (owner edits; they drive the open
times). Left: real API, more than one location per clinic, reminders (Phase 5).

**Phase 3** — today's counts, calendar (confirm, check in, complete, no-show, cancel, book at the desk), patients
(search, filters, add, record, notes), tasks. FMD bookings with clinic dentists appear in the clinic calendar.
Left: real API; consent, access history and retention for patient data (DPDP Act); branches, treatment plans,
dental chart and files (on the website, not in the app).

**Phase 4** — private record library with thumbnails and a zoom viewer, upload, share with a dentist or clinic
for 7 or 30 days, stop at any time, access history; clinics see what is shared with them. Left: real API, secure
file storage and links, treatment journeys, warranty certificates, export.

**Phase 5** — bell with unread count, inbox, per-category settings, events from bookings, records, verification,
invites and sign-ins; never any health details. Left: real API, **push** (Firebase/APNs project and backend),
SMS/email/WhatsApp choices, reminders before visits.

**Phase 6** — Explore (feed, Moments, Discover, Clips, posting by verified dentists and clinic owners), chats with
"Not medical advice", FMD AI with scripted replies behind the safety rules. Left: real API, a real model behind the
same server-side rules, moderation (report/block), clinical review of the safety wording, the clinic's side of
chats, other languages.

**Phase 7** — FMD Jobs (browse, apply, post, applicants), plans and memberships with GST shown before paying
(demo checkout, nothing charged, invoice number), Clinic OS billing (record a payment, collected today and this
month) and reports (7 days of revenue, visits, no-shows; owners only). Left: real API, a payment gateway
(Razorpay or similar) with webhooks and refunds, GST invoices checked by an accountant, consultations.

**Phase 8** — FMD Scholar for students with the membership (notes, flashcards, quiz scored on the server, viva
practice; questions from the website), dental company accounts (company page, products, quote requests from
clinic owners under Suppliers, jobs). Left: real API, student ID and company checks by FMD Admin, Scholar's
decks, research and AI help.

## Don't copy these from the full draft

They conflict with backend rules or owner decisions:

- **Sponsored or paid ranking**, "Sponsored placements are capped and labelled", ranking by "clinical rating,
  distance, live availability". Owner decision: no payment, membership, clicks or popularity in search, ever.
- **Ratings and reviews** (e.g. "4.0 ★"): no backend, and no decision to have them.
- **Dentists typing their own specialty** ("Specialty: Oral surgeon"): specialties come only from a verified MDS.
- **Fees, booking, clinic address on the dentist profile**: not in the backend yet ("Online booking is coming soon").
- **Instant "blue tick" verification**: verification is a staff review with statuses (02-backend.md).
- **Five account types at sign-up** (patient, dentist, clinic, student, company): the backend has patient or
  dentist; clinics are created afterwards; students and companies don't exist.
- **Authenticator-app two-step**: two-step is by SMS today.
- **Invites by mobile number**: invites are by email.
- **Data download / delete account toggles**: not built (planned with India's DPDP Act duties).

## Keep from the full draft

The Draft 01 look, the dock, one account with role switching, the per-role tab ideas, empty/loading/offline
states, and these product rules:

- Only verified dentists (and later clinic owners and students) post in Explore; patients never post.
- FMD AI never diagnoses or gives doses; urgent symptoms (swelling of face, jaw, neck, eye; trouble breathing or
  swallowing; heavy bleeding; knocked-out or broken tooth; accident) lead to a dentist today.
- Patient–clinician chats say "Not medical advice".
- Health records are private by default, shared for a limited time, with visible access history.
