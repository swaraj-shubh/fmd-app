# Backend reference (`../main-websie/server`)

What the real FMD backend serves, route by route, with request bodies, response shapes, rules and error
messages. Written from the source of `main-websie` at commit `c31d6b0` (30 Nov 2026): the route files, schemas,
services and settings were read line by line. It was **not** run against a live server, and the database models,
repositories and the web clients were not read. When this file and the code disagree, the code wins. FastAPI,
PostgreSQL, Redis. 89 routes, every path under **`/api/v1`**. `docs/apis.md` lists what the *app* calls (including
demo-only calls); this file is only about what the **server** has. `docs/02-backend.md` holds the app-side
guidance (blockers, retry rules).

Legend. **Auth:** `public` = no sign-in; `user` = a signed-in session; `member` / `owner` = active member / owner
of the clinic in the path; `admin` = FMD Admin session; `signature` = provider webhook.
**Used** = the app already calls it outside demo mode.

## 1. How requests work

- **Sessions are cookies.** Sign-in sets `fmd_access` (a JWT, valid 15 min; cookie max-age 14 min) and
  `fmd_refresh` (opaque; max-age 60 days). Both `HttpOnly`, `SameSite=Lax`, `Secure` (unless `COOKIE_SECURE`
  is off), `Path=/`, `Domain` from `COOKIE_DOMAIN`. `Authorization: Bearer <access>` is also accepted on any
  request, but **`/auth/refresh` reads only the cookie**.
- **Session lifetime:** idle 14 days, absolute 60 days. The access token carries the session id, and every request
  checks the session row, so logging a session out takes effect immediately.
- **Refresh rotation:** each `/auth/refresh` returns a new refresh cookie and retires the old one. The old token
  used again within 30 s (two tabs refreshing at once) gets a new access cookie and **no** new refresh cookie.
  Used again later it is treated as stolen: the session is revoked and the call is 401. Serialise refreshes.
- **Admin** has its own cookie `fmd_admin_session` (host-only, `SameSite=Strict`, 12 h absolute, 60 min idle). FMD
  user sessions never work on `/admin/*`, and admin sessions never work elsewhere.
- **Origin check (every non-GET request):** the `Origin` (or `Referer`) must be in `ALLOWED_ORIGINS`
  (`ADMIN_ORIGINS` for `/admin/*`), else **403** `{"error":{"code":"forbidden","message":"Request origin not allowed"}}`.
  A request with no Origin is refused too, except when `APP_ENV` is `local` or `test`. `/webhooks/*` is exempt
  (HMAC signature instead). The app must send an allowed `Origin` header on every POST, PUT, PATCH and DELETE.
- **Client IP** for per-IP limits: `X-FMD-Client-IP` is trusted only with a matching `X-FMD-Proxy-Secret`;
  otherwise the last `TRUSTED_PROXY_HOPS` entries of `X-Forwarded-For`; otherwise the socket address. A forged
  header is ignored, not an error.
- **Errors:** every error the server raises itself is `{"error": {"code": "...", "message": "..."}}`; show
  `message` as written.

| Status | `code`                        | When                                                                                               |
| ------ | ------------------------------- | -------------------------------------------------------------------------------------------------- |
| 400    | `bad_request`                 | A rule was broken (bad phone, unsupported country, unknown filter, bad profile item, year problem) |
| 401    | `unauthorized`                | Not signed in, wrong password or code                                                              |
| 403    | `forbidden`                   | Wrong role, origin refused, clinic needs a verified email                                          |
| 404    | `not_found`                   | Missing, or not yours (a clinic you are not in is 404, not 403)                                    |
| 409    | `conflict`                    | Duplicate, or the state doesn't allow it (case locked, registration claimed, already a member)     |
| 422    | `upload_rejected`             | A file upload failed the checks (see §13)                                                         |
| 422    | *(FastAPI, not the envelope)* | Body failed validation: `{"detail":[{"loc":[...],"msg":"Value error, ...","type":"..."}]}`       |
| 429    | `too_many_requests`           | A rate limit or lockout                                                                            |
| 503    | `service_unavailable`         | Address lookup, SMS or similar provider failed                                                     |

- **Docs:** Swagger UI at `/docs`, switched off when `APP_ENV=production`; the schema is at `/openapi.json`.
- **Roles in a clinic:** `owner`, `dentist`, `receptionist`.
- **Phone numbers:** stored as E.164. A number typed without `+` is read as Indian. Where a body field is a
  phone (`register.phone`, `emergency_contact_phone`, `ClinicCreate.phone`, `ClinicUpdate.phone`), it must be a
  **valid** number from one of the 50 accepted countries (§12), else 422 with `Value error, Enter a valid mobile number. For a number outside India, start with + and the country code.` (or `We don't accept phone numbers from this country yet.`). Where the field is an `identifier` or `login`, it is parsed leniently (`+` or Indian
  default) and only needs to be a possible number.
- **Password rule** (on `register.password`, `new_password`): 8–128 characters with a lowercase letter, an
  uppercase letter, a number and a special character, else 422 `Password must include ...`.
  There is no breached-password check in the code.
- **OTP code:** exactly 6 digits (`^[0-9]{6}$`).

## 2. Health

| Method | Path        | Auth   | Returns                                                | Used |
| ------ | ----------- | ------ | ------------------------------------------------------ | ---- |
| GET    | `/health` | public | `{"status":"ok"}` after `select 1` on the database | no   |

## 3. Auth (`/auth`)

| Method | Path                     | Auth           | Body → Response                                                                              | Used |
| ------ | ------------------------ | -------------- | --------------------------------------------------------------------------------------------- | ---- |
| POST   | `/auth/otp`            | public         | `{identifier, purpose}` → 204                                                              | yes  |
| POST   | `/auth/otp/verify`     | public         | `{identifier, purpose: "reset_password", code}` → `{proof_token}`                        | yes  |
| POST   | `/auth/register`       | public         | `RegisterRequest` → 201 `UserRead` + cookies                                             | yes  |
| POST   | `/auth/login/password` | public         | `{login, password}` → `UserRead` + cookies, or `{mfa_required: true, challenge_token}` | yes  |
| POST   | `/auth/mfa/verify`     | public         | `{challenge_token, code}` → `UserRead` + cookies                                         | yes  |
| POST   | `/auth/login/otp`      | public         | `{identifier, code}` → `UserRead` + cookies                                              | yes  |
| POST   | `/auth/login/proof`    | public         | `{identifier, proof_token}` → `UserRead` + cookies                                       | no   |
| POST   | `/auth/password/reset` | public         | `{identifier, proof_token, new_password}` → 204                                            | yes  |
| POST   | `/auth/refresh`        | refresh cookie | none → 204 + new cookies; 401 + cleared cookies when the session is dead                     | yes  |
| POST   | `/auth/logout`         | cookie         | none → 204; ends this session, clears cookies                                                | yes  |
| POST   | `/auth/logout-all`     | user           | none → 204; ends every session, clears cookies                                               | yes  |
| GET    | `/auth/me`             | user           | → `MeRead`                                                                                 | yes  |

**Bodies**

- `identifier`: a phone number **or** an email (the old field name `phone` is still accepted). 1–320 chars.
  An identifier containing `@` is looked up as a **verified** email; anything else as a phone.
- `OtpRequest.purpose`: `signup` (default) | `login` | `reset_password`.
- `RegisterRequest`: `full_name` (1–200), `phone`, `password`, `otp` (6 digits), `marketing_opt_in` (default
  false), `accept_terms: true`, `age_confirmed: true` (both must be literally `true`), `account_type`
  `patient` (default) | `dentist`.
- `PasswordLoginRequest`: `login` (phone or **verified** email, 1–320), `password` (≤128).
- `MfaVerifyRequest`: `challenge_token` (20–100), `code`.
- `ProofLoginRequest`: `identifier`, `proof_token` (20–100). `PasswordResetRequest`: `identifier`, `proof_token`,
  `new_password`.

**Behaviour and errors**

- `send OTP`: `signup` needs a valid phone that is not registered (else **409** `An account with this mobile number already exists. Sign in instead.`); `login` and `reset_password` need an existing account (else **404**
  `No FMD account uses this mobile number. Register instead.`). An SMS goes only to a **mobile** number from an
  allowed country (else 400 `We can only send an OTP to a mobile number.` / `We can't send OTPs to numbers in this country yet.`).
- `register`: checks the phone is free (409), verifies the `signup` code (401), creates the account and a
  session, records consents (terms, privacy notice, and marketing if opted in). With `account_type: "dentist"` it
  also creates the dentist profile and **opens a verification case**.
- `login/password`: 401 `Incorrect mobile number, email or password` for a wrong login or inactive account.
  After 10 wrong passwords the account is locked for 15 minutes: 429 `Too many failed attempts. Try again in N min, or log in with OTP.` (an OTP login still works). 100 attempts per hour per IP: 429 `Too many login attempts from this network. Please try again later.` If the account has MFA, the SMS code is sent and only
  `{mfa_required, challenge_token}` comes back (valid 5 min, no cookies yet); finish with `/auth/mfa/verify`
  (401 `That code is wrong or has expired. Please try logging in again.`).
- `login/otp`, `otp/verify`: wrong, expired or reused code → 401 `That OTP is wrong or has expired. Request a new one.` A code is valid 5 minutes, allows 5 attempts and can be used once.
- `otp/verify` returns a `proof_token`: valid **10 minutes**, **single use**, tied to that identifier and
  purpose. `/auth/password/reset` or `/auth/login/proof` spends it (401 `Your mobile verification expired. Please verify your number again.`). `password/reset` ends **every** session and sends a "password changed" SMS (and
  email, if the account has a verified one).
- A sign-in replaces the session in the request's refresh cookie, if it has one.
- `logout` works from the refresh cookie or, failing that, the access token. `logout-all` returns the count only
  in the audit log.

**OTP limits** (Redis): resend wait 30 s (429 `Please wait 30 seconds before requesting another OTP.`); per
destination 10 per hour and 20 per day; per IP 3 per 30 s and 30 per hour (429 `Too many OTP requests. Please try again later.`). For numbers outside India: 5 per hour and 10 per day each, and 300 international SMS per day across
everyone (429 `We can't send OTPs to numbers outside India right now. Please try again later.`). Internal purposes
also use the OTP service: `verify_email`, `change_email`, `remove_email`, `mfa`, `change_phone`, `step_up`,
`admin_login`. SMS goes through MSG91 and email through Resend (both `log` in dev).

**`UserRead`:** `id, full_name, phone, email, email_verified, mfa_enabled, date_of_birth, year_of_birth, gender, address_line1, address_line2, landmark, city, state, state_name, postal_code, country, emergency_contact_name, emergency_contact_phone, photo_url, created_at`. `state` is a state code for India (`state_name` is its name);
outside India both are the text as written. `photo_url` is `/api/v1/me/photo?v=<version>` or null.
**`MeRead`** = `UserRead` + `mfa_method` (the default method, `"sms"` or null), `mfa_methods[]`,
`dentist_profile` (a `DentistProfileRead`, or null) and `workspaces[]` (`{clinic_id, clinic_name, role}`).
Only SMS is implemented as a second factor.

## 4. Account (`/me`, signed in)

| Method | Path                          | Body → Response                                                              | Used |
| ------ | ----------------------------- | ----------------------------------------------------------------------------- | ---- |
| POST   | `/me/password`              | `{current_password, new_password}` → 204                                   | yes  |
| POST   | `/me/email/change-start`    | none → 204 (SMS code to your phone)                                          | yes  |
| POST   | `/me/email`                 | `{email, otp_code?}` → 204                                                 | yes  |
| POST   | `/me/email/verify`          | `{code}` → 204                                                             | yes  |
| POST   | `/me/email/remove`          | none → 204 (SMS code to your phone)                                          | yes  |
| DELETE | `/me/email`                 | `{otp_code}` → 204                                                         | yes  |
| POST   | `/me/mfa/start`             | none → 204 (SMS code to your phone)                                          | yes  |
| POST   | `/me/mfa`                   | `{code}` → 204                                                             | yes  |
| DELETE | `/me/mfa`                   | `{password}` → 204                                                         | yes  |
| GET    | `/me/sessions`              | → `[{id, created_at, last_seen_at, auth_method, ip, user_agent, current}]` | yes  |
| DELETE | `/me/sessions/{session_id}` | → 204; 404 `Session not found`                                             | yes  |

- `POST /me/password`: wrong current password → 401 `Enter your current password to continue.` On success it
  ends **all** sessions, **including this one**, and sends a "password changed" alert; sign in again.
- **Email, first time** (no verified email yet): `POST /me/email {email}` stores it unverified and emails a code;
  `POST /me/email/verify {code}` verifies it. 409 `This email is already in use by another account.` if another
  account has it verified.
- **Replacing a verified email:** `POST /me/email/change-start`, then `POST /me/email {email, otp_code}` with the
  SMS code (without it: 401 `Confirm your identity to change your email.`). The new address waits (5 min) until
  `POST /me/email/verify {code}` with the code emailed to it; the old one stays until then. Re-sending the same
  new address needs no second SMS code.
- **Removing an email:** `POST /me/email/remove` (SMS code) then `DELETE /me/email {otp_code}`.
- **MFA:** `POST /me/mfa/start` (SMS code) → `POST /me/mfa {code}` turns it on. `DELETE /me/mfa {password}` turns
  it off; `password` is optional in the schema but the server requires it (401 `Enter your current password to continue.`).
- `GET /me/sessions` lists live sessions, newest activity first. `auth_method` is `signup`, `password`, `otp` or
  `mfa`.

## 5. Profile (`/me`, signed in)

| Method | Path                                 | Body → Response                                                                  | Used              |
| ------ | ------------------------------------ | --------------------------------------------------------------------------------- | ----------------- |
| PATCH  | `/me`                              | `ProfileUpdateRequest` → `MeRead`                                            | yes               |
| PUT    | `/me/photo`                        | multipart `file` → `MeRead`                                                  | yes               |
| DELETE | `/me/photo`                        | none → `MeRead`                                                                | yes               |
| GET    | `/me/photo`                        | → the JPEG (404 `No profile photo`); `Cache-Control: private, max-age=86400` | via `photo_url` |
| GET    | `/me/address/pincode/{pin}`        | → `PincodeInfo`                                                                | yes               |
| GET    | `/me/address/reverse?lat=&lng=`    | → `AddressGuess`                                                               | yes               |
| GET    | `/me/dentist-profile`              | → `DentistProfileRead`; 404 `No dentist profile yet`                         | yes               |
| PUT    | `/me/dentist-profile`              | `{council, registration_no, registration_year}` → `DentistProfileRead`       | yes               |
| PATCH  | `/me/dentist-profile/details`      | `{about, languages}` → `DentistProfileRead`                                  | yes               |
| PUT    | `/me/dentist-profile/items/{kind}` | `{items: [...]}` → `DentistProfileRead`                                      | yes               |

**`PATCH /me` replaces every personal field**, so send them all; an omitted field becomes empty (`country`
defaults to `IN`). `ProfileUpdateRequest`: `full_name` (1–200, required), `date_of_birth` or `year_of_birth`
(1900–2100; a date sets the year; the date can't be in the future or before 1900), `gender`
(`female|male|other|undisclosed`), `address_line1` (≤200), `address_line2` (≤200), `landmark` (≤100), `city`
(≤100), `state` (≤100), `postal_code` (≤10), `country` (ISO-2, default `IN`), `emergency_contact_name` (≤200),
`emergency_contact_phone`. Rules (422):

- The address is all-or-nothing: either nothing, or flat/house (`address_line1`), city, state and PIN/postal code
  all filled (`Add the flat / house, city ... to complete your address, or clear the address`).
- India: `state` must be a code from `/reference/indian-states` (stored upper-case) and the PIN 6 digits
  (`^[1-9][0-9]{5}$`). Elsewhere: any state text and a valid postal code.
- The emergency contact is a name **and** a phone, or neither.
- Mobile, email and password change only through their own endpoints.

**Photo:** `PUT` accepts JPEG, PNG or WebP up to **10 MB** (422 `upload_rejected`: `Photos can be up to 10 MB.`,
`Upload a photo (JPG, PNG or WebP).`, `We couldn't read that image. Try another photo.`). It is centre-cropped to
**512×512** and stored as JPEG without EXIF. A new photo clears any FMD "photo hidden" decision.

**Address lookups** (30 per 10 minutes per user, 429 `Too many address lookups. Wait a few minutes, or type it in.`; provider failure → 503 `We couldn't look that up right now. Please fill in the address yourself.`):

- `pin`: `^[1-9][0-9]{5}$`. `PincodeInfo` = `{source, postal_code, city, state, localities[]}`; `state` is a state
  code, `localities` are post-office names (suggestions for address line 2). Unknown PIN → 404 `We don't know that PIN code. Check it, or fill in the address.` Source India Post; cached 30 days.
- `lat` −90..90, `lng` −180..180. `AddressGuess` = `{source, country, state, city, address_line2, postal_code}`
  (each may be null; the flat/house number is never guessed; the location is not stored). `source` is
  `openstreetmap`, `google` or `log`; show "Location data © OpenStreetMap contributors" for `openstreetmap`.
  Cached about a day on an ~11 m grid.

**Dentist profile**

- `PUT /me/dentist-profile`: `council` = a code from `/reference/dental-councils` (any case, stored upper-case;
  422 `Choose your State Dental Council from the list`), `registration_no` (1–50), `registration_year`
  (1900–2100, not in the future: `Registration year can't be in the future`). A patient who calls it becomes a
  dentist. Changing the council or number on an existing profile resets verification to `unverified`; it is
  refused with 409 `Your registration is being reviewed. You can change it once the review ends.` while a case is
  `submitted` or `in_review`, and 409 `This registration number is already verified or under review on another FMD account...` if another account holds it.
- `PATCH .../details`: `about` (≤1500, blank becomes null) and `languages` (≤15 codes from `/reference/languages`,
  repeats dropped; else 422 `Search for each language and pick it from the suggestions`). Send both. A changed
  About clears any "about hidden" decision.
- `PUT .../items/{kind}`, `kind` ∈ `practice_area | treatment | award | membership | experience`: **replaces the
  whole section** with the ordered list. Each entry is `{id?, code?, title?, organisation?, city?, start_year?, end_year?}` (`code` ≤40, `title` ≤200, `organisation` ≤200, `city` ≤100, years 1900–2100 and not in the
  future). Limits: practice_area 10, treatment 60, award 30, membership 30, experience 30 (400 `<Section>: add up to N.`; duplicate codes → 400 `each one can only be added once`). Per kind:
  - `practice_area`: `code` from `/reference/practice-areas` (400 `choose an area from the list`).
  - `treatment`: `code` from `/reference/treatments`, **or** a free `title` of 3–100 chars.
  - `award`: `title` (≥2), optional `organisation`, `start_year` = year received.
  - `membership`: `title` (≥2), optional `start_year`.
  - `experience`: `title` (≥2), `organisation` and `start_year` required, optional `city`, `end_year` (not before
    start).
    Send an existing entry's `id` (or its `code`) to keep it: that way an entry FMD hid **stays hidden**.
    Errors read `<Section>, entry N: <message>`.

**`DentistProfileRead`:** `public_id` (`FMD-D-xxxxxxxx`), `council`, `registration_no`, `registration_year`,
`full_name_on_certificate`, `renewal_valid_until`, `verification_status` (`unverified|pending|verified|rejected`),
`verified_at`, `listed_at`, `degrees[]`, `specialties[]` (names of verified MDS specialties),
`experience_years`, `specialist_years` (both null until verified), `about`, `about_hidden_reason`, `languages[]`
(codes), `photo_hidden_reason`, `practice_areas[]`, `treatments[]`, `awards[]`, `memberships[]`, `experience[]`,
`suspended_reason`, `completeness {percent, missing[]}`.

- `DentistDegreeRead`: `{degree BDS|MDS, specialty (MDS code or null), specialty_name, institute, year}`.
- `ProfileItemRead`: `{id, kind, code, label, title, organisation, city, start_year, end_year, hidden_reason}`;
  `label` is the fixed-list name for a code, otherwise what the dentist typed.
- Completeness is 7 equal checks: profile photo, verified registration, About of ≥50 characters, an area of
  practice, ≥3 treatments, a language, an experience entry.
- `experience_years` = this year − the **verified** registration year; `specialist_years` = this year − the
  earliest MDS year. Both are null unless the dentist is verified.

## 6. Dentist verification (`/me/verification`, signed in)

Every call except the file download returns a full **`VerificationState`**: `{case, requirements[{key, label, done}], can_edit, can_submit, identity_attempts_left, identity_test_mode, identity_manual}`. `case` is the open
case, else the latest, else null.

| Method | Path                                     | Body                                                | Used |
| ------ | ---------------------------------------- | --------------------------------------------------- | ---- |
| GET    | `/me/verification`                     | none                                                | yes  |
| POST   | `/me/verification`                     | none (opens a case, or returns the open one)        | yes  |
| PATCH  | `/me/verification`                     | `CaseUpdate`                                      | yes  |
| POST   | `/me/verification/qualifications`      | `QualificationCreate`                             | yes  |
| PATCH  | `/me/verification/qualifications/{id}` | `QualificationUpdate`                             | yes  |
| DELETE | `/me/verification/qualifications/{id}` | none                                                | yes  |
| POST   | `/me/verification/documents`           | multipart `kind`, `file`, `qualification_id?` | yes  |
| DELETE | `/me/verification/documents/{id}`      | none                                                | yes  |
| GET    | `/me/verification/documents/{id}/file` | none → the file                                    | yes  |
| POST   | `/me/verification/submit`              | `{consent: true}`                                 | yes  |
| POST   | `/me/verification/identity`            | none → `{url}`                                   | yes  |
| POST   | `/me/verification/identity/refresh`    | none                                                | yes  |

**Rules**

- A case is editable only while `draft` or `needs_info` (`can_edit`); otherwise 409 `Your documents are with our team. You can change them if we ask.` Lifecycle: `draft → submitted → in_review → approved | rejected | needs_info`; `needs_info` is editable and shows `decision_note`. Editing before `POST /me/verification` →
  404 `Start verification first.`; starting without a dentist profile → 409 `Create your dentist profile first.`
- A verified dentist's new case starts with their verified degrees carried over (`carried_over: true`, no new
  certificate needed, cannot be edited or removed).
- `CaseUpdate`: `registration_type` `permanent` (default) | `provisional`; `registration_valid_until` (date or
  null); `hpr_id`, `dci_id` (≤30, free text); `name_differs` (bool); `name_on_documents` (≤200). If
  `name_differs` is true, `name_on_documents` is required (`Enter the name exactly as it appears on your certificates`); if false it is cleared.
- `QualificationCreate`: `degree` `BDS|MDS`; `specialty` (an MDS code from `/reference/mds-specialties`;
  required for MDS, dropped for BDS: `Choose the specialty of your MDS`); `university` (2–200, tidied);
  `year` (≥1950, not in the future). 409 `You've already added this degree.` for the same degree and specialty.
  `QualificationUpdate`: `{specialty?, university, year}`; the degree itself can't change.
- **Years must add up** (409 with the message): an MDS year must be ≥ 3 years after the BDS year; for a
  `permanent` registration the BDS year can't be after `registration_year`.
- `POST .../documents`: `kind` ∈ `registration_certificate | degree_certificate | name_change_proof | renewal_receipt | other`. A `degree_certificate` needs `qualification_id` of a degree on this case (404 `Add the degree before uploading its certificate.`; not for a carried-over degree). Max **20** documents (409 `That's a lot of files...`). Uploading the same kind again **replaces** the old file (for degree certificates, per
  degree; `other` never replaces). Files: JPEG, PNG, WebP or PDF, ≤10 MB, type checked from the bytes; images are
  re-encoded as JPEG (max 4000 px side, EXIF removed), PDFs are kept as is. Deleted documents are soft-deleted and
  purged later (§14).
- `GET .../documents/{id}/file`: the file; images inline, PDFs as an attachment; `Cache-Control: private, no-store`. Only the owner of the case may fetch it (404 otherwise).
- **Requirements** (`requirements[].key`): `registration` (council, number and year on the profile),
  `registration_certificate`, `bds`, `degree_certificates` (one per listed degree), `degree_years` (one entry per
  year problem), `name_change_proof` (when `name_differs`), `renewal_receipt` (when `registration_valid_until` is
  past), `identity`. `can_submit` = editable and every requirement done.
- `POST .../submit` `{consent: true}` (anything else is 422): 409 `Still needed: <labels>` if a requirement is
  open; 409 `This registration number is already verified or under review on another FMD account...`. On success
  the case becomes `submitted` and the profile `pending`.
- **Identity:** `identity_attempts_left` = `KYC_MAX_ATTEMPTS` (3) − declined/expired checks. `identity_manual`
  (production): staff confirm identity by hand, the requirement counts as done, and `POST .../identity` returns
  409 `Our team confirms your identity by hand. There's nothing to do here.` Otherwise it returns the provider's
  hosted `{url}` (the dentist returns to `/dentist-profile/verify` on the web); 409 if already done or after too
  many checks. `identity_test_mode` is true with the `log` provider (every check passes at once).
  `POST .../identity/refresh` re-reads pending results.
- **Responses:** `CaseRead {id, status, council, registration_no, registration_year, registration_type, registration_valid_until, hpr_id, dci_id, name_differs, name_on_documents, submitted_at, decided_at, decision_code, decision_note, qualifications[], documents[], checks[]}`; `QualificationRead {id, degree, specialty, university, year, verified, carried_over}`; `DocumentRead {id, kind, qualification_id, filename, content_type, size_bytes, created_at}`; `IdentityCheckRead {status pending|approved|declined|in_review|expired, created_at}`.

**Related reference routes** (also in §7): `GET /reference/mds-specialties` (public) and
`GET /reference/colleges?q=` (user, `q` 2–100 charrun s, up to 10 colleges already on verified degrees, most used
first).

### Webhook

| Method | Path                  | Auth      | Notes                                                                                                                                                                                                            |
| ------ | --------------------- | --------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| POST   | `/webhooks/persona` | signature | `Persona-Signature` header is checked (HMAC) → 204. The body is not trusted: the inquiry is re-fetched from Persona. A repeated event id is ignored. Exempt from the origin check. **Not for clients.** |

## 7. Reference lists (`/reference`)

| Method | Path                               | Auth   | Returns                                                                                                             | Used |
| ------ | ---------------------------------- | ------ | ------------------------------------------------------------------------------------------------------------------- | ---- |
| GET    | `/reference/dental-councils`     | public | `[{code, name}]` (32)                                                                                             | yes  |
| GET    | `/reference/indian-states`       | public | `[{code, name}]`, A–Z by name                                                                                    | yes  |
| GET    | `/reference/countries`           | public | `["IN", ...]` ISO-2 codes                                                                                         | yes  |
| GET    | `/reference/practice-areas`      | public | `[{code, name}]` (18)                                                                                             | yes  |
| GET    | `/reference/treatments`          | public | `[{code, name, group}]`                                                                                           | yes  |
| GET    | `/reference/languages?q=&limit=` | public | `[{code, name, native}]`; `q` ≤50, `limit` 1–50 (default 20); without `q`: English plus India's languages | yes  |
| GET    | `/reference/mds-specialties`     | public | `[{code, name}]` (9)                                                                                              | yes  |
| GET    | `/reference/colleges?q=`         | user   | `[string]`                                                                                                        | yes  |

## 8. Find a dentist (`/providers`, public)

Only dentists who are **verified, not suspended and active** are ever listed. Order is by relevance plus a
small profile-quality bonus and a fading "new on FMD" boost; never by payment. Hidden entries, a hidden About and
a hidden photo are never used or shown. Rate limits per IP per minute: search 60, suggest 120, profile 120,
photo 300 (429 `Too many searches. Wait a minute and try again.`).

| Method | Path                             | Query                                                                                                                                                            | Returns                                                        | Used              |
| ------ | -------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------- | ----------------- |
| GET    | `/providers`                   | `q` (≤100), `specialty` (MDS code), `treatment` (code), `language` (ISO 639 code), `sort` `relevance`(default)`\|experience\|name`, `page` 1–500 | `ProviderSearch`                                             | yes               |
| GET    | `/providers/suggest`           | `q` (2–60, required)                                                                                                                                          | `[Suggestion]`                                               | yes               |
| GET    | `/providers/{public_id}`       | `sid` (uuid), `pos` (1–10000), both optional                                                                                                                | `ProviderDetail`                                             | yes               |
| GET    | `/providers/{public_id}/photo` | none                                                                                                                                                             | JPEG, `Cache-Control: public, max-age=600`; 404 `No photo` | via `photo_url` |

- 20 results a page. An unknown `specialty`, `treatment` or `language` is 400 `Unknown specialty` /
  `Unknown treatment` / `Unknown language`. `q` accepts a name, an FMD Dentist ID (finds that dentist or nobody),
  a treatment or a plain-language concern ("bleeding gums"); typos are corrected. It is a match, not a diagnosis.
- `ProviderSearch`: `{items[], total, page, pages, interpreted_as[], corrected_query, relax[], search_id}`.
  `relax[{drop: q|specialty|treatment|language, total}]` is filled **only when `total` is 0**: how many results
  appear without that part. `search_id` is set on **page 1** only.
- `ProviderCard`: `{public_id, name, photo_url, council_name, degrees[] (BDS/MDS), specialties[] (names), experience_years, specialist_years, languages[] (names), practice_areas[] (names), reasons[], new_on_fmd}`.
- `Suggestion`: `{kind: specialty|concern|treatment|practice_area|dentist, label, hint, params, public_id}`.
  Picking a `dentist` opens that profile; anything else runs `params` as a search. Up to 4 dentist names (typos
  allowed) are added when `q` has ≥3 characters.
- `ProviderDetail`: `{public_id, name, has_photo, photo_url, council_name, registration_no, registration_year, degrees[DentistDegreeRead], specialties[], experience_years, specialist_years, about, languages[] (names), practice_areas[] (names), treatments[] (names), awards[], memberships[], experience[] (ProfileItemRead)}`.
  404 `Dentist not found` for an unknown, malformed, unlisted or suspended ID.
- With `sid` and `pos`, an anonymous click is logged (only for a search from the last hour). Search logs hold the
  query (digit runs of 6+ removed), filters, sort and result count, never a user, session or IP; kept 90 days.
- `photo_url` carries `?v=<version>`; it is null when there is no photo or FMD hid it.

## 9. Clinics and invitations

| Method | Path                                          | Auth   | Body → Response                           | Used |
| ------ | --------------------------------------------- | ------ | ------------------------------------------ | ---- |
| POST   | `/clinics`                                  | user   | `ClinicCreate` → 201 `ClinicRead`     | yes  |
| GET    | `/clinics/{id}`                             | member | → `{clinic: ClinicRead, role}`          | yes  |
| PATCH  | `/clinics/{id}`                             | owner  | `ClinicUpdate` → `ClinicRead`         | yes  |
| GET    | `/clinics/{id}/members`                     | member | → `[MemberRead]`                        | yes  |
| PATCH  | `/clinics/{id}/members/{user_id}`           | owner  | `{role?, status?}` → `MemberRead`     | yes  |
| POST   | `/clinics/{id}/invitations`                 | owner  | `{email, role}` → 201 `InviteCreated` | yes  |
| GET    | `/clinics/{id}/invitations`                 | owner  | → `[InviteRead]` (pending)              | yes  |
| DELETE | `/clinics/{id}/invitations/{invitation_id}` | owner  | → 204                                     | yes  |
| GET    | `/invitations/{token}`                      | public | → `InvitePreview`                       | yes  |
| POST   | `/invitations/{token}/accept`               | user   | → `{clinic_id, role}`                   | yes  |

- `ClinicCreate`: `name` (1–200), `city` (1–100), `phone` (valid number), `email?`, `gstin?` (15 chars,
  `^[0-9]{2}[A-Za-z0-9]{13}$`, stored upper-case). **The caller needs a verified email**, else 403 `Verify your email before registering a clinic on Clinic OS.`; a GSTIN already used → 409 `This GSTIN is already registered to another clinic`. The caller becomes the owner.
- `ClinicUpdate`: any of the same fields. A `null` for `name`, `city` or `phone` is ignored. GSTIN is unique (409).
- `ClinicRead`: `{id, name, city, phone, email, gstin, timezone, status, created_at}`.
  `MemberRead`: `{user: {id, full_name, phone, email}, role, status active|deactivated, created_at}`.
- `PATCH members`: `role` (`owner|dentist|receptionist`) and/or `status`; 404 `Member not found`; 409 `A clinic must keep at least one active owner`.
- A clinic you are not an active member of answers **404** `Clinic not found`; a wrong role in your own clinic is
  403 `Your role in this clinic doesn't allow this`.
- `POST invitations`: `{email, role}` → `InviteCreated {id, email, role, expires_at, created_at, url}`. `url` is
  `<CLINIC_OS_URL>/invite/<token>` and the token is **shown only here** (it is also emailed). 409 `This person is already a member of the clinic` if that email's account is an active member. A new invite to the same email
  **replaces** the pending one. Valid 7 days (`INVITE_TTL_DAYS`). `InviteRead`: `{id, email, role, expires_at, created_at}`. Revoking an unknown or non-pending invite is 404 `Invite not found`.
- `GET /invitations/{token}` → `{clinic_name, clinic_city, role, email_hint (like "k****@gmail.com"), expires_at}`; 404 `This invite link is invalid or has expired. Ask the clinic for a new one.` for an unknown,
  used, expired or revoked invite, or an inactive clinic.
- `POST /invitations/{token}/accept`: if your email is verified it must equal the invited one (403 `This invite was sent to k****@gmail.com. Sign in with that email to accept it.`); if you have no email, the invited
  address is attached **unverified**; 403 `That email already belongs to another FMD account. Sign in with it to accept.`; 409 `You are already a member of this clinic`. A deactivated member is reactivated with the invited
  role.

## 10. FMD Admin (`/admin`, staff website only, not for the app)

Sign-in: `POST /admin/auth/login {email, password}` → `{challenge, email_hint}` and a 6-digit code is emailed;
`POST /admin/auth/verify {challenge, code}` → `AdminMe {id, email, full_name}` and the admin cookie. Limits:
30 sign-in attempts per hour per IP; 10 wrong passwords lock the admin 15 minutes (429 `Too many wrong attempts. Try again in 15 minutes.`); wrong login 401 `Wrong email or password.`; an expired challenge 401 `Your sign-in expired. Enter your email and password again.` Admin passwords must be ≥12 characters (enforced when the admin is
created with `scripts/manage_admins.py`). Origin must be in `ADMIN_ORIGINS`.

| Method | Path                                                       | Body / query                                                                                          | Returns                                                           |
| ------ | ---------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| POST   | `/admin/auth/login`                                      | `{email, password (1–128)}`                                                                        | `{challenge, email_hint}`                                       |
| POST   | `/admin/auth/resend`                                     | `{challenge (20–100)}`                                                                             | 204                                                               |
| POST   | `/admin/auth/verify`                                     | `{challenge (20–100), code (6 digits)}`                                                            | `AdminMe` + cookie                                              |
| POST   | `/admin/auth/logout`                                     | none                                                                                                  | 204                                                               |
| GET    | `/admin/me`                                              | none                                                                                                  | `AdminMe` (401 `Sign in to FMD Admin` without a live session) |
| GET    | `/admin/verifications`                                   | `status` `submitted\|needs_info\|approved\|rejected` (default: submitted + in_review), `q` (≤100) | `[CaseSummary]`                                                 |
| GET    | `/admin/verifications/counts`                            | none                                                                                                  | `{to_review, overdue, needs_info, approved, rejected}`          |
| GET    | `/admin/verifications/reasons`                           | none                                                                                                  | `[{code, label}]`                                               |
| GET    | `/admin/verifications/{case_id}`                         | none                                                                                                  | `CaseDetail`                                                    |
| GET    | `/admin/verifications/{case_id}/documents/{document_id}` | `preview` (bool)                                                                                    | the file                                                          |
| POST   | `/admin/verifications/{case_id}/decision`                | `DecisionRequest`                                                                                   | `CaseDetail`                                                    |
| POST   | `/admin/verifications/{case_id}/revoke`                  | `{reason_code, note}`                                                                               | `CaseDetail`                                                    |
| POST   | `/admin/verifications/{case_id}/reopen`                  | `{note}`                                                                                            | `CaseDetail`                                                    |
| GET    | `/admin/dentists`                                        | `q` (≤100), `status` `verified\|not_verified\|suspended\|deactivated`                             | `[DentistSummary]` (≤200, newest first)                        |
| GET    | `/admin/dentists/{user_id}`                              | none                                                                                                  | `DentistAdminDetail`                                            |
| POST   | `/admin/dentists/{user_id}/items/{item_id}/hide`         | `{reason}`                                                                                          | `DentistAdminDetail`                                            |
| POST   | `/admin/dentists/{user_id}/items/{item_id}/unhide`       | none                                                                                                  | `DentistAdminDetail`                                            |
| POST   | `/admin/dentists/{user_id}/{part}/hide`                  | `{reason}`; `part` `about\|photo`                                                                | `DentistAdminDetail`                                            |
| POST   | `/admin/dentists/{user_id}/{part}/unhide`                | none                                                                                                  | `DentistAdminDetail`                                            |
| POST   | `/admin/dentists/{user_id}/{action}`                     | `{reason}`; `action` `suspend\|reinstate\|deactivate\|reactivate`                                  | `DentistAdminDetail`                                            |

- `reason` is 5–300 characters; the dentist is shown it and emailed. `q` on the queue matches the dentist's name,
  registration number, mobile or FMD Dentist ID; on dentists it matches the same, and a query that looks like an
  FMD Dentist ID finds that dentist or nobody. The default queue is oldest first; `approved`/`rejected` are newest
  first, 200 at most. Overdue = submitted more than 36 hours ago.
- `DecisionRequest`: `{decision: approve|needs_info|reject, reason_code?, note? (≤1000), checklist?, corrections[] (≤20)}`. `approve` needs `checklist`; `needs_info` needs `note`; `reject` needs a `reason_code`
  from `/admin/verifications/reasons`: `registration_not_found`, `registration_mismatch`, `registration_lapsed`,
  `documents_not_genuine`, `identity_mismatch`, `duplicate_account`.
  `checklist`: `{registration_confirmed: true, evidence: register_site|certificate_qr|good_standing_letter| council_call, evidence_note? (≤500, required when the evidence is council_call), identity_confirmed: true, bds_confirmed (required when the case has a new BDS), verified_specialties[uuid] (only new MDS degrees on the case), registration_valid_until?}`. `corrections[]`: `{qualification_id, university?, year?}` (not for carried-over
  degrees).
- Approve also 409s if the profile's registration no longer matches the case, or the years don't add up. Only a
  case in `submitted`/`in_review` can be decided (409 `This case was already decided...`). Approving sets the
  profile `verified`, publishes the degrees and verified specialties, and lists the dentist. A `needs_info`
  or `reject` on a dentist who is already verified leaves their badge in place.
- `revoke`: only the dentist's latest approved case while they are verified (409 otherwise). The dentist is
  unlisted and loses the published degrees and specialties. `reopen`: only the dentist's most recent case, and
  only if it was rejected; it goes back to `submitted`.
- Responses: `CaseSummary {id, status, dentist_name, council_name, registration_no, submitted_at, decided_at, reviewer_name, resubmitted, overdue, flags[]}`. `CaseDetail` = `CaseRead` + `staff_checks[{provider, status, liveness_score, face_match_score, document_type, name_on_id, name_match, created_at}]`, `checklist`,
  `dentist_id`, `dentist_public_id`, `dentist_name`, `dentist_phone`, `dentist_email`, `dentist_email_verified`,
  `dentist_since`, `council_name`, `flags[]`, `history[{event, at, by, note}]`, `reviewer_name`, `reason_label`,
  `resubmitted`, `previous_request`, `other_cases[{id, status, submitted_at, decided_at}]`, `can_revoke`,
  `can_reopen`. `DentistSummary {user_id, public_id, name, phone, email, council_name, registration_no, verification_status, suspended, active, joined_at}`. `DentistAdminDetail` = summary + `email_verified, city, has_photo, suspended_at, suspended_reason, profile (DentistProfileRead), public_view (what patients see, or null), cases[], moderation[HistoryItem]`.
- Moderation: `suspend` hides the profile from patients (the dentist can still sign in); `deactivate` blocks the
  account and signs it out everywhere. 409 when the state already matches (`This profile is already suspended.`,
  `That entry isn't hidden.`, and so on).
- Every admin view and action is recorded in the audit log with the admin id; documents are viewed through this
  API only.

## 11. Identifiers

- FMD Dentist ID `public_id`: `FMD-D-` + 8 digits (`^FMD-D-[1-9][0-9]{7}$`; the last digit is a Damm check digit, so a mistyped ID finds no one). Assigned once and never changed.
- Registration numbers are compared in a normalised form; one council + number can be pending or verified on one
  account only.

## 12. Phone number rules

- Stored as E.164; the default region is India (`IN`). Jersey, Guernsey and the Isle of Man count as GB.
- Accepted countries, 50 (`SUPPORTED_REGIONS`): IN NP BD LK BT MV PK; AE SA QA KW OM BH IL TR; US CA MX; GB IE DE
  FR NL BE IT ES PT CH AT SE NO DK PL; SG MY TH ID PH JP KR HK CN AU NZ FJ; ZA KE NG MU BR. The web keeps the
  same list in `client/shared/src/countries.ts`; the OTP allow-list (`OTP_ALLOWED_REGIONS`) defaults to it.
- OTP SMS goes to **mobile** numbers only.
- Source: `server/app/core/phone.py`.

## 13. Uploads

- Size limit `UPLOAD_MAX_BYTES` = 10 MB (also checked from `Content-Length` before reading). Error code
  `upload_rejected`, status 422, messages: `The file is empty.`, `Files can be up to 10 MB. Try a smaller photo or PDF.`, `Upload a photo (JPG, PNG, WebP) or a PDF.`, `We couldn't read that image. Try taking the photo again.`
- Type comes from the file's first bytes, never from the name or `Content-Type`. Images are re-encoded to JPEG
  (EXIF and any hidden data removed; decompression bombs over 50 MP refused); PDFs must start with `%PDF-`.
- Storage is local disk or Google Cloud Storage (`STORAGE_BACKEND`); production uses GCS.

## 14. Background jobs (`server/scripts`)

`manage_admins.py` creates and manages admin accounts. `purge_expired.py` (daily) removes: replaced/removed
verification documents after 30 days, documents of rejected cases after 365 days, ended sessions after 30 days,
and expired or revoked invitations after 90 days; it keeps approved cases' documents, accepted invitations and
the audit log. `purge_search_logs.py` removes search logs older than 90 days. `seed_search_directory.py` loads the
100-dentist Bangalore test directory.

## 15. What the backend does not have

No routes exist for patient **reviews or ratings** (the `review_*` code is the staff review of verification
cases), nor for **appointments, bills, patients, tasks, schedules, chats, payments, notifications, FMD Edge,
following, suppliers**, change of phone number, or account deletion. The app's versions of those run only in demo
mode (`DemoBackend`); see `docs/07-roadmap.md`.

## 16. Settings that change behaviour (env vars, `server/app/core/config.py`)

| Setting                                                                                                              | Default                                   | Effect                                                                                                                         |
| -------------------------------------------------------------------------------------------------------------------- | ----------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| `APP_ENV`                                                                                                          | `local`                                 | `local`, `test`, `staging`, `production`; production forbids `log` providers and needs `PROXY_SECRET`, GCS storage |
| `SECRET_KEY`                                                                                                       | required (≥32)                           | signs access tokens and OTP hashes                                                                                             |
| `ACCESS_TOKEN_MINUTES` / `SESSION_IDLE_DAYS` / `SESSION_ABSOLUTE_DAYS`                                         | 15 / 14 / 60                              | session lifetimes                                                                                                              |
| `REFRESH_REUSE_GRACE_SECONDS`                                                                                      | 30                                        | grace for a re-used refresh token                                                                                              |
| `COOKIE_DOMAIN`, `COOKIE_SECURE`                                                                                 | none, true                                | cookie scope                                                                                                                   |
| `ALLOWED_ORIGINS`, `ADMIN_ORIGINS`, `CORS_ORIGINS`                                                             | localhost:3000-3002, localhost:3002, none | origin check and CORS                                                                                                          |
| `OTP_TTL_MINUTES`, `OTP_MAX_ATTEMPTS`, `OTP_RESEND_SECONDS`                                                    | 5, 5, 30                                  | OTP code                                                                                                                       |
| `OTP_HOURLY_LIMIT`, `OTP_DAILY_LIMIT`, `OTP_IP_BURST_LIMIT`, `OTP_IP_BURST_SECONDS`, `OTP_IP_HOURLY_LIMIT` | 10, 20, 3, 30, 30                         | OTP rate limits                                                                                                                |
| `OTP_INTL_HOURLY_LIMIT`, `OTP_INTL_DAILY_LIMIT`, `OTP_INTL_GLOBAL_DAILY_LIMIT`                                 | 5, 10, 300                                | non-Indian numbers                                                                                                             |
| `PROOF_TTL_MINUTES`, `MFA_CHALLENGE_TTL_MINUTES`                                                                 | 10, 5                                     | proof and MFA challenge tokens                                                                                                 |
| `LOGIN_MAX_FAILURES`, `LOGIN_LOCKOUT_MINUTES`, `LOGIN_IP_HOURLY_LIMIT`                                         | 10, 15, 100                               | password login                                                                                                                 |
| `ADMIN_SESSION_HOURS`, `ADMIN_SESSION_IDLE_MINUTES`, `ADMIN_PASSWORD_MIN_LENGTH`                               | 12, 60, 12                                | admin sessions                                                                                                                 |
| `INVITE_TTL_DAYS`                                                                                                  | 7                                         | clinic invitations                                                                                                             |
| `UPLOAD_MAX_BYTES`                                                                                                 | 10 MB                                     | uploads                                                                                                                        |
| `SMS_PROVIDER` / `EMAIL_PROVIDER`                                                                                | `log`                                   | `msg91` / `resend` for real delivery                                                                                       |
| `KYC_PROVIDER`, `KYC_MAX_ATTEMPTS`                                                                               | `log`, 3                                | `persona` or `manual` (production); identity checks                                                                        |
| `GEOCODER`                                                                                                         | `nominatim`                             | `google` or `log`                                                                                                          |
| `PROXY_SECRET`, `TRUSTED_PROXY_HOPS`                                                                             | none, 0                                   | real client IP behind Vercel, Render or Caddy                                                                                  |
| `RETENTION_*`                                                                                                      | 30, 365, 30, 90 days                      | purge periods (§14)                                                                                                           |

Deployment is one VM with Docker Compose behind Caddy (`deploy/vm/`, `docs/deploy.md` in `main-websie`).
