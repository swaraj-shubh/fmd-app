# Backend reference, `staging` branch (`../main-websie/server`)

Every API the **staging** backend has, what each one does, who may call it, what to send, what comes back, and the
rules behind it. Written from the source code of `main-websie`, branch `staging`, commit `1cc8baa`.

- **348 routes**, all under **`/api/v1`** (the earlier `main` had 89; that version is in
  [09-backend-reference.md](09-backend-reference.md)).
- **How it was made.** The route tables ("Who", "Send", "Get back") and the shapes are generated from the server's own
  route and schema definitions, so names, types and limits match the code. The rules were written by reading the route files
  and services. It was **not** tested against a running server. If this file and the code disagree, the code wins.
- FastAPI, PostgreSQL, Redis, optional Typesense for search.

**Contents**

1. [How requests work](#1-how-requests-work)
2. [Who can do what in a clinic](#2-who-can-do-what-in-a-clinic)
3. [Auth and health](#3-auth-and-health)
4. [Account and deletion](#4-account-and-deletion)
5. [Profile, address and dentist profile](#5-profile-address-and-dentist-profile)
6. [Dentist verification](#6-dentist-verification)
7. [Reference lists](#7-reference-lists)
8. [Find a dentist and public clinic pages](#8-find-a-dentist-and-public-clinic-pages)
9. [Patient booking](#9-patient-booking)
10. [The patient's own records and payments](#10-the-patients-own-records-and-payments)
11. [Notifications](#11-notifications)
12. [Feed](#12-feed)
13. [Clinic: registration, profile, listing](#13-clinic-registration-profile-listing)
14. [Clinic: team and invitations](#14-clinic-team-and-invitations)
15. [Clinic: calendar and appointments](#15-clinic-calendar-and-appointments)
16. [Clinic: the visit workspace](#16-clinic-the-visit-workspace)
17. [Clinic: patients and clinical records](#17-clinic-patients-and-clinical-records)
18. [Clinic: treatment plans](#18-clinic-treatment-plans)
19. [Clinic: tests](#19-clinic-tests)
20. [Clinic: prescriptions](#20-clinic-prescriptions)
21. [Clinic: billing and follow-ups](#21-clinic-billing-and-follow-ups)
22. [Clinic: online payments](#22-clinic-online-payments)
23. [Clinic: menu counts, privacy requests, audit log](#23-clinic-menu-counts-privacy-requests-audit-log)
24. [FMD Admin](#24-fmd-admin)
25. [Background jobs, events and messages](#25-background-jobs-events-and-messages)
26. [Settings](#26-settings)
27. [What changed since the old backend, and what it means for the app](#27-what-changed-since-the-old-backend-and-what-it-means-for-the-app)

**Reading the tables and shapes**

- `*` after a name = optional. `?` after a type = can be null. `[]` = a list. `=x` = the default.
- `?`…`` in "Send" is the query string; a plain name such as `BillCreate` is the JSON body (its shape is listed under
  the table); `form:` is `multipart/form-data`.
- "Get back" is 200 unless a number is shown. 204 = no body.
- **Money:** a field ending `_paise` is in paise. `fee`, `discount`, `insurer`, `price`, `total` and other money fields
  without `_paise` (price list, plans, bill lines you send) are in **whole rupees**.
- Dates are `YYYY-MM-DD`; times of appointments are UTC timestamps. The clinic's timezone is `Asia/Kolkata`.

## 1. How requests work

- **Sessions are cookies.** Sign-in sets `fmd_access` (a JWT, valid 15 min) and `fmd_refresh` (opaque, 60 days at most).
  Both are `HttpOnly`, `SameSite=Lax`, `Secure`. `Authorization: Bearer <access>` also works on every request, but
  **`/auth/refresh` reads only the cookie**.
- **Session life:** 14 days idle, 60 days at most. Each request checks the session row, so ending a session works at once.
- **Refresh rotation:** every refresh returns a new refresh cookie and retires the old one. The old one used again within
  30 s gets only a new access cookie; later than that it is treated as stolen and the session is revoked (401). Never run
  two refreshes at once.
- **Origin check on every POST, PUT, PATCH and DELETE:** `Origin` (or `Referer`) must be in `ALLOWED_ORIGINS`
  (`ADMIN_ORIGINS` for `/admin/*`), else **403** `Request origin not allowed`. A request with no Origin is refused too,
  except when `APP_ENV` is `local` or `test`. Only `/webhooks/*` is exempt. **This blocks a native app on staging and
  production** unless it sends an allowed origin or the backend adds an exemption.
- **An account scheduled for deletion** gets **423** `account_deletion_scheduled` on every signed-in route except
  `/auth/me`, `/auth/logout` and `/me/deletion*`.
- **FMD Admin** has its own cookie `fmd_admin_session` (12 h, 60 min idle). User sessions never work on `/admin/*`.
- **Errors** the server raises: `{"error": {"code", "message", "details"?}}`. Show `message` as written. `details` is new:
  extra machine-readable data (the feed checker's flags use it).

| Status | `code` | When |
| --- | --- | --- |
| 400 | `bad_request` | A rule was broken |
| 401 | `unauthorized` | Not signed in, wrong password or code |
| 403 | `forbidden` | Your role doesn't allow it, origin refused, not verified |
| 404 | `not_found` | Missing, or not yours to know about |
| 409 | `conflict` | The current state doesn't allow it |
| 422 | `upload_rejected` | A file failed the checks |
| 422 | *(FastAPI)* | The body failed validation: `{"detail": [{"loc", "msg", "type"}]}` |
| 423 | `account_deletion_scheduled` | The account is waiting to be deleted |
| 429 | `too_many_requests` | A rate limit or lockout |
| 503 | `service_unavailable` | An outside service (maps, SMS, payments) failed |

- **Phones** are stored as E.164. Typed without `+` they are read as Indian. New numbers must be valid and from one of 50
  countries: IN NP BD LK BT MV PK AE SA QA KW OM BH IL TR US CA MX GB IE DE FR NL BE IT ES PT CH AT SE NO DK PL SG MY TH
  ID PH JP KR HK CN AU NZ FJ ZA KE NG MU BR.
- **Passwords:** 8 to 128 characters with a lowercase letter, an uppercase letter, a number and a special character.
- **Uploads:** 10 MB (JPG, PNG, WebP, and PDF where documents are taken). The type is read from the bytes. Images are
  re-encoded, which removes EXIF and location. Clinic video: 400 MB.
- **Downloads:** private documents come with `Cache-Control: private, no-store`; images and videos show inline, PDFs always
  download. With cloud storage a video answers **307** to a signed link valid 15 minutes.
- **Swagger** is at `/docs` (off in production); the schema is at `/openapi.json`.

## 2. Who can do what in a clinic

The "Who" column shows a **permission** for clinic routes. You need an **active** link to the clinic that grants one of
those listed. No active link: 404 `Clinic not found`. A link without the permission: 403 `Your role in this clinic doesn't
allow this`. `GET /clinics/{clinic_id}` returns your `permissions[]`; build menus from that list, not from the role.

| Permission | Allows | Owner | Associate dentist | Consultant dentist | Front desk |
| --- | --- | --- | --- | --- | --- |
| `clinic.view` | home, profile, team list | yes | yes | yes | yes |
| `clinic.edit` | details, hours, treatments, photos, logo | yes | - | - | yes |
| `clinic.location` | address and map pin | yes | - | - | - |
| `verification.manage` | documents and video for FMD | yes | - | - | - |
| `team.manage` | invite, change roles, end links | yes | - | - | - |
| `schedule.all` | everyone's calendar, chairs, requests | yes | - | - | yes |
| `schedule.own` | one's own calendar | yes | yes | yes | - |
| `patients.all` | every patient, with clinical records | yes | yes | - | - |
| `patients.own` | only patients one has seen | - | - | yes | - |
| `patients.contact` | register patients, contact details, visits | yes | - | - | yes |
| `rx.write` | write prescriptions | yes | yes | yes (own patients) | - |
| `billing.collect` | make bills, take payments, follow-up calls | yes | - | - | yes |
| `money.view` | totals and reports | yes | - | - | - |
| `money.manage` | price list, void, credit notes, payment account | yes | - | - | - |
| `privacy.manage` | answer patients' data requests | yes | - | - | - |
| `audit.view` | the audit log | yes | - | - | - |
| `content.draft` | write feed posts for the clinic | yes | - | - | yes |
| `content.publish` | publish them, accept collabs | yes | - | - | - |

Roles are `owner`, `dentist` (with an engagement, `associate` or `consultant`) and `receptionist` (front desk). A link's
status is `invited`, `requested`, `active` or `ended`; only `active` grants anything. Other "Who" values: `public` = no
sign-in; `user` = any signed-in person; `admin` = FMD Admin session; `signature` = a provider's signed webhook.

## 3. Auth and health

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/health` | public | - | `map<string>` | `{"status":"ok"}` after a database check |
| **POST** `/auth/otp` | public | `OtpRequest` | 204 | Sends a 6-digit code to a mobile or a verified email |
| **POST** `/auth/otp/verify` | public | `OtpVerifyRequest` | `ProofResponse` | Checks a reset-password code and returns a proof token |
| **POST** `/auth/register` | public | `RegisterRequest` | 201 `UserRead` | Creates the account and signs in (cookies) |
| **POST** `/auth/login/password` | public | `PasswordLoginRequest` | `UserRead` | Signs in, or answers `{mfa_required: true, challenge_token}` when MFA is on |
| **POST** `/auth/mfa/verify` | public | `MfaVerifyRequest` | `UserRead` | Second step of an MFA sign-in |
| **POST** `/auth/login/otp` | public | `OtpLoginRequest` | `UserRead` | Signs in with a code |
| **POST** `/auth/login/proof` | public | `ProofLoginRequest` | `UserRead` | Signs in with a proof token |
| **POST** `/auth/password/reset` | public | `PasswordResetRequest` | 204 | Sets a new password; ends every session |
| **POST** `/auth/refresh` | public | - | 204 | Rotates the session from the refresh cookie; 401 and cleared cookies if it is dead |
| **POST** `/auth/logout` | public | - | 204 | Ends this session |
| **POST** `/auth/logout-all` | user | - | 204 | Ends every session |
| **GET** `/auth/me` | user | - | `MeRead` | Who am I, with dentist profile, clinics and any pending deletion |

**Shapes**

- **`OtpRequest`**: `identifier: string (≥1 ch, ≤320 ch); purpose*: signup|login|reset_password="signup"`
- **`OtpVerifyRequest`**: `identifier: string (≥1 ch, ≤320 ch); purpose: "reset_password"; code: string (/^[0-9]{6}$/)`
- **`ProofResponse`**: `proof_token: string`
- **`RegisterRequest`**: `full_name: string (≥1 ch, ≤200 ch); phone: string; password: string (≥8 ch, ≤128 ch); otp: string (/^[0-9]{6}$/); marketing_opt_in*: bool=false; accept_terms: true; age_confirmed: true; account_type*: patient|dentist="patient"`
- **`PasswordLoginRequest`**: `login: string (≥1 ch, ≤320 ch); password: string (≤128 ch)`
- **`MfaVerifyRequest`**: `challenge_token: string (≥20 ch, ≤100 ch); code: string (/^[0-9]{6}$/)`
- **`OtpLoginRequest`**: `identifier: string (≥1 ch, ≤320 ch); code: string (/^[0-9]{6}$/)`
- **`ProofLoginRequest`**: `identifier: string (≥1 ch, ≤320 ch); proof_token: string (≥20 ch, ≤100 ch)`
- **`PasswordResetRequest`**: `identifier: string (≥1 ch, ≤320 ch); proof_token: string (≥20 ch, ≤100 ch); new_password: string (≥8 ch, ≤128 ch)`
- **`UserRead`**: `id: uuid; full_name: string; phone: string; email: string?; email_verified: bool; mfa_enabled: bool; date_of_birth*: date?; year_of_birth: int?; gender: string?; address_line1*: string?; address_line2*: string?; landmark*: string?; city: string?; state*: string?; state_name*: string?; postal_code*: string?; country*: string="IN"; emergency_contact_name*: string?; emergency_contact_phone*: string?; photo_url*: string?; created_at: date-time`
- **`MeRead`**: `id: uuid; full_name: string; phone: string; email: string?; email_verified: bool; mfa_enabled: bool; date_of_birth*: date?; year_of_birth: int?; gender: string?; address_line1*: string?; address_line2*: string?; landmark*: string?; city: string?; state*: string?; state_name*: string?; postal_code*: string?; country*: string="IN"; emergency_contact_name*: string?; emergency_contact_phone*: string?; photo_url*: string?; created_at: date-time; mfa_method: string?; mfa_methods: string[]; dentist_profile: DentistProfileRead?; workspaces: WorkspaceSummary[]; deletion_scheduled_for*: date-time?`
- **`WorkspaceSummary`**: `clinic_id: uuid; clinic_name: string; role: owner|dentist|receptionist`

**Rules**

- `identifier` / `login`: a phone or an email. Only a **verified** email signs in.
- **Send OTP.** `signup` needs a new number (409 `An account with this mobile number already exists. Sign in instead.`);
  `login` and `reset_password` need an account (404 `No FMD account uses this mobile number. Register instead.`). SMS goes
  only to mobile numbers (400 `We can only send an OTP to a mobile number.`).
- **Code:** 6 digits, 5 minutes, 5 tries, one use. Wrong: 401 `That OTP is wrong or has expired. Request a new one.`
- **OTP limits:** 30 s between sends; 10 an hour and 20 a day per number; 3 per 30 s and 30 an hour per IP. Outside India:
  5 an hour, 10 a day, 300 a day for everyone together.
- **Register** checks the number is free, checks the code, creates the account, records consents and signs in.
  `account_type: "dentist"` also creates a dentist profile and opens a verification case. **New:** invites waiting for that
  mobile are picked up. A clinic's team invite becomes an in-app invite (see `/me/clinic-links`), and patient invites are
  marked as claimed.
- **Password login:** 401 `Incorrect mobile number, email or password`. 10 wrong tries lock it for 15 minutes (429), but an
  OTP login still works. 100 tries an hour per IP.
- **MFA** is SMS only. The challenge lasts 5 minutes and no cookies are set until `/auth/mfa/verify`.
- **Proof token:** 10 minutes, one use. A password reset ends every session and sends an alert.
- `MeRead.workspaces` lists the clinics you are active in. `deletion_scheduled_for` (new) is set while the account waits to
  be deleted.

## 4. Account and deletion

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **POST** `/me/password` | user | `PasswordChangeRequest` | 204 | Changes the password; **ends every session, this one too** |
| **POST** `/me/email/change-start` | user | - | 204 | SMS code to your phone, needed before replacing a verified email |
| **POST** `/me/email` | user | `EmailAddRequest` | 204 | Adds or replaces your email; a code is emailed |
| **POST** `/me/email/verify` | user | `EmailVerifyRequest` | 204 | Confirms the emailed code |
| **POST** `/me/email/remove` | user | - | 204 | SMS code to your phone, needed before removing the email |
| **DELETE** `/me/email` | user | `EmailRemoveRequest` | 204 | Removes the email with that code |
| **POST** `/me/mfa/start` | user | - | 204 | SMS code to turn MFA on |
| **POST** `/me/mfa` | user | `MfaEnableRequest` | 204 | Turns MFA on |
| **DELETE** `/me/mfa` | user | `MfaDisableRequest` | 204 | Turns MFA off; needs the password |
| **GET** `/me/sessions` | user | - | `SessionRead[]` | Your live sessions, newest activity first |
| **DELETE** `/me/sessions/{session_id}` | user | - | 204 | Ends one session |
| **GET** `/me/deletion` | user | - | `DeletionPreview` | **New.** What deleting would do, what blocks it, and any request already made |
| **POST** `/me/deletion/code` | user | - | 204 | **New.** SMS code to confirm deletion |
| **POST** `/me/deletion` | user | `DeletionStart` | 201 `DeletionRequestRead` | **New.** Schedules the deletion |
| **DELETE** `/me/deletion` | user | - | 204 | **New.** "Keep my account" |

**Shapes**

- **`PasswordChangeRequest`**: `current_password: string (≤128 ch); new_password: string (≥8 ch, ≤128 ch)`
- **`EmailAddRequest`**: `email: email; otp_code*: string (/^[0-9]{6}$/)?`
- **`EmailVerifyRequest`**: `code: string (/^[0-9]{6}$/)`
- **`EmailRemoveRequest`**: `otp_code: string (/^[0-9]{6}$/)`
- **`MfaEnableRequest`**: `code: string (/^[0-9]{6}$/)`
- **`MfaDisableRequest`**: `password*: string (≤128 ch)?`
- **`SessionRead`**: `id: uuid; created_at: date-time; last_seen_at: date-time; auth_method: string; ip: string?; user_agent: string?; current*: bool=false`
- **`DeletionPreview`**: `blockers: Blocker[]; is_dentist: bool; signed_clinical_records: bool; clinic_staff*: bool=false; clinical_retention_years*: int=5; clinics_holding_records: ClinicHolding[]; upcoming_fmd_visits: int; grace_days: int; request: DeletionRequestRead?`
- **`Blocker`**: `code: sole_owner|upcoming_appointments; message: string; clinic_id*: uuid?; clinic_name*: string?; count*: int?`
- **`ClinicHolding`**: `clinic_id: uuid; clinic_name: string`
- **`DeletionStart`**: `otp: string (/^\d{6}$/); reason*: not_using|privacy|too_many_messages|found_another_app|duplicate_account|other?; details*: string (≤500 ch)?; ask_clinics*: bool=false`
- **`DeletionRequestRead`**: `reference: string; status: string; scheduled_for: date-time?; created_at: date-time; blockers*: Blocker[]=[]; forwarded_to*: string[]=[]`

**Rules**

- Wrong current password: 401 `Enter your current password to continue.`
- **First email:** `POST /me/email {email}`, then `verify {code}`. **Replacing a verified one:** `change-start`, then
  `POST /me/email {email, otp_code}`, then `verify`; the old one stays until then. 409 `This email is already in use by
  another account.`
- `auth_method` in a session is `signup`, `password`, `otp` or `mfa`.

**Delete my account** (the law it follows is the DPDP Act)

1. `GET /me/deletion` first. `blockers[]` must be empty: `sole_owner` (you are a clinic's only owner) or
   `upcoming_appointments` (patients are booked with you as the dentist). It also lists clinics that hold a patient record
   under your mobile, and your upcoming visits.
2. `POST /me/deletion/code`, then `POST /me/deletion {otp, reason?, details?, ask_clinics?}`. A blocker is 400 with its
   message; a second request is 409 `Your account is already scheduled for deletion.`
3. The account waits **30 days** (`ACCOUNT_DELETION_GRACE_DAYS`). Other devices are signed out, this one stays. A dentist's
   profile disappears from search at once. Every other call answers **423**.
4. `DELETE /me/deletion` cancels it any time before that (404 `Your account isn't scheduled for deletion.`).
5. A daily job then erases the account: sessions, MFA, notifications, profile, photo, posts, comments and likes go. The
   phone number and registration number are freed. Consents and security logs stay, and so does the name of someone who
   signed clinical notes or worked at a clinic.
6. Deleting never removes a **clinic's** record of you. With `ask_clinics: true` each such clinic gets a request to answer
   ([section 23](#23-clinic-menu-counts-privacy-requests-audit-log)).

## 5. Profile, address and dentist profile

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **PATCH** `/me` | user | `ProfileUpdateRequest` | `MeRead` | Saves personal details. **Replaces every field**: send them all |
| **GET** `/me/photo` | user | - | file or plain JSON (see text) | Your photo (JPEG) |
| **PUT** `/me/photo` | user | form: `file: string` | `MeRead` | Sets it; cropped to 512×512 |
| **DELETE** `/me/photo` | user | - | `MeRead` | Removes it |
| **GET** `/me/address/pincode/{pin}` | user | - | `PincodeInfo` | City, state and post offices of an Indian PIN |
| **GET** `/me/address/reverse` | user | ?`lat: num (≥-90, ≤90); lng: num (≥-180, ≤180)` | `AddressGuess` | Address from a location; the location is not stored |
| **GET** `/me/address/search` | user | - | `map<bool>` | **New.** `{"available": bool}`: whether address search can be shown |
| **GET** `/me/address/places` | user | ?`q: string (≥3 ch, ≤120 ch); session: string (/^[A-Za-z0-9-]{8,64}$/)` | `PlaceSuggestion[]` | **New.** Places in India matching what is typed |
| **GET** `/me/address/places/{place_id}` | user | ?`session: string (/^[A-Za-z0-9-]{8,64}$/)` | `PlaceAddress` | **New.** The picked place as address fields and a map pin |
| **GET** `/me/dentist-profile` | user | - | `DentistProfileRead` | Your dentist profile; 404 `No dentist profile yet` |
| **PUT** `/me/dentist-profile` | user | `DentistProfileWrite` | `DentistProfileRead` | Council, registration number and year |
| **PATCH** `/me/dentist-profile/details` | user | `DentistDetailsWrite` | `DentistProfileRead` | About and languages (send both) |
| **PUT** `/me/dentist-profile/items/{kind}` | user | `ProfileItemsWrite` | `DentistProfileRead` | Replaces one whole section; `kind` is `practice_area`, `treatment`, `award`, `membership` or `experience` |

**Shapes**

- **`ProfileUpdateRequest`**: `full_name: string (≥1 ch, ≤200 ch); date_of_birth*: date?; year_of_birth*: int (≥1900, ≤2100)?; gender*: female|male|other|undisclosed?; address_line1*: string (≤200 ch)?; address_line2*: string (≤200 ch)?; landmark*: string (≤100 ch)?; city*: string (≤100 ch)?; state*: string (≤100 ch)?; postal_code*: string (≤10 ch)?; country*: string (≥2 ch, ≤2 ch)="IN"; emergency_contact_name*: string (≤200 ch)?; emergency_contact_phone*: string?`
- **`PincodeInfo`**: `source: log|india_post|openstreetmap|google; postal_code: string; city: string; state: string?; localities*: string[]`
- **`AddressGuess`**: `source: log|india_post|openstreetmap|google; country*: string?; state*: string?; city*: string?; address_line2*: string?; postal_code*: string?`
- **`PlaceSuggestion`**: `place_id: string; main: string; secondary: string`
- **`PlaceAddress`**: `source: log|india_post|openstreetmap|google; address_line1*: string?; address_line2*: string?; locality*: string?; city*: string?; state*: string?; postal_code*: string?; lat*: num?; lng*: num?`
- **`DentistProfileWrite`**: `council: string; registration_no: string (≥1 ch, ≤50 ch); registration_year: int (≥1900, ≤2100)`
- **`DentistDetailsWrite`**: `about*: string (≤1500 ch)?; languages*: string[] (≤15 items)=[]`
- **`ProfileItemsWrite`**: `items: ProfileItemWrite[] (≤60 items)`
- **`ProfileItemWrite`**: `id*: uuid?; code*: string (≤40 ch)?; title*: string (≤200 ch)?; organisation*: string (≤200 ch)?; city*: string (≤100 ch)?; start_year*: int (≥1900, ≤2100)?; end_year*: int (≥1900, ≤2100)?`
- **`DentistProfileRead`**: `public_id: string; council: string?; registration_no: string?; registration_year*: int?; full_name_on_certificate*: string?; renewal_valid_until*: date?; pending_registration*: PendingRegistration?; renewal_due_by*: date?; hidden_for_renewal*: bool=false; verification_status: unverified|pending|verified|rejected; verified_at*: date-time?; listed_at*: date-time?; degrees*: DentistDegreeRead[]=[]; specialties*: string[]=[]; experience_years*: int?; specialist_years*: int?; about*: string?; about_hidden_reason*: string?; languages*: string[]=[]; photo_hidden_reason*: string?; practice_areas*: ProfileItemRead[]=[]; treatments*: ProfileItemRead[]=[]; awards*: ProfileItemRead[]=[]; memberships*: ProfileItemRead[]=[]; experience*: ProfileItemRead[]=[]; suspended_reason*: string?; completeness*: Completeness={"percent": 0, "missing": []}; language_options: LanguageOption[]; council_name: string?`
- **`PendingRegistration`**: `council: string; registration_no: string; registration_year*: int?`
- **`DentistDegreeRead`**: `degree: BDS|MDS; specialty*: string?; institute: string; year: int; specialty_name: string?`
- **`ProfileItemRead`**: `id: uuid; kind: practice_area|treatment|award|membership|experience; code: string?; label: string; title: string?; organisation: string?; city: string?; start_year: int?; end_year: int?; hidden_reason*: string?`
- **`Completeness`**: `percent: int; missing: string[]`
- **`LanguageOption`**: `code: string; name: string; native*: string?`

**Rules**

- **`PATCH /me`:** the address is all or nothing (flat/house, city, state, PIN). In India `state` is a code from
  `/reference/indian-states` and the PIN has 6 digits. The emergency contact is a name **and** a phone, or neither. The date
  of birth can't be in the future. Phone, email and password have their own routes.
- **Address lookups:** 30 per 10 minutes, or 200 for `places`. PIN unknown: 404. Provider down: 503.
- **Address search** works only with `GEOCODER=google` (or `log` in development); otherwise 404 `Address search isn't
  available. Fill in the address yourself.` `session` is a random token of 8 to 64 letters, digits or dashes. Keep the same
  one from the first keystroke to the pick.
- **`PUT /me/dentist-profile`:** `council` from `/reference/dental-councils`. 409 while a case is being reviewed, or if
  another account holds the number.
- **New, for a verified dentist:** changing the registration no longer drops the badge. Patients keep seeing the verified
  one, the new one waits in `pending_registration` on a re-check case, and it replaces the old one when FMD approves. Sending
  the current one back withdraws the change.
- **New, renewal:** once `renewal_valid_until` passes, `renewal_due_by` shows the last day (14 days later) to get a renewal
  approved. After that `hidden_for_renewal` is true: patients can't see the profile and the dentist can't issue
  prescriptions. A renewal already sent in keeps the profile visible.
- **Items:** limits are 10 practice areas, 60 treatments, 30 awards, 30 memberships and 30 experience entries. Send an
  entry's `id` to keep it. Practice areas need a `code`; treatments a `code` or a `title`; experience needs `title`,
  `organisation` and `start_year`.
- **Completeness** is 7 equal checks: photo, verified registration, About of 50+ characters, a practice area, 3+ treatments,
  a language, an experience entry.

## 6. Dentist verification

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/me/verification` | user | - | `VerificationState` | The current case and what is still needed |
| **POST** `/me/verification` | user | - | `VerificationState` | Opens a case, or returns the open one |
| **PATCH** `/me/verification` | user | `CaseUpdate` | `VerificationState` | Registration type, validity, HPR / DCI ids, name on documents |
| **POST** `/me/verification/qualifications` | user | `QualificationCreate` | `VerificationState` | Adds a degree |
| **PATCH** `/me/verification/qualifications/{qualification_id}` | user | `QualificationUpdate` | `VerificationState` | Changes a degree |
| **DELETE** `/me/verification/qualifications/{qualification_id}` | user | - | `VerificationState` | Removes a degree |
| **POST** `/me/verification/documents` | user | form: `kind: registration_certificate\|degree_certificate\|name_change_proof\|renewal_receipt\|id_card\|other; file: string; qualification_id*: uuid?; id_type*: aadhaar_masked\|pan\|voter_id\|passport\|driving_licence?` | `VerificationState` | Uploads a document |
| **DELETE** `/me/verification/documents/{document_id}` | user | - | `VerificationState` | Removes a document |
| **GET** `/me/verification/documents/{document_id}/file` | user | - | file or plain JSON (see text) | Your own document |
| **POST** `/me/verification/submit` | user | `Dentist:SubmitRequest` | `VerificationState` | Sends the case to FMD |
| **POST** `/me/verification/identity` | user | - | `IdentityStart` | Starts the identity check and returns its link |
| **POST** `/me/verification/identity/refresh` | user | - | `VerificationState` | Re-reads the identity result |
| **POST** `/webhooks/persona` | signature | - | 204 | Persona tells FMD an identity result. Not for clients |

**Shapes**

- **`VerificationState`**: `case: CaseRead?; requirements: Dentist:Requirement[]; can_edit: bool; can_submit: bool; identity_attempts_left: int; identity_test_mode*: bool=false; identity_manual*: bool=false`
- **`Dentist:Requirement`**: `key: string; label: string; done: bool`
- **`CaseRead`**: `id: uuid; status: draft|submitted|in_review|needs_info|approved|rejected; council: string?; registration_no: string?; registration_year*: int?; registration_type: string; registration_valid_until: date?; hpr_id: string?; dci_id: string?; name_differs: bool; name_on_documents: string?; submitted_at: date-time?; decided_at: date-time?; decision_code: string?; decision_note: string?; qualifications: QualificationRead[]; documents: Dentist:DocumentRead[]; checks: IdentityCheckRead[]`
- **`QualificationRead`**: `id: uuid; degree: string; specialty: string?; university: string; year: int; verified: bool; carried_over*: bool=false; specialty_name: string?`
- **`Dentist:DocumentRead`**: `id: uuid; kind: registration_certificate|degree_certificate|name_change_proof|renewal_receipt|id_card|other; qualification_id: uuid?; id_type*: aadhaar_masked|pan|voter_id|passport|driving_licence?; filename: string; content_type: string; size_bytes: int; created_at: date-time`
- **`IdentityCheckRead`**: `status: pending|approved|declined|in_review|expired; created_at: date-time`
- **`CaseUpdate`**: `registration_type*: permanent|provisional="permanent"; registration_valid_until*: date?; hpr_id*: string (≤30 ch)?; dci_id*: string (≤30 ch)?; name_differs*: bool=false; name_on_documents*: string (≤200 ch)?`
- **`QualificationCreate`**: `degree: BDS|MDS; specialty*: string?; university: string (≥2 ch, ≤200 ch); year: int (≥1950)`
- **`QualificationUpdate`**: `specialty*: string?; university: string (≥2 ch, ≤200 ch); year: int (≥1950)`
- **`Dentist:SubmitRequest`**: `consent: true`
- **`IdentityStart`**: `url: string`

**Rules**

- **Life of a case:** `draft → submitted → in_review → approved / rejected / needs_info`. It can be changed only while
  `draft` or `needs_info`; otherwise 409 `Your documents are with our team. You can change them if we ask.`
- **Before it can be sent** (`requirements[]`): registration details, registration certificate, BDS, a certificate for each
  degree, years that add up (an MDS at least 3 years after the BDS), proof of name change if `name_differs`, renewal receipt
  if the registration has expired, and identity.
- **Documents:** at most 20. A new file of the same kind replaces the old one, except `other`. `degree_certificate` needs a
  `qualification_id`.
- **New: photo ID.** A document of kind `id_card` with an **`id_type`** (`aadhaar_masked`, `pan`, `voter_id`, `passport`,
  `driving_licence`); without it 400 `Say which photo ID this is.` When `identity_manual` is true (`KYC_PROVIDER=manual`),
  this upload **is the identity requirement**: the case can't be sent without it. It is marked for deletion 30 days after
  approval.
- **Identity with Persona:** `POST .../identity` returns a hosted link; 3 tries. In manual mode it is 409.
- `submit` needs `{consent: true}`; 409 `Still needed: ...` or if another account holds the registration number.
- A verified dentist's new case starts with the verified degrees already on it (`carried_over`).

## 7. Reference lists

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/reference/dental-councils` | public | - | `DentalCouncil[]` | State dental councils |
| **GET** `/reference/indian-states` | public | - | `IndianState[]` | States and codes |
| **GET** `/reference/countries` | public | - | `string[]` | Country codes FMD accepts |
| **GET** `/reference/practice-areas` | public | - | `CatalogOption[]` | Areas of practice |
| **GET** `/reference/treatments` | public | - | `CatalogOption[]` | Treatments, with their group |
| **GET** `/reference/languages` | public | ?`q*: string (≤50 ch)=; limit*: int (≥1, ≤50)=20` | `LanguageOption[]` | Search languages; without `q`, English and India's languages |
| **GET** `/reference/clinic-catalog` | public | - | `ClinicCatalog` | **New.** Clinic types, facilities and photo kinds |
| **GET** `/reference/mds-specialties` | public | - | `Specialty[]` | The MDS specialties |
| **GET** `/reference/colleges` | user | ?`q: string (≥2 ch, ≤100 ch)` | `CollegeOption[]` | **Changed.** Dental colleges on the DCI list, at most 20 |

**Shapes**

- **`DentalCouncil`**: `code: string; name: string`
- **`IndianState`**: `code: string; name: string`
- **`Specialty`**: `code: string; name: string`
- **`CatalogOption`**: `code: string; name: string; group*: string?`
- **`CatalogEntry`**: `code: string; name: string`
- **`ClinicCatalog`**: `clinic_types: CatalogEntry[]; facilities: CatalogEntry[]; photo_kinds: CatalogEntry[]`
- **`CollegeOption`**: `name: string; state: string`

`/reference/colleges` now returns objects `{name, state}`; it used to return plain strings. A college that isn't on the list
can still be typed as text on a degree.

## 8. Find a dentist and public clinic pages

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/providers` | public | ?`q*: string (≤100 ch)=; specialty*: string?; treatment*: string?; language*: string?; sort*: relevance\|experience\|name\|distance=relevance; page*: int (≥1, ≤500)=1; open_now*: bool=False; fee_max*: int (≥0, ≤100000)?; lat*: num (≥-90, ≤90)?; lng*: num (≥-180, ≤180)?; within_km*: num (≤100, >0)=10` | `ProviderSearch` | Search verified dentists, 20 a page, and the listed clinics that match |
| **GET** `/providers/suggest` | public | ?`q: string (≥2 ch, ≤60 ch)` | `Suggestion[]` | Suggestions while typing |
| **GET** `/providers/{public_id}` | public | ?`sid*: uuid?; pos*: int (≥1, ≤10000)?` | `ProviderDetail` | One dentist's public page. `sid` and `pos` log an anonymous click |
| **GET** `/providers/{public_id}/photo` | public | - | file or plain JSON (see text) | The dentist's photo |
| **GET** `/public/clinics/{clinic_id}` | public | - | `PublicClinic` | **New.** One clinic's public page |
| **GET** `/public/clinics/{clinic_id}/logo/{variant}` | public | - | file or plain JSON (see text) | **New.** Its logo, `light` or `dark` (PNG) |
| **GET** `/public/clinics/{clinic_id}/photos/{photo_id}` | public | - | file or plain JSON (see text) | **New.** One of its photos |
| **GET** `/clinic-reports/reasons` | public | - | `ClinicReport:ReportReasonOption[]` | **New.** Reasons for reporting a clinic |
| **POST** `/public/clinics/{clinic_id}/reports` | user | form: `reason: ownership\|closed\|wrong_details\|other; message: string (≤2000 ch); files*: string[]?` | 201 `MyClinicReport` | **New.** Reports a listed clinic to FMD |
| **GET** `/me/clinic-reports` | user | - | `MyClinicReport[]` | **New.** Reports you sent, with the outcome |

**Shapes**

- **`ProviderSearch`**: `items: ProviderCard[]; total: int; page: int; pages: int; interpreted_as*: string[]; corrected_query*: string?; relax*: Relaxation[]; search_id*: uuid?; clinics*: ClinicResult[]; clinic_total*: int=0`
- **`ProviderCard`**: `public_id: string; name: string; photo_url: string?; council_name: string?; degrees: string[]; specialties: string[]; experience_years: int?; specialist_years: int?; languages: string[]; practice_areas: string[]; reasons*: string[]; new_on_fmd*: bool=false; clinic*: CardClinic?`
- **`CardClinic`**: `id: uuid; name: string; locality: string?; city: string; open_now: bool; distance_km*: num?; fee_min*: int?; fee_max*: int?`
- **`ClinicResult`**: `id: uuid; name: string; locality: string?; city: string; open_now: bool; distance_km*: num?; fee_min*: int?; fee_max*: int?; logo_url*: string?; photo_url*: string?; dentists*: int=0`
- **`Relaxation`**: `drop: q|specialty|treatment|language|open_now|fee_max|near; total: int`
- **`Suggestion`**: `kind: specialty|concern|treatment|practice_area|dentist; label: string; hint*: string?; params*: map<string>; public_id*: string?`
- **`ProviderDetail`**: `public_id: string; name: string; has_photo: bool; council_name: string?; registration_no: string?; registration_year: int?; degrees: DentistDegreeRead[]; specialties: string[]; experience_years: int?; specialist_years: int?; about: string?; languages: string[]; practice_areas: string[]; treatments: string[]; awards: ProfileItemRead[]; memberships: ProfileItemRead[]; experience: ProfileItemRead[]; photo_url: string?; clinics*: ClinicLink[]=[]`
- **`ClinicLink`**: `id: uuid; name: string; locality: string?; city: string`
- **`PublicClinic`**: `id: uuid; name: string; clinic_type_label: string?; about: string?; booking_terms*: string?; emergency_phone*: string?; logo_light_url*: string?; logo_dark_url*: string?; address_line1: string?; address_line2: string?; landmark: string?; locality: string?; city: string; state_name: string?; postal_code: string?; lat: num?; lng: num?; phone: string; email: string?; hfr_id: string?; chairs: int?; languages: LanguageOption[]; facilities: CatalogEntry[]; hours: HoursRead[]; treatments: TreatmentRead[]; photos: PublicClinicPhoto[]; dentists: ClinicDentist[]; verified_at: date-time?`
- **`PublicClinicPhoto`**: `id: uuid; kind_label: string; url: string`
- **`ClinicDentist`**: `public_id: string; name: string; photo_url: string?; specialties: string[]; experience_years: int?; visiting*: bool=false`
- **`HoursRead`**: `weekday: int; opens: time; closes: time`
- **`TreatmentRead`**: `code: string; fee_min: int?; fee_max: int?; duration_minutes: int?; name: string`
- **`ClinicReport:ReportReasonOption`**: `code: ownership|closed|wrong_details|other; label: string; hint: string; needs_proof: bool`
- **`MyClinicReport`**: `id: uuid; clinic_id: uuid; clinic_name: string; reason: ownership|closed|wrong_details|other; status: open|resolved; outcome: upheld|details_fixed|not_upheld|duplicate?; resolution_note: string?; created_at: date-time; resolved_at: date-time?; reason_label: string; outcome_label: string?`

**Rules**

- **Who is listed:** verified, active dentists who are not suspended, not closing their account and not hidden for a lapsed
  registration. Clinics must be `listed`; any other clinic is 404.
- **Search** understands a name, an FMD Dentist ID, a treatment or a plain concern ("bleeding gums") and corrects typos.
  Unknown filter codes are 400.
- **New filters**, decided by the clinics a dentist works at: `open_now`, `fee_max` (consultation fee in rupees; clinics
  with no stated fee are left out), and `lat` + `lng` + `within_km` (default 10). Send both `lat` and `lng` or neither (400
  otherwise). `sort=distance` needs a location, or it falls back to relevance. The location is never stored.
- `items[].clinic` is the dentist's best matching clinic. `clinics[]` holds up to 6 clinics, `clinic_total` the full count.
- When `total` is 0, `relax[]` says how many results each filter's removal would give. `search_id` comes on page 1 only.
- **Clinic page:** only the consultation fee is public; other fees come back null. If the clinic changed its name, phone or
  address, patients see the last approved values until FMD checks the change.
- **Reports:** message of at least 10 characters, up to 4 files, 5 a day, one open report per clinic. Reason `ownership`
  needs proof. A report never changes the listing by itself.
- **Limits per IP a minute:** search 60, suggest 120, dentist or clinic page 120, photos 300.

## 9. Patient booking

Two ways to ask, depending on the dentist:

- **The dentist works at a listed clinic:** pick a free time; the clinic confirms it (`appointment-requests`).
- **The dentist has no listed clinic:** send a rough time; the dentist answers (`visit-requests`).

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/public/clinics/{clinic_id}/availability` | public | ?`start: date; days*: int (≥1, ≤14)=7; treatment_code*: string (≤50 ch)?` | `Availability` | Free times of each dentist at a listed clinic. 120/min per IP |
| **GET** `/providers/{public_id}/availability` | public | ?`start: date; days*: int (≥1, ≤14)=7; treatment_code*: string (≤50 ch)?` | `Availability` | One dentist's free times at each listed clinic they work at. Shares the same 120/min |
| **POST** `/public/clinics/{clinic_id}/appointment-requests` | user | `AppointmentRequestCreate` | 201 `MyAppointment` | Asks for a time and holds it. 10/min per IP |
| **GET** `/me/appointments` | user | - | `MyAppointment[]` | Visits this account asked for: last 90 days and everything ahead, soonest first (100 at most) |
| **PATCH** `/me/appointments/{appointment_id}` | user | `starts_at?`, `note?` | `MyAppointment` | Moves it (same clinic and dentist; back to `requested` until the clinic confirms) or changes its note. **Only on backend branch `feat/app-payments`**, which also adds `dentist_id`, `created_at`, `confirmed_at` and `cancelled_at` to `MyAppointment` |
| **POST** `/me/appointments/{appointment_id}/cancel` | user | - | `MyAppointment` | Cancels one before it starts. On `feat/app-payments`, a fee paid online is refunded by the policy |
| **POST** `/me/appointments/{appointment_id}/pay` | user | - | 201 `Checkout` | Starts paying the consultation fee online. 20/hour per user, shared with bills. **Only on backend branch `feat/app-payments`** |
| **POST** `/providers/{public_id}/visit-requests` | user | `VisitRequestCreate` | 201 `VisitRequestRead` | Asks a dentist with no clinic for a visit. 10/min per IP |
| **GET** `/me/visit-requests` | user | - | `VisitRequestRead[]` | Requests this account sent in the last 90 days, newest first (50 at most) |
| **POST** `/me/visit-requests/{visit_id}/withdraw` | user | - | `VisitRequestRead` | Withdraws an unanswered one |
| **GET** `/me/dentist/visit-requests` | user | - | `VisitRequestRead[]` | Requests sent to me as a dentist in the last 30 days, waiting ones first (100 at most) |
| **POST** `/me/dentist/visit-requests/{visit_id}/decision` | user | `VisitRequestDecision` | `VisitRequestRead` | Accepts or declines one |

**Shapes**

- **`Availability`**: `minutes: int; treatment: string; times: DentistTimes[]`
- **`DentistTimes`**: `dentist: ClinicDentist; clinic: ClinicLink; weekly: WeeklySession[]; slots: date-time[]; next_available: date-time?; booking_terms*: string?`
- **`WeeklySession`**: `weekday: int; starts: time; ends: time`
- **`AppointmentRequestCreate`**: `dentist_id: string (≤20 ch); starts_at: date-time; treatment_code*: string (≤50 ch)?; patient_name*: string (≥2 ch, ≤200 ch)?; note*: string (≤500 ch)?; consent: true`
- **`MyAppointment`**: `id: uuid; clinic: MyClinic; dentist_name: string; patient_name: string; starts_at: date-time; ends_at: date-time; treatment: string; status: requested|booked|confirmed|checked_in|completed|no_show|cancelled; cancelled_by: string?; cancel_reason: string?; request_expires_at: date-time?; note: string?; can_cancel: bool`
- **`MyClinic`**: `id: uuid; name: string; address: string; city: string; phone: string; booking_terms*: string?`
- **`VisitRequestCreate`**: `preferred_when*: soon|this_week|next_week|flexible="flexible"; part_of_day*: any|morning|afternoon|evening="any"; patient_name*: string (≥2 ch, ≤200 ch)?; note*: string (≤500 ch)?; consent: true`
- **`VisitRequestRead`**: `id: uuid; dentist: VisitDentist; patient_name: string; phone: string; preferred_when: soon|this_week|next_week|flexible; part_of_day: any|morning|afternoon|evening; when_label: string; note: string?; status: requested|accepted|declined|expired|withdrawn; reply: string?; created_at: date-time; expires_at: date-time; decided_at: date-time?`
- **`VisitDentist`**: `public_id: string; name: string`
- **`VisitRequestDecision`**: `accept: bool; reply*: string (≤300 ch)?`

**Free times**

- `start` is a date (`YYYY-MM-DD`) in the clinic's time zone; `days` is 1 to 14. Slots start every 15 minutes, only from
  **2 hours** to **30 days** ahead.
- Leave out `treatment_code` for "Check-up / not sure". The visit length comes from the clinic's own setting for that
  treatment, else FMD's default (30 minutes when there is none). An unknown code is 400 on the clinic route; the dentist route
  just leaves out clinics that don't offer it.
- `next_available` is filled only when a dentist has nothing free in the days asked for but does within 30 days.
- A slot already takes into account hours, extra sessions, closed days, leave, the dentist's visits at **every** clinic, and a
  free chair. The clinic's desk uses the same finder.

**Asking a clinic for a time**

- `dentist_id` is the public FMD Dentist ID (from the card), not a UUID. `starts_at` needs a time zone. `consent` must be `true`.
- `patient_name` is for booking for someone else on your own mobile. The clinic gets the name, your account's mobile and the note.
- The time is held with status `requested` until the clinic answers. It lapses at `request_expires_at`: 48 hours after asking or
  2 hours before the visit, whichever is first. A lapsed one becomes `cancelled` with `cancelled_by: "expired"`.

| Problem | Answer |
| --- | --- |
| Less than 2 hours ahead | 400 `Ask at least 2 hours ahead. For today, call the clinic on <phone>.` |
| More than 30 days ahead | 400 `Ask up to 30 days ahead.` |
| The dentist isn't bookable there | 400 `Pick a dentist who works at this clinic.` |
| Already 3 waiting | 409 `You have 3 requests waiting. ...` |
| Same patient already has a visit then | 409 `<name> already has a visit then.` |
| Someone else took it | 409 `That time isn't free any more. Pick another.` Reload the slots |

**Appointment status:** `requested` → `confirmed` → `checked_in` → `completed`, or `cancelled` / `no_show`. (`booked` still
exists as a value, but nothing new is created with it.) Show the cancel button only when `can_cancel` is true; it covers
`requested`, `booked` and `confirmed` before the start time. Afterwards cancelling is 409 `This visit can't be cancelled any
more. Call the clinic.`

Patients cannot move a visit themselves: there is no reschedule route. Cancel and ask again. Only visits asked for by this
account appear here; visits booked at the desk appear in the patient's records (section 10).

**What the patient is told:** for visits asked for on FMD only, an email (if verified) and an SMS on `requested`, `confirmed`,
`declined`, `expired`, `cancelled`, `moved` and `reminder` (the day before). A failed message never undoes the action.

**Visit requests (dentist without a clinic)**

- The dentist must be listed and work at no listed clinic, else 409 `Book this dentist through their clinic on FindMyDentist.`
- At most 3 waiting per account and one per dentist (409). Asking yourself is 400.
- Lapses after 48 hours with status `expired`.
- The dentist sees the patient's mobile. Accepting needs a `reply` (400 without), for example when they will call; declining may
  have one. Deciding twice is 409. A user with no dentist profile gets 403 on the inbox.
- `when_label` is ready to show, such as `this week, evenings`.

## 10. The patient's own records and payments

Everything clinics hold about the signed-in person, **matched by the account's verified mobile**. A family sharing one mobile sees
each other's records. An unverified mobile is 403 `Verify your mobile number to see records from your clinics.`

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/me/dental-records` | user | - | `MyRecords` | Everything, one entry per clinic and patient: visits, plans, bills, prescriptions, tests, files, tooth chart |
| **GET** `/me/dental-records/timeline` | user | ?`before*: string (≤80 ch)?; limit*: int (≥1, ≤100)=50; patient_id*: uuid?` | `Timeline` | What clinics did for you, newest first. `patient_id` keeps one clinic record |
| **GET** `/me/dental-records/visits/{appointment_id}` | user | - | `VisitReport` | A finished visit written up |
| **GET** `/me/dental-records/bills/{bill_id}` | user | - | `Receipt` | A bill with the clinic's header |
| **GET** `/me/dental-records/prescriptions/{rx_id}` | user | - | `RxRead` | One prescription |
| **GET** `/me/dental-records/documents/{document_id}` | user | - | file or plain JSON (see text) | One file. Opening it is logged at the clinic |
| **POST** `/me/dental-records/plans/{plan_id}/decision` | user | `PatientPlanDecision` | `PlanRead` | Accepts (and signs) or declines a treatment plan |
| **POST** `/me/bills/{bill_id}/pay` | user | `PayStart` | 201 `Checkout` | Starts paying a bill online. 20/hour per user |
| **POST** `/me/payments/{online_id}/confirm` | user | `PayConfirm` | `PayStatus` | Hands back what the checkout returned |
| **GET** `/me/payments/{online_id}` | user | - | `PayStatus` | Whether it went through |

**Shapes** (plans, bills and prescriptions use the clinic shapes in sections 18, 20 and 21)

- **`MyRecords`**: `records: MyClinicRecord[]; due_paise: int`
- **`MyClinicRecord`**: `clinic_id: uuid; clinic: ClinicHeader; timezone: string; patient_id: uuid; patient_number: int; patient_name: string; date_of_birth: date?; alerts: string[]; visits: MyVisit[]; plans: PlanRead[]; bills: BillRead[]; prescriptions: RxRead[]; tests*: MyTest[]=[]; documents*: MyDocument[]=[]; due_paise: int; pay_online*: bool=false; chart*: MyChart={"teeth": {}, "findings": [], "child": false}`
- **`MyVisit`**: `id: uuid; starts_at: date-time; status: string; treatment: string?; dentist_name: string`
- **`MyDocument`**: `id: uuid; kind: string; title: string; taken_on: date?; teeth: string[]; content_type: string; created_at: date-time; photo_view*: string?; photo_stage*: string?`
- **`MyTest`**: `name: string; teeth: string[]; place: in_clinic|outside; lab_name: string?; patient_instructions: string?; status: ordered|in_progress|result_in|reviewed|cancelled; created_at: date-time; result_at: date-time?; result_document_id*: uuid?`
- **`MyChart`**: `teeth*: map<ToothCondition[]>={}; findings*: MyFinding[]=[]; child*: bool=false`
- **`MyFinding`**: `teeth: string[]; condition: string; surfaces: string[]; appointment_id: uuid?; created_at: date-time`
- **`Timeline`**: `items: TimelineItem[]; next_before: string?`
- **`TimelineItem`**: `id: int; at: date-time; clinic_id: uuid; clinic_name: string; patient_id: uuid; kind: string; title: string; body: string; link: string`
- **`PatientPlanDecision`**: `decision: accept|decline; reason*: cost|second_opinion|not_urgent|fear|time|other?; option*: A|B|C?; item_ids*: uuid[] (≤60 items)?; signed_name*: string (≤200 ch)?; signature*: string (≤400000 ch)?`
- **`PayStart`**: `amount_paise*: int (≤1000000000, >0)?`
- **`Checkout`**: `online_payment_id: uuid; provider: "razorpay"; key: string; account_id: string; order_id: string; amount_paise: int; currency*: "INR"="INR"; clinic_name: string; description: string; prefill_contact: string?; expires_at: date-time`
- **`PayConfirm`**: `order_id: string (≤40 ch); payment_id: string (≤40 ch); signature: string (≤200 ch)`
- **`PayStatus`**: `id: uuid; status: created|paid|failed|cancelled|expired; amount_paise: int; bill_id: uuid?; bill_balance_paise: int?`

**What the patient sees**

- Never: clinical notes, draft or superseded plans, void bills, cancelled tests, the dentist's question or remarks.
- Fields meant for the clinic come back empty, for example a plan line's `done_note` and `materials`.
- `documents[]` has X-rays, reports, referrals, prescriptions and consents, plus photos the dentist has shared. 100 at most; visits,
  tests and prescriptions 50 at most each.
- Only the latest version of a corrected prescription is listed.
- `patient_id` here is the clinic's record id, not the user id. `due_paise` is what is owed. Plan amounts are whole rupees; bills
  are paise.
- The visit report exists once the visit is `completed` (404 before).
- **Timeline paging:** pass `next_before` back as `before`, unchanged; null means the end. A bad value is 400. A page can hold fewer
  items than `limit`.

**Answering a plan**

- To accept, send `signed_name` and `signature` (a PNG data URL, up to 300 KB decoded); 400 without them. This signs the consent.
- If the plan has options, send `option`. `item_ids` accepts only those lines.
- To decline, send a `reason`: `cost`, `second_opinion`, `not_urgent`, `fear`, `time` or `other`.
- The app cannot "defer"; only the clinic can record that. Answering again is 409.

**Paying a bill**

Show the pay button only when `pay_online` is true. It is false everywhere until `PAYMENTS_ENABLED` is on, and then
these routes answer 404 `Online payments aren't switched on yet.`

1. `POST /me/bills/{id}/pay`, with `amount_paise` for a part payment or `{}` for all that is due.
2. Open Razorpay's checkout with `key`, `account_id`, `order_id` and `amount_paise`. The order is on the clinic's own account, so
   the money goes to the clinic. It expires after 30 minutes.
3. Send the checkout's `order_id`, `payment_id` and `signature` to `confirm`. A bad signature is 403.
4. If the app was closed midway, poll `GET /me/payments/{id}`: the provider's webhook also records the payment.

**Paying a visit's consultation fee** (backend branch `feat/app-payments`, migration 0063, DECISIONS D106 to D108)

- `POST /me/appointments/{id}/pay`, then the same checkout and `confirm` as a bill. Paying confirms a waiting visit.
- `PublicClinic` gains `pay_online`: true when the clinic can collect and lists one consultation fee, not a range.
- `MyAppointment` gains `payment` (`VisitPayment`, or null): `amount_paise`, `can_pay`, `refund_percent` (what cancelling now gives
  back), and once paid `id`, `paid_at`, `method`, `payment_id`, `receipt_number`, `refunded_paise`.
- 409 when it is already paid, billed, cancelled or past, or the clinic can't take it online. 404 for someone else's visit.
- The money is kept as the patient's advance at the clinic. `bill_id` in `PayStatus` is null.
- Refunds: more than 24 hours ahead 100%, 4 to 24 hours 50%, later 0; 100% whenever the clinic cancels, declines or lets it lapse.

`status` is `created`, `paid`, `failed`, `cancelled` or `expired`. Starting again cancels the earlier unfinished checkout.
Paying more than is due is 400; nothing due, or a clinic that has paused or not finished its account, is 409.

## 11. Notifications

In-app notifications from the user's clinics (and the feed, when it is on). There is **no push** and no device token route: the app
has to ask.

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/me/notifications` | user | ?`before*: date-time?; limit*: int (≥1, ≤100)=30` | `NotificationPage` | Newest first, with the unread count. `before` is the `created_at` of the last one you have |
| **GET** `/me/notifications/unread` | user | - | `int` | The unread count, as a plain number |
| **POST** `/me/notifications/read` | user | `MarkRead` | `int` | Marks the given `ids` read, or all with `{}`. Returns how many changed |

**Shapes**

- **`NotificationPage`**: `items: NotificationRead[]; unread: int`
- **`NotificationRead`**: `id: uuid; kind: string; title: string; body: string; link: string; created_at: date-time; read_at: date-time?`
- **`MarkRead`**: `ids*: uuid[] (≤200 items)?`

They go to every active account whose **verified mobile matches the patient's**. Both GET routes first process anything new for
this user, so nothing waits for the cron job. `link` is a path on the website; the app maps it to its own screens.

| `kind` | When | `link` |
| --- | --- | --- |
| `appointment.created` | The desk booked a visit | `/appointments` |
| `followup.scheduled` | The desk booked the next visit | `/appointments` |
| `appointment.updated` | A visit was moved, **or a request was confirmed** | `/appointments` |
| `appointment.cancelled` | Cancelled or declined by the clinic, or marked cancelled there | `/appointments` |
| `appointment.completed`, `visit.completed` | The visit is over | `/records/{patient_id}` |
| `treatment_plan.created` / `.updated` / `.accepted` | A plan was presented, changed or accepted | `/records/{patient_id}` |
| `treatment.done` | Planned work was marked done | `/records/{patient_id}` |
| `prescription.issued` | A new prescription | `/rx/{id}` |
| `invoice.issued`, `payment.received`, `payment_link.sent`, `credit_note.issued` | Billing | `/bill/{id}` |
| `test.ordered`, `test.result_uploaded`, `xray.uploaded` | Tests and X-rays | `/records/{patient_id}` |

- **Watch out:** confirming a request also sends `appointment.updated`, whose title is always "Your visit at ... has moved", even
  when the time didn't change. The email and SMS say "Confirmed". The app should check the appointment before repeating that text.
- Not sent as notifications: a request just sent, a request that lapsed, a dentist leaving the clinic, and the day-before reminder.
  Those go only by email and SMS, and only for visits asked for on FMD.
- New plans, prescriptions, bills and payments also send an SMS if the template is registered.

## 12. Feed

Posts by dentists and clinics, with likes, comments, reposts and follows. **Off by default:** while `CONTENT_ENABLED` is false every
route here, and `/admin/content/*`, answers 404 `Not found`. Hide the feed in the app when `GET /public/feed` is 404.

**Actors.** A dentist or a clinic posts as an "actor" with an `id` and a `handle` (`dr-asha-rao`). Patients have no actor: they can like,
save, follow, comment and report, never post. A person posts as themselves if they have a dentist profile, and as each clinic
where they hold `content.draft` (write: owner, front desk) or `content.publish` (submit, repost, answer invites, moderate comments:
owner).

**A post is public** only while it is `published` **and** its author is shown to patients (verified dentist not hidden, or listed clinic).
Lose that and every post disappears at once; get it back and they return.

### Reading (no sign-in needed)

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/public/feed` | public (knows you if signed in) | ?`tab*: foryou\|following=foryou; topic*: string (≤20 ch)?; tag*: string (≤40 ch)?; cursor*: string (≤100 ch)?` | `FeedPage` | `tab=foryou` ranks by engagement and age, and takes `topic` or `tag`. `tab=following` is newest first from followed actors and your own; signed out it is empty |
| **GET** `/public/posts/{post_id}` | public (knows you if signed in) | - | `PostRead` | One post. Also works for a post that isn't public if you manage it or were invited to it |
| **GET** `/public/posts/{post_id}/comments` | public (knows you if signed in) | ?`cursor*: string (≤100 ch)?` | `CommentPage` | Top-level comments, 30 a page: pinned first, then oldest first |
| **GET** `/public/comments/{comment_id}/replies` | public (knows you if signed in) | - | `CommentRead[]` | Replies to a comment, oldest first (200 at most) |
| **GET** `/public/actors/{handle}` | public (knows you if signed in) | - | `ActorProfile` | An actor's page: name, counts, whether you follow them |
| **GET** `/public/actors/{handle}/posts` | public (knows you if signed in) | ?`tab*: posts\|reposts=posts; cursor*: string (≤100 ch)?` | `FeedPage` | Their posts, or their reposts with `tab=reposts` |
| **GET** `/public/dentists/{public_id}/feed-profile` | public (knows you if signed in) | - | `ActorProfile?` | The actor for a dentist's page, or `null` if not public |
| **GET** `/public/clinics/{clinic_id}/feed-profile` | public (knows you if signed in) | - | `ActorProfile?` | The actor for a clinic's page, or `null` if not listed |
| **GET** `/public/media/{media_id}/{size}` | public (knows you if signed in) | - | file or plain JSON (see text) | The photo as WebP; `size` is `large` or `small`. Public ones may be cached for a week |
| **GET** `/public/content/topics` | public | - | `TopicOption[]` | The topics a post can have |
| **GET** `/public/content/report-reasons` | public | - | `Feed:ReportReasonOption[]` | Reasons for a report |

**Shapes**

- **`FeedPage`**: `items: FeedItem[]; next_cursor: string?`
- **`FeedItem`**: `post: PostRead; reposted_by*: ActorCard?; repost_note*: string=""; at: date-time`
- **`PostRead`**: `id: uuid; kind: photo|reel|article; status: draft|in_review|published|rejected|hidden|removed|deleted; author: ActorCard; collaborators: ActorCard[]; caption: string; topics: string[]; hashtags: string[]; sources: string[]; ai_generated: bool; comments_policy: everyone|followers|dentists|off; reposts_allowed: bool; published_at: date-time?; edited_at: date-time?; media: MediaRead[]; like_count: int; comment_count: int; repost_count: int; viewer: Viewer`
- **`ActorCard`**: `id: uuid; kind: dentist|clinic; handle: string; name: string; subtitle: string; avatar_url: string?; profile_link: string; followers_count: int`
- **`ActorProfile`**: `id: uuid; kind: dentist|clinic; handle: string; name: string; subtitle: string; avatar_url: string?; profile_link: string; followers_count: int; post_count: int; following: bool; can_manage: bool`
- **`MediaRead`**: `id: uuid; url: string; small_url: string; width: int; height: int; alt_text: string`
- **`Viewer`**: `liked*: bool=false; saved*: bool=false; reposted_as*: uuid[]=[]; can_manage*: bool=false; can_comment*: bool=false; comment_block*: string?`
- **`CommentPage`**: `items: CommentRead[]; next_cursor: string?`
- **`CommentRead`**: `id: uuid; post_id: uuid; parent_id: uuid?; body: string?; status: visible|hidden|removed|deleted; author: CommentAuthor?; is_post_author: bool; like_count: int; reply_count: int; pinned: bool; created_at: date-time; edited: bool; viewer: CommentViewer`
- **`CommentAuthor`**: `kind: patient|dentist|clinic; name: string; handle*: string?; avatar_url*: string?; profile_link*: string?; verified*: bool=false`
- **`CommentViewer`**: `liked*: bool=false; can_delete*: bool=false; can_moderate*: bool=false`
- **`TopicOption`**: `code: string; label: string`
- **`Feed:ReportReasonOption`**: `code: string; label: string; hint: string`

- **Pages:** 20 posts. Send `next_cursor` back as `cursor`; null means the end. "For you" stops after about 500 posts. A cursor is
  opaque: don't build one or reuse it on another tab.
- `reposted_by` and `repost_note` are set when a post is in the list because someone reposted it. `at` is the time to sort by.
- `viewer` says what you have done and may do. Show `comment_block` as it is when `can_comment` is false.
- **Privacy:** who liked, saved or followed is never returned, only counts. Patients appear in comments as "Ananya S.".
- `profile_link` is a website path (`/dentists/{public_id}` or `/clinics/{id}`); the app maps it to its own screen.
- Limits per IP per minute: feed and actor pages 120, posts and comments 240, photos 600.

### Liking, saving, following

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **PUT** `/content/posts/{post_id}/like` | user | - | `int` | Likes. Returns the new count |
| **DELETE** `/content/posts/{post_id}/like` | user | - | `int` | Unlikes. Returns the new count |
| **PUT** `/content/posts/{post_id}/save` | user | - | 204 | Saves for later |
| **DELETE** `/content/posts/{post_id}/save` | user | - | 204 | Removes from saved |
| **GET** `/content/me/saved` | user | ?`cursor*: string (≤100 ch)?` | `FeedPage` | Saved posts, last saved first. Posts no longer public are left out |
| **PUT** `/content/actors/{handle}/follow` | user | - | `int` | Follows. Returns the new follower count; 409 for yourself |
| **DELETE** `/content/actors/{handle}/follow` | user | - | `int` | Unfollows |
| **GET** `/content/me/following` | user | - | `ActorCard[]` | Everyone you follow, latest first |

Repeating any of these is safe: nothing is counted twice. Per person per minute: 120 likes and unlikes, 60 follows and unfollows.

### Comments and reports

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **POST** `/content/posts/{post_id}/comments` | user | `CommentCreate` | 201 `CommentRead` | Adds a comment, or a reply with `parent_id` |
| **DELETE** `/content/comments/{comment_id}` | user | - | 204 | Deletes your own |
| **PUT** `/content/comments/{comment_id}/like` | user | - | `int` | Likes a comment. Returns the count |
| **DELETE** `/content/comments/{comment_id}/like` | user | - | `int` | Unlikes it |
| **PUT** `/content/comments/{comment_id}/{flag}` | user | - | 204 | For the post's author: `hidden` or `pinned` |
| **DELETE** `/content/comments/{comment_id}/{flag}` | user | - | 204 | Undoes it |
| **POST** `/content/reports` | user | `ReportCreate` | 204 | Reports one post **or** one comment to FMD |

**Shapes**

- **`CommentCreate`**: `body: string (≥1 ch, ≤1000 ch); parent_id*: uuid?; as_actor*: uuid?`
- **`ReportCreate`**: `reason: patient_identifiable|before_after|misleading|advertising|harassment|spam|intimate|copyright|other; message*: string (≤2000 ch)=""; post_id*: uuid?; comment_id*: uuid?`

- 10 comments a minute. Phone numbers, emails and links are refused (422 `content_blocked`).
- One level of replies: answering a reply puts yours in the same thread.
- `as_actor` answers as the dentist or clinic, only on a post it wrote or collaborated on (403), and needs `content.publish`.
- A deleted comment with replies stays, with `status: deleted` and no body or author. A **hidden** comment is seen only by its writer
  and the post's author. Only one comment is pinned at a time, and it must be top-level and visible (409).
- The post's author can't delete other people's comments, only hide them.
- `comments_policy`: `everyone`, `followers`, `dentists` (verified and shown to patients) or `off`. The author and collaborators can always
  comment.
- Reports: 10 an hour; the same thing twice is 409. When **3 different people** have open reports on a post, it is hidden until FMD
  looks at it.

### Writing posts (the Studio)

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/content/me/actors` | user | - | `ActorOption[]` | Who you can post as, with `blocked_reason` when you can't publish |
| **POST** `/content/check` | user | `CheckRequest` | `FlagRead[]` | Checks text as the person types: what would block it or send it to review |
| **GET** `/content/posts` | user | ?`as_actor: uuid; status*: string (≤12 ch)?` | `StudioPost[]` | An actor's posts, newest first (100 at most), any status. `status` filters |
| **POST** `/content/posts` | user | `PostCreate` | 201 `StudioPost` | Starts an empty draft. Only `photo` posts exist today |
| **GET** `/content/posts/{post_id}` | user | - | `StudioPost` | One post as its author sees it |
| **PATCH** `/content/posts/{post_id}` | user | `PostUpdate` | `StudioPost` | Changes the caption, topics, sources, settings or collaborators |
| **POST** `/content/posts/{post_id}/media` | user | form: `file: string; alt_text*: string (≤300 ch)=""` | `StudioPost` | Adds a photo, with alt text |
| **PATCH** `/content/posts/{post_id}/media/{media_id}` | user | `MediaUpdate` | `StudioPost` | Changes a photo's alt text, at any time |
| **DELETE** `/content/posts/{post_id}/media/{media_id}` | user | - | `StudioPost` | Removes a photo |
| **PUT** `/content/posts/{post_id}/media-order` | user | `MediaOrder` | `StudioPost` | Reorders: send every photo id once |
| **POST** `/content/posts/{post_id}/submit` | user | `PostSubmit` | `StudioPost` | Publishes, or sends to FMD review. Look at `status` in the answer |
| **DELETE** `/content/posts/{post_id}` | user | - | 204 | Deletes the post, its photos and its text for good |

**Shapes**

- **`ActorOption`**: `id: uuid; kind: dentist|clinic; handle: string; name: string; clinic_id: uuid?; can_publish: bool; blocked_reason*: string?`
- **`CheckRequest`**: `text: string (≤2480 ch); has_sources*: bool=false`
- **`FlagRead`**: `code: string; level: block|warn; message: string; basis: string; match: string`
- **`PostCreate`**: `as_actor: uuid; kind*: "photo"="photo"`
- **`StudioPost`**: `id: uuid; kind: photo|reel|article; status: draft|in_review|published|rejected|hidden|removed|deleted; author: ActorCard; collaborators: ActorCard[]; caption: string; topics: string[]; hashtags: string[]; sources: string[]; ai_generated: bool; comments_policy: everyone|followers|dentists|off; reposts_allowed: bool; published_at: date-time?; edited_at: date-time?; media: MediaRead[]; like_count: int; comment_count: int; repost_count: int; viewer: Viewer; flags: FlagRead[]; moderation_reason: string?; submitted_at: date-time?; save_count: int; invites: CollaboratorRead[]`
- **`CollaboratorRead`**: `actor: ActorCard; status: invited|accepted|declined|removed`
- **`PostUpdate`**: `caption*: string (≤2200 ch)?; topics*: string[] (≤3 items)?; sources*: string[] (≤5 items)?; comments_policy*: everyone|followers|dentists|off?; reposts_allowed*: bool?; ai_generated*: bool?; collaborators*: string[] (≤5 items)?`
- **`MediaUpdate`**: `alt_text: string (≤300 ch)`
- **`MediaOrder`**: `ids: uuid[]`
- **`PostSubmit`**: `no_patient_attested: true`

| `status` | Meaning | What can change |
| --- | --- | --- |
| `draft` | Being written | Everything |
| `in_review` | With FMD | Caption and settings, by someone who can publish. No photos or collaborators |
| `published` | Live | Same as `in_review` |
| `rejected` | FMD said no; see `moderation_reason` | Everything; submit again |
| `hidden`, `removed` | FMD took it down | Nothing (409) |

- **Submitting** needs `no_patient_attested: true`, at least one photo, and an author shown to patients (403).
- An actor's posts go to FMD review until `CONTENT_REVIEW_FIRST_POSTS` (3) have been approved. After that they publish at once,
  unless the checker warns about something.
- Editing the caption or sources of a live post checks it again; a warning takes it **off the feed** and back to review.
- Limits: 10 photos (10 MB each, `UPLOAD_MAX_BYTES`), caption 2200 characters, 3 topics, 5 sources, 5 collaborators, 10 hashtags
  (read from the caption), repost note 280, comment 1000.
- FMD can pause an account's posting: creating or submitting is then 403 `Posting is paused for this account by FMD.`

**The checker** (`core/content_rules.py`). Each flag has a `message`, its legal `basis` and the words that matched.

| `level` | `code` | Catches |
| --- | --- | --- |
| `block` (422 `content_blocked`, flags in `details`) | `phone`, `email`, `link` | Contact details and links |
| `block` | `price`, `offer` | Prices, discounts, camps, "book now", EMI, coupons |
| `block` | `before_after`, `testimonial` | Before and after, transformations, patient reviews |
| `warn` (goes to review) | `superlative`, `claim`, `cases`, `brand` | "Best", "painless", "500+ implants", product brands |
| `warn` | `evidence` | "Studies show" without anything in `sources` |

### Collaborations and reposts

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/content/collab-invites` | user | - | `CollabInvite[]` | Invitations waiting for an actor you can publish for |
| **POST** `/content/posts/{post_id}/collaborators/{actor_id}/{answer}` | user | - | `PostRead` | `accept` or `decline`. `actor_id` is yours |
| **DELETE** `/content/posts/{post_id}/collaborators/{actor_id}` | user | - | 204 | Leaves a collaboration |
| **POST** `/content/posts/{post_id}/reposts` | user | `RepostCreate` | 201 `PostRead` | Reposts as a dentist or clinic, with an optional note |
| **DELETE** `/content/posts/{post_id}/reposts/{actor_id}` | user | - | 204 | Undoes the repost |

**Shapes**

- **`CollabInvite`**: `post: PostRead; as_actor: ActorCard; invited_by: string`
- **`RepostCreate`**: `as_actor: uuid; note*: string (≤280 ch)=""`

- Invite with handles in `PostUpdate.collaborators` (the full list, drafts only). They hear when the post is submitted. After
  accepting, the post shows on both profiles.
- **Only dentists and clinics repost**, once per post (409), not their own (409), and not when `reposts_allowed` is false (403).
  The note goes through the same checker; only `block` flags stop it.

**Notifications** (in the app only, no SMS or email): `content.comment`, `content.reply`, `content.repost`, `content.collab_invite`,
`content.collab_accepted`, `content.moderation`. For a clinic they go to its owners. Links: `/p/{post_id}`, `/p/{post_id}?comment={id}`,
`/studio/invites`, `/studio/posts/{id}`.

Deleting an account erases the dentist's posts, and the person's likes, saves, follows and comment text.

## 13. Clinic: registration, profile, listing

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **POST** `/clinics` | user | `ClinicCreate` | 201 `ClinicRead` | Registers a clinic; you become its owner |
| **GET** `/clinics/{clinic_id}` | `clinic.view` | - | `MyMembership` | The clinic, your role and your `permissions[]` |
| **PATCH** `/clinics/{clinic_id}` | `clinic.edit` | `ClinicUpdate` | `ClinicRead` | Changes details; only sent fields change |
| **GET** `/clinics/{clinic_id}/profile` | `clinic.view` | - | `ClinicProfileRead` | Everything the setup wizard edits, in one call |
| **GET** `/clinics/{clinic_id}/setup` | `clinic.view` | - | `SetupRead` | Which setup steps are done |
| **POST** `/clinics/{clinic_id}/setup/complete` | `clinic.edit` | - | `SetupRead` | Marks the wizard finished |
| **PUT** `/clinics/{clinic_id}/location` | `clinic.location` | `ClinicLocation` | `ClinicRead` | Full address and map pin |
| **PUT** `/clinics/{clinic_id}/hours` | `clinic.edit` | `Clinic:HoursWrite` | `HoursRead[]` | The whole week's opening hours |
| **PUT** `/clinics/{clinic_id}/treatments` | `clinic.edit` | `TreatmentsWrite` | `TreatmentRead[]` | The full list of treatments offered |
| **POST** `/clinics/{clinic_id}/photos` | `clinic.edit` | form: `kind: signboard\|exterior\|reception\|operatory\|equipment\|team; file: string` | 201 `PhotoRead` | Adds a photo (12 at most) |
| **GET** `/clinics/{clinic_id}/photos/{photo_id}` | `clinic.view` | - | file or plain JSON (see text) | A photo (JPEG) |
| **DELETE** `/clinics/{clinic_id}/photos/{photo_id}` | `clinic.edit` | - | 204 | Removes a photo |
| **POST** `/clinics/{clinic_id}/photos/{photo_id}/cover` | `clinic.edit` | - | `PhotoRead[]` | Makes it the cover photo |
| **PUT** `/clinics/{clinic_id}/logo/{variant}` | `clinic.edit` | form: `file: string` | `ClinicRead` | Sets the `light` or `dark` logo |
| **GET** `/clinics/{clinic_id}/logo/{variant}` | `clinic.view` | - | file or plain JSON (see text) | The logo (PNG) |
| **DELETE** `/clinics/{clinic_id}/logo/{variant}` | `clinic.edit` | - | `ClinicRead` | Removes the logo |
| **GET** `/clinics/{clinic_id}/verification` | `verification.manage` | - | `ClinicVerificationRead` | The listing case and what is still needed |
| **POST** `/clinics/{clinic_id}/verification/documents` | `verification.manage` | form: `kind: establishment_registration\|trade_licence\|address_proof\|signboard_photo\|clinic_video\|prescription_pad\|holder_letter\|holder_id\|owner_id\|bmw_authorisation\|gst_certificate\|other; file: string` | 201 `ClinicVerificationRead` | Adds a document |
| **GET** `/clinics/{clinic_id}/verification/documents/{document_id}` | `verification.manage` | - | file or plain JSON (see text) | One of those documents |
| **DELETE** `/clinics/{clinic_id}/verification/documents/{document_id}` | `verification.manage` | - | `ClinicVerificationRead` | Removes one |
| **POST** `/clinics/{clinic_id}/verification/video/code` | `verification.manage` | - | `ClinicVerificationRead` | A 6-digit code to say in the clinic video (24 h) |
| **POST** `/clinics/{clinic_id}/verification/video/start` | `verification.manage` | `VideoStart` | `VideoTicket` | Where to upload the video |
| **PUT** `/clinics/{clinic_id}/verification/video/upload` | `verification.manage` | ?`key: string (≤200 ch)` | 204 | Takes the raw video; only when there is no cloud storage |
| **POST** `/clinics/{clinic_id}/verification/video/finish` | `verification.manage` | `VideoFinish` | `ClinicVerificationRead` | Checks the video arrived and records it |
| **POST** `/clinics/{clinic_id}/verification/submit` | `verification.manage` | `ClinicSubmitRequest` | `ClinicVerificationRead` | Sends the clinic to FMD |

**Shapes**

- **`ClinicCreate`**: `name: string (≥1 ch, ≤200 ch); postal_code: string; city: string (≥1 ch, ≤100 ch); state: string (≥2 ch, ≤100 ch); phone: string; email*: email?; gstin*: string (/^[0-9]{2}[A-Za-z0-9]{13}$/)?; clinic_type*: single|group|multi_speciality|chain_branch?; chairs: int (≥1, ≤50)`
- **`ClinicRead`**: `id: uuid; name: string; city: string; phone: string; email: string?; gstin: string?; timezone: string; status: string; created_at: date-time; clinic_type*: single|group|multi_speciality|chain_branch?; about*: string?; booking_terms*: string?; emergency_phone*: string?; currency*: string="INR"; address_line1*: string?; address_line2*: string?; landmark*: string?; locality*: string?; state*: string?; postal_code*: string?; country*: string="IN"; lat*: num?; lng*: num?; chairs*: int?; languages*: string[]=[]; facilities*: string[]=[]; hfr_id*: string?; onboarding_completed_at*: date-time?; listing_status*: unlisted|listed|delisted="unlisted"; verified_at*: date-time?; state_name: string?; logo_light_url: string?; logo_dark_url: string?; clinic_type_label: string?; language_options: LanguageOption[]`
- **`MyMembership`**: `clinic: ClinicRead; role: owner|dentist|receptionist; engagement*: associate|consultant?; started_at*: date-time?; permissions*: string[]=[]`
- **`ClinicUpdate`**: `name*: string (≥1 ch, ≤200 ch)?; city*: string (≥1 ch, ≤100 ch)?; phone*: string?; email*: email?; gstin*: string (/^[0-9]{2}[A-Za-z0-9]{13}$/)?; hfr_id*: string (/^[Ii][Nn][0-9]{10}$/)?; clinic_type*: single|group|multi_speciality|chain_branch?; about*: string (≤1500 ch)?; booking_terms*: string (≤500 ch)?; emergency_phone*: string?; currency*: "INR"?; chairs*: int (≥1, ≤200)?; languages*: string[] (≤15 items)?; facilities*: string[] (≤21 items)?`
- **`ClinicProfileRead`**: `clinic: ClinicRead; hours: HoursRead[]; treatments: TreatmentRead[]; photos: PhotoRead[]; awaiting_recheck*: map<string|num?>={}`
- **`SetupRead`**: `steps: SetupStep[]; done: int; total: int; ready_to_submit: bool; listing_status: unlisted|listed|delisted`
- **`SetupStep`**: `key: details|location|hours|treatments|photos|team|verification; label: string; done: bool; required_for_listing: bool`
- **`ClinicLocation`**: `address_line1: string (≥1 ch, ≤200 ch); address_line2*: string (≤200 ch)?; landmark*: string (≤100 ch)?; locality*: string (≤100 ch)?; city: string (≥1 ch, ≤100 ch); state: string (≥2 ch, ≤100 ch); postal_code: string; lat*: num (≥-90.0, ≤90)?; lng*: num (≥-180.0, ≤180)?`
- **`Clinic:HoursWrite`**: `sessions: HoursSession[] (≤21 items)`
- **`HoursSession`**: `weekday: int (≥0, ≤6); opens: time; closes: time`
- **`TreatmentsWrite`**: `treatments: TreatmentWrite[] (≤80 items)`
- **`TreatmentWrite`**: `code: string; fee_min*: int (≥0, ≤10000000)?; fee_max*: int (≥0, ≤10000000)?; duration_minutes*: int (≥5, ≤600)?`
- **`PhotoRead`**: `id: uuid; kind: signboard|exterior|reception|operatory|equipment|team; position: int; hidden_reason: string?; created_at: date-time; kind_label: string`
- **`ClinicVerificationRead`**: `listing_status: unlisted|listed|delisted; case: ClinicCaseRead?; requirements: ClinicRequirement[]; owner_is_verified_dentist: bool; profile_ready: bool; missing_steps: string[]; can_edit_documents: bool; can_submit: bool; document_kinds: DocumentKindOption[]; video: VideoInstructions`
- **`ClinicCaseRead`**: `id: uuid; status: draft|submitted|needs_info|approved|rejected|revoked; reason: first|changed|resubmitted; registration_no: string?; note: string?; submitted_at: date-time?; decided_at: date-time?; decision_code: string?; decision_note: string?; documents: ClinicDocumentRead[]; reason_label: string?`
- **`ClinicDocumentRead`**: `id: uuid; kind: establishment_registration|trade_licence|address_proof|signboard_photo|clinic_video|prescription_pad|holder_letter|holder_id|owner_id|bmw_authorisation|gst_certificate|other; filename: string; content_type: string; size_bytes: int; created_at: date-time; challenge_code*: string?; kind_label: string`
- **`ClinicRequirement`**: `kinds: establishment_registration|trade_licence|address_proof|signboard_photo|clinic_video|prescription_pad|holder_letter|holder_id|owner_id|bmw_authorisation|gst_certificate|other[]; label: string; met: bool`
- **`DocumentKindOption`**: `code: establishment_registration|trade_licence|address_proof|signboard_photo|clinic_video|prescription_pad|holder_letter|holder_id|owner_id|bmw_authorisation|gst_certificate|other; name: string; why: string; required: bool`
- **`VideoInstructions`**: `code: string?; expires_at: date-time?; script: string[]; max_bytes: int; content_types: string[]`
- **`VideoStart`**: `content_type: string (≤50 ch); size_bytes: int (>0)`
- **`VideoTicket`**: `key: string; upload_url: string; direct: bool; headers: map<string>`
- **`VideoFinish`**: `key: string (≤200 ch); filename*: string (≤200 ch)="clinic video"`
- **`ClinicSubmitRequest`**: `registration_no*: string (≤60 ch)?; note*: string (≤1000 ch)?`

**Rules**

- **Registering** needs a verified email (403) **and** a dentist verified on FMD (403 `Only dentists verified on FMD can
  register a clinic. ...`). New required fields: `postal_code`, `state` and `chairs` (1 to 50; each becomes a calendar column
  "Chair 1", "Chair 2"...). A GSTIN no longer has to be unique.
- **Only an owner** may change name, city, phone, email, GSTIN, HFR ID or currency (403). Front desk may change the rest. An
  HFR ID belongs to one clinic (409).
- **Hours:** up to 3 sessions a day, no overlaps; a day with none is closed. `weekday` 0 is Monday.
- **Treatments:** up to 80, codes from `/reference/treatments`. Only `consultation` keeps a fee; fees sent for others are
  dropped. A missing visit length keeps the one already set.
- **Setup steps:** `details`, `location`, `hours`, `treatments`, `photos` are needed for listing; `team` and
  `verification` are not. `ready_to_submit` is true when the first five are done.
- **Listing documents:** one of registration certificate or trade licence; proof of address; a signboard photo; and the
  clinic video. A `holder_letter` makes `holder_id` required too. Up to 4 files of each kind.
- **The video:** get a code, record one take following `video.script`, then `start` with the content type and size. If
  `direct` is true, PUT the file to `upload_url` with exactly the `headers` given and no cookies. Otherwise PUT it to
  `upload_url` on the API. Then `finish {key}`. MP4, MOV, 3GP or WebM, up to 400 MB. An expired code is 409.
- **Submit** needs an owner who is still verified, a complete profile and every document (409 says what is missing). FMD
  aims to answer in 48 hours.
- **After listing,** changing the name, phone, GSTIN, address, or moving the pin more than about 100 m opens a re-check by
  itself. The clinic stays listed and patients see the old values, shown in `awaiting_recheck`, until FMD decides.
- `listing_status` is `unlisted`, `listed` or `delisted`.

## 14. Clinic: team and invitations

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/members` | `clinic.view` | - | `MemberRead[]` | The team; managers also see ended, invited and requested links |
| **PATCH** `/clinics/{clinic_id}/members/{user_id}` | `team.manage` | `MemberUpdate` | `MemberRead` | Changes a role or engagement |
| **POST** `/clinics/{clinic_id}/members/{user_id}/end` | `team.manage` | `MemberEnd` | `MemberRead` | Ends someone's link; they lose access at once |
| **GET** `/clinics/{clinic_id}/members/{user_id}/end-preview` | `team.manage` | - | `EndPreview` | Their future appointments, which ending would cancel |
| **POST** `/clinics/{clinic_id}/members/{user_id}/restart` | `team.manage` | - | `MemberRead` | Restarts an ended link |
| **POST** `/clinics/{clinic_id}/invitations` | `team.manage` | `InviteCreate` | 201 `InviteResult` | Invites by mobile or FMD Dentist ID |
| **GET** `/clinics/{clinic_id}/invitations` | `team.manage` | - | `InviteRead[]` | Link invites still waiting |
| **POST** `/clinics/{clinic_id}/invitations/{invitation_id}/resend` | `team.manage` | - | `InviteCreated` | A fresh link and another SMS |
| **DELETE** `/clinics/{clinic_id}/invitations/{invitation_id}` | `team.manage` | - | 204 | Revokes a link invite |
| **DELETE** `/clinics/{clinic_id}/members/{user_id}/invite` | `team.manage` | - | 204 | Cancels an in-app invite |
| **POST** `/clinics/{clinic_id}/members/{user_id}/approve` | `team.manage` | `JoinApprove` | `MemberRead` | Accepts a dentist who asked to join |
| **POST** `/clinics/{clinic_id}/members/{user_id}/decline` | `team.manage` | `JoinDecline` | 204 | Declines them; the reason is sent to them |
| **GET** `/invitations/{token}` | public | - | `InvitePreview` | What a link invite is for |
| **POST** `/invitations/{token}/accept` | user | - | `InviteAccepted` | Accepts a link invite |
| **GET** `/me/clinic-links` | user | - | `MyClinicLink[]` | Invites waiting for me, and my requests to join |
| **POST** `/me/clinic-links/{clinic_id}/accept` | user | - | `InviteAccepted` | Accepts an in-app invite |
| **POST** `/me/clinic-links/{clinic_id}/decline` | user | - | 204 | Declines it |
| **POST** `/me/clinic-links/{clinic_id}/withdraw` | user | - | 204 | Withdraws my request to join |
| **POST** `/public/clinics/{clinic_id}/join-requests` | user | `JoinRequestCreate` | 201 `MyClinicLink` | A verified dentist asks to join a listed clinic |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/fmd-invite` | `patients.all` or `patients.contact` | - | `PatientInviteRead` | Is this patient on FMD, and were they invited? |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/fmd-invite` | `patients.all` or `patients.contact` | - | `PatientInviteRead` | Invites the patient to FMD by SMS |

**Shapes**

- **`MemberRead`**: `user: MemberUser; role: owner|dentist|receptionist; engagement: associate|consultant?; status: invited|requested|active|ended; created_at: date-time; started_at: date-time?; ended_at: date-time?; end_reason: string?; note*: string?`
- **`MemberUser`**: `id: uuid; full_name: string; phone: string?; email: string?`
- **`MemberUpdate`**: `role*: owner|dentist|receptionist?; engagement*: associate|consultant?`
- **`MemberEnd`**: `reason: string (≥3 ch, ≤300 ch)`
- **`EndPreview`**: `future_appointments: AppointmentRead[]`
- **`InviteCreate`**: `email*: email?; phone*: string?; dentist_id*: string?; role: owner|dentist|receptionist; engagement*: associate|consultant?; note*: string (≤500 ch)?`
- **`InviteResult`**: `channel: in_app|link; sent_to: string; member*: MemberRead?; invite*: InviteCreated?`
- **`InviteCreated`**: `id: uuid; email: string?; phone*: string?; role: owner|dentist|receptionist; engagement*: associate|consultant?; expires_at: date-time; created_at: date-time; sms_status*: string?; sends*: int=1; last_sent_at*: date-time?; url: string`
- **`InviteRead`**: `id: uuid; email: string?; phone*: string?; role: owner|dentist|receptionist; engagement*: associate|consultant?; expires_at: date-time; created_at: date-time; sms_status*: string?; sends*: int=1; last_sent_at*: date-time?`
- **`InvitePreview`**: `clinic_name: string; clinic_city: string; role: owner|dentist|receptionist; email_hint: string; expires_at: date-time`
- **`InviteAccepted`**: `clinic_id: uuid; role: owner|dentist|receptionist`
- **`MyClinicLink`**: `clinic_id: uuid; clinic_name: string; clinic_city: string; role: owner|dentist|receptionist; engagement: associate|consultant?; status: invited|requested; note: string?; invited_by_name: string?; since: date-time`
- **`JoinRequestCreate`**: `engagement*: associate|consultant="associate"; note*: string (≤500 ch)?`
- **`JoinApprove`**: `engagement*: associate|consultant?`
- **`JoinDecline`**: `reason*: string (≤300 ch)?`
- **`PatientInviteRead`**: `state: on_fmd|invited|not_invited|no_phone; sms_status*: string?; sends*: int=0; last_sent_at*: date-time?; claimed_at*: date-time?; signup_url*: string?; can_send*: bool=false`

**Rules**

- **Email invites are gone.** Give exactly one of `phone` or `dentist_id`; an `email` is 422 `Invite by mobile number or FMD
  Dentist ID`.
- The answer is an `InviteResult`. `channel: "in_app"` means they are on FMD and see it in `/me/clinic-links`.
  `channel: "link"` means an SMS link went to their mobile, and `invite.url` can also be shared. `sms_status` is `sent`,
  `skipped` (the SMS template isn't registered yet, so share the link) or `logged` (development).
- **Owners and dentists must be verified** on FMD, checked when invited and again when they join (403).
- Link invites last 7 days. Resending: at most 3 sends, 10 minutes apart; the old link stops working.
- **Accepting a link** needs the same mobile it was sent to (403 names the masked number). Older email invites need that
  email, verified.
- If a dentist has already asked to join, inviting them accepts the request.
- **Ending a link** needs a reason and cancels their future appointments; look at `end-preview` first. A clinic must keep one
  active owner (409). Moving a dentist to front desk is refused while they have upcoming appointments.
- **Patient invites:** needs a mobile on the record; 409 if they are already on FMD; 3 sends, 10 minutes apart.

## 15. Clinic: calendar and appointments

`schedule.all` (owner, front desk) sees and books for everyone. `schedule.own` (dentists) sees and books only their own visits.
Times in and out are absolute with a time zone; days, weekly hours and closures are in the clinic's local time.

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/calendar` | `schedule.all` or `schedule.own` | ?`start: date; days*: int (≥1, ≤7)=1; dentist_id*: uuid?` | `CalendarRead` | Everything for 1 to 7 days: open hours, closed days, dentists with working and leave time, chairs, treatments, appointments |
| **GET** `/clinics/{clinic_id}/free-slots` | `schedule.all` or `schedule.own` | ?`start: date; days*: int (≥1, ≤14)=7; treatment_code*: string (≤50 ch)?; minutes*: int (≥5, ≤480)?; dentist_id*: uuid?` | `FreeSlots` | Times where a visit fits, soonest first, every 15 minutes (1 to 14 days) |
| **GET** `/clinics/{clinic_id}/requests` | `schedule.all` or `schedule.own` | - | `AppointmentRead[]` | FMD requests waiting for the clinic, soonest deadline first |
| **GET** `/clinics/{clinic_id}/patients/search` | `schedule.all` | ?`q: string (≥2 ch, ≤100 ch)` | `PatientRef[]` | Finds this clinic's patients by name, or by 4 or more digits of the mobile (20 at most) |
| **POST** `/clinics/{clinic_id}/appointments` | `schedule.all` or `schedule.own` | `AppointmentCreate` | 201 `AppointmentRead` | Books a visit, or adds a walk-in |
| **PATCH** `/clinics/{clinic_id}/appointments/{appointment_id}` | `schedule.all` or `schedule.own` | `AppointmentMove` | `AppointmentRead` | Moves it: time, length, dentist or chair |
| **POST** `/clinics/{clinic_id}/appointments/{appointment_id}/status` | `schedule.all` or `schedule.own` | `AppointmentStatusChange` | `AppointmentRead` | Confirm, decline, check in, complete, no-show, cancel or reopen |
| **GET** `/clinics/{clinic_id}/chairs` | `schedule.all` or `schedule.own` | - | `ChairRead[]` | The chairs, including inactive ones |
| **POST** `/clinics/{clinic_id}/chairs` | `schedule.all` | `ChairWrite` | 201 `ChairRead` | Adds a chair |
| **PUT** `/clinics/{clinic_id}/chairs/{chair_id}` | `schedule.all` | `ChairWrite` | `ChairRead` | Renames it or switches it on or off |
| **GET** `/clinics/{clinic_id}/visit-lengths` | `schedule.all` or `schedule.own` | - | `VisitLength[]` | Usual minutes for each treatment |
| **PUT** `/clinics/{clinic_id}/visit-lengths` | `schedule.all` | `VisitLengthsWrite` | `VisitLength[]` | Sets them; `null` goes back to FMD's default |
| **GET** `/clinics/{clinic_id}/hours/dentists` | `schedule.all` or `schedule.own` | - | `DentistSchedule[]` | Each dentist's weekly hours and any waiting proposal |
| **PUT** `/clinics/{clinic_id}/hours/dentists/{user_id}` | `schedule.all` | `Schedule:HoursWrite` | `DentistSchedule` | Replaces a dentist's weekly hours |
| **POST** `/clinics/{clinic_id}/hours/proposal` | `schedule.all` or `schedule.own` | `ProposalWrite` | `DentistSchedule` | A dentist proposes their own hours (replaces a waiting one) |
| **DELETE** `/clinics/{clinic_id}/hours/proposal` | `schedule.all` or `schedule.own` | - | 204 | Withdraws it |
| **POST** `/clinics/{clinic_id}/hours/dentists/{user_id}/proposal` | `schedule.all` | `ProposalDecision` | `DentistSchedule` | Accepts or declines it |
| **GET** `/clinics/{clinic_id}/days-off` | `schedule.all` or `schedule.own` | - | `DaysOff` | Upcoming closures, leave and extra sessions |
| **POST** `/clinics/{clinic_id}/closures` | `schedule.all` | `ClosureWrite` | 201 `Affected` | Closes the clinic for whole days |
| **DELETE** `/clinics/{clinic_id}/closures/{closure_id}` | `schedule.all` | - | 204 | Removes the closure |
| **POST** `/clinics/{clinic_id}/leave` | `schedule.all` or `schedule.own` | `LeaveWrite` | 201 `Affected` | Adds leave: your own, or anyone's with `schedule.all` |
| **DELETE** `/clinics/{clinic_id}/leave/{leave_id}` | `schedule.all` or `schedule.own` | - | 204 | Removes leave |
| **POST** `/clinics/{clinic_id}/extra-sessions` | `schedule.all` or `schedule.own` | `ExtraSessionWrite` | 201 `ExtraSessionRead` | A one-off session on a day. From a dentist it is a proposal |
| **POST** `/clinics/{clinic_id}/extra-sessions/{extra_id}/decision` | `schedule.all` | `ExtraSessionDecision` | `ExtraSessionRead` | Accepts or declines a proposed one |
| **DELETE** `/clinics/{clinic_id}/extra-sessions/{extra_id}` | `schedule.all` or `schedule.own` | - | `Affected` | Removes one |

**Shapes**

- **`CalendarRead`**: `start: date; days: int; timezone: string; open: any[] (≥2 items, ≤2 items)[]; closed: ClosedDay[]; dentists: CalendarDentist[]; chairs: ChairRead[]; treatments: VisitLength[]; appointments: AppointmentRead[]; can_book_for_anyone: bool`
- **`CalendarDentist`**: `user_id: uuid; name: string; engagement: associate|consultant?; working: any[] (≥2 items, ≤2 items)[]; away*: any[] (≥2 items, ≤2 items)[]=[]`
- **`ClosedDay`**: `day: date; reason: string?`
- **`AppointmentRead`**: `id: uuid; dentist_id: uuid; chair_id: uuid?; patient: PatientRef; starts_at: date-time; ends_at: date-time; treatment: string; treatment_code: string?; note: string?; status: requested|booked|confirmed|checked_in|completed|no_show|cancelled; source: desk|walk_in|fmd; cancelled_by: string?; cancel_reason: string?; request_note*: string?; request_expires_at*: date-time?; notice*: string?; flag*: clinic_closed|dentist_away?`
- **`PatientRef`**: `id: uuid; number: int; full_name: string; phone: string?`
- **`AppointmentCreate`**: `dentist_id: uuid; chair_id*: uuid?; patient_id*: uuid?; patient*: NewPatient?; starts_at*: date-time?; minutes*: int (≥5, ≤480)?; treatment_code*: string (≤50 ch)?; treatment*: string (≥2 ch, ≤100 ch)?; auto_chair*: bool=false; note*: string (≤500 ch)?; walk_in*: bool=false; follow_up_of*: uuid?`
- **`NewPatient`**: `full_name: string (≥2 ch, ≤200 ch); phone: string`
- **`AppointmentMove`**: `starts_at*: date-time?; minutes*: int (≥5, ≤480)?; dentist_id*: uuid?; chair_id*: uuid?; no_chair*: bool=false; auto_chair*: bool=false`
- **`AppointmentStatusChange`**: `action: confirm|decline|check_in|complete|no_show|cancel|reopen; cancelled_by*: patient|clinic?; reason*: string (≤200 ch)?`
- **`FreeSlots`**: `minutes: int; slots: FreeSlot[]`
- **`FreeSlot`**: `starts_at: date-time; ends_at: date-time; dentist_id: uuid; chair_id: uuid?`
- **`ChairRead`**: `id: uuid; name: string; active: bool`
- **`ChairWrite`**: `name: string (≥1 ch, ≤50 ch); active*: bool=true`
- **`VisitLength`**: `code: string; name: string; minutes: int; custom: bool`
- **`VisitLengthsWrite`**: `lengths: map<int?>`
- **`DentistSchedule`**: `user_id: uuid; name: string; role: owner|dentist; engagement: associate|consultant?; sessions: Session[]; proposal: ProposalRead?`
- **`Session`**: `weekday: int (≥0, ≤6); starts: time; ends: time; chair_id*: uuid?`
- **`Schedule:HoursWrite`**: `sessions: Session[] (≤21 items)`
- **`ProposalWrite`**: `sessions: Session[] (≤21 items); note*: string (≤500 ch)?`
- **`ProposalRead`**: `id: uuid; sessions: Session[]; note: string?; status: pending|accepted|declined|withdrawn; created_at: date-time; decision_note: string?`
- **`ProposalDecision`**: `accept: bool; note*: string (≤300 ch)?`
- **`DaysOff`**: `closures: ClosureRead[]; leave: LeaveRead[]; extra_sessions: ExtraSessionRead[]`
- **`ClosureWrite`**: `starts_on: date; ends_on*: date?; reason*: string (≤100 ch)?`
- **`ClosureRead`**: `id: uuid; starts_on: date; ends_on: date; reason: string?`
- **`LeaveWrite`**: `user_id*: uuid?; starts_on: date; ends_on*: date?; starts*: time?; ends*: time?; reason*: string (≤100 ch)?`
- **`LeaveRead`**: `id: uuid; user_id: uuid; name: string; starts_on: date; ends_on: date; starts: time?; ends: time?; reason: string?`
- **`ExtraSessionWrite`**: `user_id*: uuid?; day: date; starts: time; ends: time; chair_id*: uuid?; note*: string (≤200 ch)?`
- **`ExtraSessionRead`**: `id: uuid; user_id: uuid; name: string; day: date; starts: time; ends: time; chair_id: uuid?; status: proposed|active|declined; note: string?`
- **`ExtraSessionDecision`**: `accept: bool`
- **`Affected`**: `affected: AppointmentRead[]`

**Booking**

- Send exactly one of `patient_id` or `patient {full_name, phone}`, and `treatment_code` or free text `treatment`. The same name
  and mobile reuses the existing patient. An erased patient is 409.
- `starts_at` may be up to 10 minutes in the past. For someone at the desk send `walk_in: true`: it starts now, ignores
  `starts_at` and the working hours, and is `checked_in` at once. A desk booking starts as `confirmed`.
- `auto_chair: true` picks the dentist's usual chair, else a free one, and may explain itself in `notice` (sent once).
- `follow_up_of` is the earlier visit of the same patient; the new one must be later.
- The visit must fit the dentist's hours (or the clinic's opening hours when the dentist has none set), outside closures and
  leave: 400 with a sentence to show, such as `Dr X works here 09:00–13:00 on Mondays.`
- Two visits can't overlap for a dentist at any clinic, or for a chair: 409 with who and when, or `That time was just taken.
  Reload the calendar and pick another.` For a visit at another clinic no detail is given.

**Status changes**

| `action` | From | To | Note |
| --- | --- | --- | --- |
| `confirm` | booked, requested | confirmed | Tells the patient if it was a request |
| `decline` | requested | cancelled | `reason` is shown to the patient |
| `check_in` | booked, confirmed | checked_in | |
| `complete` | checked_in | completed | Finishing through the visit workspace is better: it checks the bill |
| `no_show` | booked, confirmed | no_show | Only after the start time (400) |
| `cancel` | requested, booked, confirmed, checked_in | cancelled | `cancelled_by` is required: `patient` or `clinic` |
| `reopen` | cancelled, no_show | confirmed | Only if the time is still free |

Any other start is 409. Only `requested`, `booked` and `confirmed` visits can be moved. A dentist cannot give a visit to another
dentist (403), and sees 404 for other dentists' visits.

**Days off never cancel visits.** Adding a closure or leave, or removing an accepted extra session, returns `affected[]`: the
visits already booked then, to call. On the calendar they carry `flag: "clinic_closed"` or `"dentist_away"`. Part-day leave is
for one day only. A dentist can't remove an extra session the clinic has accepted (403).

**Hours and chairs.** A dentist can't have hours at two clinics at the same time, and two dentists can't share a usual chair at
the same time (409). A chair with upcoming visits can't be switched off (409). Visit lengths can be set only for treatments on
the clinic's profile (400).

## 16. Clinic: the visit workspace

One appointment shown as ten stages, from check-in to follow-up. Most stages turn `done` by themselves when something is recorded
with this `appointment_id` in sections 17 to 21.

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/visits/{appointment_id}` | `patients.all` or `patients.contact` or `patients.own` | - | `VisitRead` | The visit with all its stages and what to do next |
| **PATCH** `/clinics/{clinic_id}/visits/{appointment_id}` | `patients.all` or `patients.contact` or `patients.own` | `VisitUpdate` | `VisitRead` | Sets the diagnosis (clinical staff only) |
| **POST** `/clinics/{clinic_id}/visits/{appointment_id}/marks` | `patients.all` or `patients.contact` or `patients.own` | `StageMark` | `VisitRead` | Marks a stage `done` or `skipped` by hand, or takes the mark off with `null` |
| **POST** `/clinics/{clinic_id}/visits/{appointment_id}/check-in` | `patients.all` or `patients.contact` or `patients.own` | - | `VisitRead` | Checks the patient in; harmless if already in |
| **POST** `/clinics/{clinic_id}/visits/{appointment_id}/waive-bill` | `patients.all` or `patients.contact` or `patients.own` | `BillWaiver` | `VisitRead` | "No charge", with a reason |
| **POST** `/clinics/{clinic_id}/visits/{appointment_id}/finish` | `patients.all` or `patients.contact` or `patients.own` | - | `VisitRead` | Finishes the visit |
| **GET** `/clinics/{clinic_id}/visits/{appointment_id}/report` | `patients.all` or `patients.contact` or `patients.own` | - | `VisitReport` | The visit written up for the patient, to print |

**Shapes**

- **`VisitRead`**: `appointment: VisitAppointment; patient_id: uuid; patient_name: string; patient_number: int; flags: MedicalFlag[]?; diagnosis: string?; stages: VisitStage[]; current: check_in|history|exam|investigations|diagnosis|plan|procedure|prescription|bill|followup?; bill_waived_reason: string?; finished_at: date-time?; finish_blocker: string?; next_visit: NextVisit?; suggestions: VisitSuggestions; can_see_clinical: bool; can_waive_bill: bool`
- **`VisitAppointment`**: `id: uuid; starts_at: date-time; ends_at: date-time; status: requested|booked|confirmed|checked_in|completed|no_show|cancelled; treatment: string?; dentist_id: uuid; dentist_name: string; chair_name: string?`
- **`VisitStage`**: `key: check_in|history|exam|investigations|diagnosis|plan|procedure|prescription|bill|followup; label: string; status: not_started|in_progress|done|skipped; summary: string?; clinical: bool; marked*: bool=false`
- **`NextVisit`**: `id: uuid; starts_at: date-time; treatment: string?; dentist_name: string`
- **`VisitSuggestions`**: `rx_diagnosis*: string?; bill_plan_item_ids*: uuid[]=[]; next_visit_on*: date?; open_plan_items*: int=0`
- **`VisitUpdate`**: `diagnosis*: string (≤500 ch)?`
- **`StageMark`**: `stage: check_in|history|exam|investigations|diagnosis|plan|procedure|prescription|bill|followup; value: done|skipped?`
- **`BillWaiver`**: `reason: string (≥3 ch, ≤300 ch)`
- **`VisitReport`**: `appointment_id: uuid; patient_id: uuid; clinic: ClinicHeader; clinic_emergency_phone: string?; timezone: string; patient: ReportPatient; starts_at: date-time; finished_at: date-time?; status: string; treatment: string?; dentist: ReportDentist; chief_complaint: string?; vitals: ReportVitals?; diagnosis: string?; findings: MyFinding[]; chart: MyChart; treatments_done: ReportTreatment[]; plans: PlanRead[]; prescriptions: RxRead[]; tests: ReportTest[]; bills: BillRead[]; next_visit: ReportNextVisit?`
- **`ReportPatient`**: `name: string; number: int; age: int?; sex: string?; phone: string?`
- **`ReportDentist`**: `name: string; council*: string?; registration_no*: string?`
- **`ReportVitals`**: `bp*: string?; pulse*: int?; blood_sugar*: string?`
- **`ReportTreatment`**: `treatment: string; tooth: string?; surfaces: string[]; dentist_name: string?`
- **`ReportTest`**: `name: string; teeth: string[]; status: string; patient_instructions: string?`
- **`ReportNextVisit`**: `starts_at: date-time; treatment: string?; dentist_name: string; status: string`

**How each stage gets done**

| Stage | Done when | By hand? |
| --- | --- | --- |
| `check_in` | The patient is checked in | No |
| `history` | Vitals are saved | Yes |
| `exam` | A chart finding or a note is saved | Yes |
| `investigations` | A file is added or a test ordered | Yes |
| `diagnosis` | A diagnosis is written | No |
| `plan` | A plan has been decided (`in_progress` while draft or proposed) | Yes |
| `procedure` | A plan item is marked done | Yes |
| `prescription` | A prescription exists | Yes |
| `bill` | Every bill is paid (`in_progress` while money is due), or the bill is waived | No |
| `followup` | The patient has a later visit booked | Yes |

**Rules**

- `current` is the first stage not done or skipped. `finish_blocker` is the sentence to show when finishing isn't possible yet.
- **Finishing** needs the patient checked in and a bill (paid or not) or a waiver: 409 otherwise, and 409 if already finished. The
  front desk or the visit's own dentist can finish. It moves the appointment to `completed`.
- **Waiving** is for the owner or the visit's dentist, and not once there is a bill (409).
- The front desk sees every stage's status but `summary`, `diagnosis` and `flags` are null on clinical ones
  (`can_see_clinical: false`). A visiting consultant sees only their own visits (404 otherwise).
- A cancelled, no-show or still-requested visit can't be worked on (409).
- `suggestions` carries work forward: the diagnosis for the prescription, finished items not billed yet, and the next visit date
  written on the prescription.
- The **report** exists once the patient is checked in. It is for clinical staff (403 for the front desk) and is the same document
  the patient sees in section 10: no clinical notes and no remarks written for colleagues.

## 17. Clinic: patients and clinical records

Who sees what:

| Role | Patients | Clinical details |
| --- | --- | --- |
| Owner, associate (`patients.all`) | Everyone | Yes |
| Visiting consultant (`patients.own`) | Only patients booked with or seen by them, and only their own visits, notes, files and plans | Yes |
| Front desk (`patients.contact`) | Everyone's contact details and visits | No: `alerts`, `flags`, `medical` are null, and clinical routes are 403 |

A patient outside your view is 404. The table's "Who" column says who can open the route; the service then checks the rest.

### Patients

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/patients` | `patients.all` or `patients.contact` or `patients.own` | ?`q*: string (≤100 ch)?; filter*: all\|upcoming\|incomplete\|alerts\|in_treatment=all; limit*: int (≥1, ≤200)=50; offset*: int (≥0)=0` | `PatientPage` | The list, by name. `q` matches name, 4 or more digits of the mobile, or the patient number (`#12`) |
| **POST** `/clinics/{clinic_id}/patients` | `patients.all` or `patients.contact` or `patients.own` | `PatientCreate` | 201 `PatientDetail` | Registers a patient; they get the clinic's next number |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}` | `patients.all` or `patients.contact` or `patients.own` | - | `PatientDetail` | The full record, with the last 100 visits. Opening it is logged |
| **PATCH** `/clinics/{clinic_id}/patients/{patient_id}` | `patients.all` or `patients.contact` or `patients.own` | `PatientUpdate` | `PatientDetail` | Changes details; only sent fields change |

- **`PatientPage`**: `items: PatientListItem[]; total: int`
- **`PatientListItem`**: `id: uuid; number: int; full_name: string; phone: string?; erased*: bool=false; age: int?; sex: female|male|other|undisclosed?; alerts: string[]?; flags*: MedicalFlag[]?; last_visit: date-time?; next_visit: date-time?; incomplete: bool`
- **`PatientCreate`**: `date_of_birth*: date?; sex*: female|male|other|undisclosed?; guardian_name*: string (≤200 ch)?; email*: email?; language*: string (≤50 ch)?; address*: string (≤500 ch)?; postal_code*: string (/^[1-9][0-9]{5}$/)?; city*: string (≤100 ch)?; state*: string (≤10 ch)?; referred_by*: string (≤200 ch)?; emergency_name*: string (≤200 ch)?; emergency_phone*: string?; alerts*: string (≥1 ch, ≤200 ch)[] (≤20 items)?; abha_number*: string (≤20 ch)?; insurer*: string (≤120 ch)?; insurance_plan*: string (≤120 ch)?; policy_number*: string (≤60 ch)?; insurance_coverage*: int (≥0, ≤100)?; full_name: string (≥2 ch, ≤200 ch); phone: string`
- **`PatientUpdate`**: `date_of_birth*: date?; sex*: female|male|other|undisclosed?; guardian_name*: string (≤200 ch)?; email*: email?; language*: string (≤50 ch)?; address*: string (≤500 ch)?; postal_code*: string (/^[1-9][0-9]{5}$/)?; city*: string (≤100 ch)?; state*: string (≤10 ch)?; referred_by*: string (≤200 ch)?; emergency_name*: string (≤200 ch)?; emergency_phone*: string?; alerts*: string (≥1 ch, ≤200 ch)[] (≤20 items)?; abha_number*: string (≤20 ch)?; insurer*: string (≤120 ch)?; insurance_plan*: string (≤120 ch)?; policy_number*: string (≤60 ch)?; insurance_coverage*: int (≥0, ≤100)?; full_name*: string (≥2 ch, ≤200 ch)?; phone*: string?`
- **`PatientDetail`**: `id: uuid; number: int; full_name: string; phone: string?; date_of_birth: date?; age: int?; sex: female|male|other|undisclosed?; guardian_name: string?; email: string?; language: string?; address: string?; postal_code*: string?; city*: string?; state*: string?; referred_by: string?; emergency_name: string?; emergency_phone: string?; alerts: string[]?; abha_number*: string?; insurer*: string?; insurance_plan*: string?; policy_number*: string?; insurance_coverage*: int?; medical*: MedicalRecord?; created_at: date-time; visits: PatientVisit[]; same_phone: SamePhone[]; record_events: RecordEvent[]?; can_see_clinical: bool; erased*: bool=false`
- **`PatientVisit`**: `id: uuid; starts_at: date-time; ends_at: date-time; status: requested|booked|confirmed|checked_in|completed|no_show|cancelled; treatment: string?; dentist_name: string`
- **`SamePhone`**: `id: uuid; number: int; full_name: string`
- **`RecordEvent`**: `action: enum(27); user_name: string; fields: string[]; created_at: date-time`

- `filter`: `all`, `upcoming`, `incomplete` (no date of birth or sex), `alerts`, `in_treatment` (the last two are clinical, 403
  for the front desk). `limit` goes up to 200.
- Only `full_name` and `phone` are needed. Under 18 needs `guardian_name` (400). The same name on the same mobile is 409.
- A visiting consultant can't register patients (403). Only clinical staff may send `alerts` (403).
- `abha_number` is 14 digits, with or without dashes. `state` is a code from `/reference/states`.
- `record_events` (who registered, opened or changed the record; last 50) is for the owner only.
- An erased patient has `erased: true` and blank details; changing it is 409.

### Medical history and vitals (clinical staff only)

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/medical` | `patients.all` or `patients.contact` or `patients.own` | - | `MedicalRecord` | Allergies, conditions, medicines, habits, last 20 vitals, and the warning banner |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/medical/items` | `patients.all` or `patients.contact` or `patients.own` | `MedicalItemCreate` | 201 `MedicalRecord` | Adds an allergy, condition or medicine |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/medical/items/{item_id}/remove` | `patients.all` or `patients.contact` or `patients.own` | `MedicalItemRemove` | `MedicalRecord` | Takes it off; it stays in `removed[]` |
| **PUT** `/clinics/{clinic_id}/patients/{patient_id}/medical/habits` | `patients.all` or `patients.contact` or `patients.own` | `HabitsWrite` | `MedicalRecord` | Replaces the habits |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/vitals` | `patients.all` or `patients.contact` or `patients.own` | `VitalsCreate` | 201 `MedicalRecord` | Records vitals or the chief complaint |

- **`MedicalRecord`**: `allergies: MedicalItemRead[]; conditions: MedicalItemRead[]; medications: MedicalItemRead[]; removed: MedicalItemRead[]; habits: smoking|chewing_tobacco|gutkha_paan|alcohol|bruxism[]; vitals: VitalsRead[]; flags: MedicalFlag[]`
- **`MedicalItemCreate`**: `kind: allergy|condition|medication; code*: drug|material|food|other|diabetes|hypertension|cardiac|pacemaker|bleeding_disorder|anticoagulants|pregnancy|asthma|epilepsy|hepatitis|hiv|bisphosphonates|other?; name*: string (≤120 ch)?; severity*: mild|moderate|severe|unknown?; detail*: string (≤300 ch)?`
- **`MedicalItemRead`**: `id: uuid; kind: allergy|condition|medication; code: string?; name: string; severity: mild|moderate|severe|unknown?; detail: string?; created_by_name: string; created_at: date-time; removed_at: date-time?; removed_by_name: string?; remove_reason: string?`
- **`MedicalItemRemove`**: `reason*: string (≤300 ch)?`
- **`HabitsWrite`**: `habits: smoking|chewing_tobacco|gutkha_paan|alcohol|bruxism[] (≤5 items)`
- **`VitalsCreate`**: `appointment_id*: uuid?; chief_complaint*: string (≤500 ch)?; bp_systolic*: int (≥50, ≤300)?; bp_diastolic*: int (≥30, ≤200)?; pulse*: int (≥20, ≤250)?; blood_sugar*: int (≥20, ≤800)?; sugar_kind*: fasting|random|post_meal?`
- **`VitalsRead`**: `id: uuid; appointment_id: uuid?; chief_complaint: string?; bp_systolic: int?; bp_diastolic: int?; pulse: int?; blood_sugar: int?; sugar_kind: fasting|random|post_meal?; recorded_by_name: string; created_at: date-time`
- **`MedicalFlag`**: `kind: allergy|condition|alert; text: string; severe*: bool=false`

- Every write returns the whole updated record.
- **Allergy:** `code` is the type (`drug`, `material`, `food`, `other`) and `name` is required. **Condition:** `code` is from the
  checklist; `name` is needed only for `other`; no severity. **Medicine:** only `name` and an optional `detail`. Wrong mixes are 422;
  adding the same allergy or condition twice is 409.
- **Vitals:** both blood pressure numbers together, the lower one smaller; `blood_sugar` needs `sugar_kind`; at least one reading or
  a chief complaint.
- `flags` is the red banner. `severe` is true for severe allergies and for blood thinners, bleeding disorder, pacemaker and
  pregnancy.

### Notes (clinical staff only)

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/notes` | `patients.all` or `patients.contact` or `patients.own` | - | `NoteRead[]` | Notes, newest first |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/notes` | `patients.all` or `patients.contact` or `patients.own` | `NoteCreate` | 201 `NoteRead` | Adds a note, optionally for a visit |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/notes/{note_id}/amendments` | `patients.all` or `patients.contact` or `patients.own` | `AmendmentCreate` | 201 `NoteRead` | Adds a correction under your own note |

- **`NoteRead`**: `id: uuid; author_id: uuid; author_name: string; body: string; created_at: date-time; visit: NoteVisit?; amendments: AmendmentRead[]; can_amend: bool`
- **`NoteVisit`**: `id: uuid; starts_at: date-time; treatment: string?`
- **`AmendmentRead`**: `id: uuid; author_name: string; reason: string; body: string; created_at: date-time`
- **`NoteCreate`**: `body: string (≥1 ch, ≤10000 ch); appointment_id*: uuid?`
- **`AmendmentCreate`**: `reason: string (≥3 ch, ≤500 ch); body: string (≥1 ch, ≤10000 ch)`

Notes are never edited or deleted. Only the author can correct one (403). Patients never see notes.

### Files, photos and drawings

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/documents` | `patients.all` or `patients.contact` or `patients.own` | - | `Patient:DocumentRead[]` | The files you may see, newest first |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/documents` | `patients.all` or `patients.contact` or `patients.own` | form: `kind: xray\|photo\|report\|prescription\|referral\|consent\|id_proof\|insurance\|other; file: string; title*: string (≤200 ch)?; taken_on*: date?; appointment_id*: uuid?; teeth*: string (≤120 ch)?; photo_view*: intraoral_front\|intraoral_upper\|intraoral_lower\|intraoral_left\|intraoral_right\|face_front\|face_profile\|smile\|other?; photo_stage*: before\|progress\|after?; pair_of*: uuid?` | 201 `Patient:DocumentRead` | Uploads a file |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/documents/{document_id}` | `patients.all` or `patients.contact` or `patients.own` | - | file or plain JSON (see text) | The file itself. Opening it is logged |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/documents/{document_id}/remove` | `patients.all` or `patients.contact` or `patients.own` | `DocumentRemove` | 204 | Hides it, with a reason. By its uploader or the owner |
| **PATCH** `/clinics/{clinic_id}/patients/{patient_id}/documents/{document_id}/photo` | `patients.all` or `patients.contact` or `patients.own` | `PhotoUpdate` | `Patient:DocumentRead` | A photo's view, stage, before/after pair, and sharing with the patient |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/documents/{document_id}/annotations` | `patients.all` or `patients.contact` or `patients.own` | - | `AnnotationRead` | The latest drawing over the image |
| **PUT** `/clinics/{clinic_id}/patients/{patient_id}/documents/{document_id}/annotations` | `patients.all` or `patients.contact` or `patients.own` | `AnnotationWrite` | `AnnotationRead` | Saves a new version of the drawing |

- **`Patient:DocumentRead`**: `id: uuid; kind: xray|photo|report|prescription|referral|consent|id_proof|insurance|other; title: string; taken_on: date?; teeth*: string[]=[]; appointment_id*: uuid?; filename: string; content_type: string; size_bytes: int; uploaded_by_name: string; created_at: date-time; can_remove: bool; photo_view*: intraoral_front|intraoral_upper|intraoral_lower|intraoral_left|intraoral_right|face_front|face_profile|smile|other?; photo_stage*: before|progress|after?; pair_of*: uuid?; shared_with_patient*: bool=false; annotated*: bool=false`
- **`DocumentRemove`**: `reason: string (≥3 ch, ≤300 ch)`
- **`PhotoUpdate`**: `photo_view*: intraoral_front|intraoral_upper|intraoral_lower|intraoral_left|intraoral_right|face_front|face_profile|smile|other?; photo_stage*: before|progress|after?; pair_of*: uuid?; shared_with_patient*: bool?`
- **`AnnotationRead`**: `shapes: Shape[]; author_name: string?; created_at: date-time?; versions: int`
- **`AnnotationWrite`**: `shapes: Shape[] (≤60 items)`
- **`Shape`**: `type: circle|arrow|text; x: int (≥0, ≤1000); y: int (≥0, ≤1000); x2*: int (≥0, ≤1000)?; y2*: int (≥0, ≤1000)?; r*: int (≥5, ≤500)?; text*: string (≤80 ch)?; color*: red|yellow|green|blue|white="red"`

- `teeth` in the upload form is a comma-separated string (`35,36`), 16 at most, in FDI numbers. `photo_view`, `photo_stage` and
  `pair_of` count only for `kind: photo`. The usual upload limits apply (section 1); 300 files per patient.
- The front desk sees consent forms, ID, insurance and "other" files, plus anything it uploaded itself.
- Drawings use a 1000 × 1000 grid over the image, whatever its real size. The image is never changed.
- A photo reaches the patient only after `shared_with_patient: true`. An X-ray upload notifies the patient.

### Dental chart and gums (clinical staff only)

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/chart` | `patients.all` or `patients.contact` or `patients.own` | ?`as_of*: date-time?` | `ChartRead` | Each tooth's state now, or as it stood at `as_of` |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/chart` | `patients.all` or `patients.contact` or `patients.own` | `ChartEntryCreate` | 201 `ChartRead` | Adds a finding for 1 to 16 teeth; returns the whole chart |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/perio` | `patients.all` or `patients.contact` or `patients.own` | - | `PerioRead[]` | The last 20 gum exams |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/perio` | `patients.all` or `patients.contact` or `patients.own` | `PerioCreate` | 201 `PerioRead` | Records a gum exam |

- **`ChartRead`**: `entries: ChartEntryRead[]; teeth: map<ToothState>; as_of: date-time?; compare_at: date-time?`
- **`ToothState`**: `tooth: string; conditions: ToothCondition[]; planned: PlannedWork[]; xrays: ToothXray[]; has_history: bool`
- **`ToothCondition`**: `condition: healthy|caries|filling|crown|root_canal|missing|implant|bridge|extraction_needed|veneer|sealant; surfaces*: M|O|D|B|L[]=[]; group*: string[]=[]`
- **`PlannedWork`**: `plan_id: uuid; plan_number: int; item_id: uuid; treatment: string; status: string`
- **`ToothXray`**: `id: uuid; title: string; kind: string; taken_on: date?; created_at: date-time`
- **`ChartEntryRead`**: `id: uuid; number: int; code: string; teeth: string[]; condition: healthy|caries|filling|crown|root_canal|missing|implant|bridge|extraction_needed|veneer|sealant; surfaces: M|O|D|B|L[]; note: string?; appointment_id: uuid?; author_name: string; created_at: date-time`
- **`ChartEntryCreate`**: `teeth: string (/^([1-4][1-8]|[5-8][1-5])$/)[] (≥1 items, ≤16 items); condition: healthy|caries|filling|crown|root_canal|missing|implant|bridge|extraction_needed|veneer|sealant; surfaces*: M|O|D|B|L[] (≤5 items); note*: string (≤500 ch)?; appointment_id*: uuid?`
- **`PerioRead`**: `id: uuid; readings: map<PerioTooth>; note: string?; appointment_id: uuid?; recorded_by_name: string; created_at: date-time; deep_sites: int; bleeding_sites: int`
- **`PerioTooth`**: `pd: int (≥0, ≤15)[] (≥6 items, ≤6 items); bop: bool[] (≥6 items, ≤6 items); mobility*: int (≥0, ≤3)=0`
- **`PerioCreate`**: `readings: {…}; note*: string (≤500 ch)?; appointment_id*: uuid?`

- Teeth use FDI numbers: permanent 11 to 48, milk teeth 51 to 85. Surfaces are `M O D B L`.
- `caries` and `filling` need surfaces; `sealant` defaults to `O`; others take none. A `bridge` needs at least two teeth.
- The chart is a log: entries are never edited. `healthy` clears a tooth, `missing` and `implant` replace everything on it, a
  filling clears decay on its surfaces, a crown clears all decay.
- `teeth` holds only teeth with something on them. Pass `compare_at` back as `as_of` for a before/after view.
- `pd` and `bop` have six values each: buccal distal, mid, mesial, then lingual distal, mid, mesial.

## 18. Clinic: treatment plans

Clinical staff only (403 for the front desk). A visiting consultant sees only the plans they wrote. **Money here is whole
rupees**, unlike bills, which are in paise.

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/patients/treatment-catalog` | `patients.all` or `patients.contact` or `patients.own` | - | `CatalogTreatment[]` | Treatments with fees to start from: the clinic's own first, then the rest of FMD's list |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/plans` | `patients.all` or `patients.contact` or `patients.own` | - | `PlanRead[]` | The patient's plans, newest first |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/plans` | `patients.all` or `patients.contact` or `patients.own` | `PlanCreate` | 201 `PlanRead` | Creates a plan or, with `replaces_id`, a new version |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/plans/{plan_id}/present` | `patients.all` or `patients.contact` or `patients.own` | - | `PlanRead` | Shows a draft to the patient |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/plans/{plan_id}/decision` | `patients.all` or `patients.contact` or `patients.own` | `PlanDecision` | `PlanRead` | Records the patient's answer at the clinic |
| **PATCH** `/clinics/{clinic_id}/patients/{patient_id}/plans/{plan_id}/items/{item_id}` | `patients.all` or `patients.contact` or `patients.own` | `PlanItemUpdate` | `PlanRead` | Changes a line's price, discount, insurer's part, phase, dentist or status |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/plans/{plan_id}/items/{item_id}/done` | `patients.all` or `patients.contact` or `patients.own` | `ItemDone` | `PlanRead` | Marks work done; can update the chart and make a bill |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/plans/{plan_id}/consent` | `patients.all` or `patients.contact` or `patients.own` | - | `string` | The consent text to show before signing (a JSON string) |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/plans/{plan_id}/consent` | `patients.all` or `patients.contact` or `patients.own` | `ConsentSign` | 201 `PlanRead` | The patient signs on the clinic's device |

**Shapes**

- **`CatalogTreatment`**: `code: string?; name: string; fee_min: int?; fee_max: int?; offered: bool; last_fee: int?`
- **`PlanRead`**: `id: uuid; number: int; code*: string=""; name*: string?; status: draft|proposed|accepted|partially_accepted|declined|deferred|superseded|completed; note: string?; items: PlanItemRead[]; subtotal: int; discount: int; total: int; totals*: PlanTotals?; options*: map<int>={}; chosen_option*: A|B|C?; insurer*: string?; insurance_plan*: string?; insurance_coverage*: int?; replaces_number: int?; decline_reason: cost|second_opinion|not_urgent|fear|time|other?; decided_at: date-time?; decided_by_name: string?; decided_name*: string?; decided_channel*: clinic|app|tablet?; consent*: ConsentRead?; changes*: PlanChangeRead[]=[]; notice*: string?; appointment_id*: uuid?; created_by_name: string; created_at: date-time`
- **`PlanItemRead`**: `id: uuid; treatment_code: string?; treatment: string; tooth: string?; surfaces*: M|O|D|B|L[]=[]; qty: int; fee: int; discount*: int=0; price*: int=0; insurer*: int=0; patient*: int=0; phase*: int=1; option*: A|B|C?; status*: proposed|planned|in_progress|done|cancelled="proposed"; chart_entry_id*: uuid?; chart_code*: string?; dentist_id*: uuid?; dentist_name*: string?; billed*: bool=false; done_at: date-time?; done_by_name: string?; appointment_id*: uuid?; done_note*: string?; materials*: string?`
- **`PlanTotals`**: `price: int; insurer: int; patient: int; done: int; open: int`
- **`PlanChangeRead`**: `item_id: uuid; treatment: string; field: string; old_value: string?; new_value: string?; reason: string?; changed_by_name: string?; created_at: date-time`
- **`ConsentRead`**: `signed_name: string; channel: app|tablet; signed_at: date-time`
- **`PlanCreate`**: `items: PlanItemWrite[] (≥1 items, ≤60 items); name*: string (≤120 ch)?; note*: string (≤1000 ch)?; discount*: int (≥0, ≤10000000)=0; replaces_id*: uuid?; appointment_id*: uuid?; draft*: bool=false`
- **`PlanItemWrite`**: `treatment_code*: string (≤40 ch)?; treatment: string (≥2 ch, ≤120 ch); tooth*: string (/^([1-4][1-8]|[5-8][1-5])$/)?; surfaces*: M|O|D|B|L[] (≤5 items); qty*: int (≥1, ≤32)=1; fee: int (≥0, ≤10000000); discount*: int (≥0, ≤10000000)=0; insurer*: int (≥0, ≤10000000)?; phase*: int (≥1, ≤9)=1; option*: A|B|C?; chart_entry_id*: uuid?; dentist_id*: uuid?`
- **`PlanDecision`**: `decision: accept|decline|defer; reason*: cost|second_opinion|not_urgent|fear|time|other?; option*: A|B|C?; item_ids*: uuid[] (≤60 items)?; by_name*: string (≤200 ch)?`
- **`PlanItemUpdate`**: `fee*: int (≥0, ≤10000000)?; discount*: int (≥0, ≤10000000)?; insurer*: int (≥0, ≤10000000)?; phase*: int (≥1, ≤9)?; dentist_id*: uuid?; status*: planned|in_progress|cancelled?; reason*: string (≤300 ch)?`
- **`ItemDone`**: `appointment_id*: uuid?; note*: string (≤500 ch)?; materials*: string (≤300 ch)?; surfaces*: M|O|D|B|L[]?; chart*: bool=true; add_to_bill*: bool=false`
- **`ConsentSign`**: `signed_name: string (≥2 ch, ≤200 ch); signature: string (≤400000 ch)`

**Plan status**

`draft` → `proposed` → `accepted` / `partially_accepted` / `declined` / `deferred`; then `completed` once every line is done. A
revised plan becomes `superseded`. Lines go `proposed` → `planned` → `in_progress` → `done`, or `cancelled`.

**Rules**

- **Options:** lines marked `A`, `B` or `C` belong to one alternative; lines with none are in all. Give at least two options or none
  (400). Accepting needs an `option` when the plan has them.
- `item_ids` accepts only some lines; the others are cancelled and the plan is `partially_accepted`.
- Declining needs a `reason` (400). A deferred plan can still be answered later. Answering twice, or answering a draft, is 409.
- Only a `draft`, `proposed` or `deferred` plan can be replaced with a new version (409).
- **Changing a line** is allowed until it is billed (then its price is fixed, 409). After the patient has accepted, `reason` is
  required (400). Each change is listed in `changes[]`, and the patient is told when price or status changes.
- If the patient has an insurer and a coverage percent, a line's `insurer` part is worked out unless you send it.
- **Marking done** needs an accepted plan. Fillings, root canals, crowns, implants, veneers, sealants and extractions also add the
  matching entry to the dental chart unless `chart: false`. A filling with no surfaces isn't charted, and `notice` says so.
- `add_to_bill: true` makes a bill at once if you may bill (`billing.collect`); otherwise `notice` says the front desk will.
- **Signatures** are a PNG data URL (`data:image/png;base64,...`), up to 300 KB decoded. The clinic signs only for an accepted plan
  (409). The patient's own signing is in section 10.

## 19. Clinic: tests

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/tests/catalog` | `patients.all` or `patients.contact` or `patients.own` | - | `TestCatalogEntry[]` | The 17 known tests: imaging, chairside and lab |
| **GET** `/clinics/{clinic_id}/tests/open` | `patients.all` or `patients.contact` or `patients.own` | - | `OpenTest[]` | Tests waiting for a result or a review, oldest first (200 at most) |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/tests` | `patients.all` or `patients.contact` or `patients.own` | - | `TestRead[]` | The patient's tests, newest first |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/tests` | `patients.all` or `patients.contact` or `patients.own` | `TestOrder` | 201 `TestRead` | Orders a test (clinical staff) |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/tests/{test_id}/progress` | `patients.all` or `patients.contact` or `patients.own` | `TestProgress` | `TestRead` | Marks it under way |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/tests/{test_id}/result` | `patients.all` or `patients.contact` or `patients.own` | form: `file*: string?; document_id*: uuid?` | `TestRead` | Attaches the result: upload a `file`, or pass a `document_id` already on the record |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/tests/{test_id}/review` | `patients.all` or `patients.contact` or `patients.own` | `TestReview` | `TestRead` | The dentist has read it (clinical staff) |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/tests/{test_id}/cancel` | `patients.all` or `patients.contact` or `patients.own` | `TestCancel` | `TestRead` | Cancels it, with a reason (clinical staff) |

**Shapes**

- **`TestCatalogEntry`**: `code: string; name: string; category: imaging|lab|chairside|other; teeth: needed|optional|none; in_clinic: bool`
- **`TestOrder`**: `code: string (≤30 ch); name*: string (≥2 ch, ≤120 ch)?; teeth*: string[] (≤16 items); place*: in_clinic|outside?; lab_name*: string (≤120 ch)?; clinical_question*: string (≤500 ch)?; patient_instructions*: string (≤300 ch)?; appointment_id*: uuid?`
- **`TestRead`**: `id: uuid; patient_id: uuid; code: string; name: string; category: imaging|lab|chairside|other; teeth: string[]; place: in_clinic|outside; lab_name: string?; clinical_question: string?; patient_instructions: string?; status: ordered|in_progress|result_in|reviewed|cancelled; appointment_id: uuid?; ordered_by_name: string; created_at: date-time; in_progress_at: date-time?; result_document_id: uuid?; result_at: date-time?; reviewed_at: date-time?; reviewed_by_name: string?; review_note: string?; cancelled_at: date-time?; cancel_reason: string?; can_progress*: bool=false; can_attach*: bool=false; can_review*: bool=false; can_cancel*: bool=false`
- **`OpenTest`**: `test: TestRead; patient_name: string; patient_number: int`
- **`TestProgress`**: `lab_name*: string (≤120 ch)?`
- **`TestReview`**: `review_note*: string (≤1000 ch)?`
- **`TestCancel`**: `reason: string (≥3 ch, ≤300 ch)`

- **Status:** `ordered` → `in_progress` (optional) → `result_in` → `reviewed`, or `cancelled` before a result. Anything else is 409.
- Use the `can_progress`, `can_attach`, `can_review` and `can_cancel` flags to show buttons.
- Use code `other` with a `name` for a test not in the list. When the catalogue says `teeth: "needed"`, teeth are required (400).
- The front desk may move a test along and attach results, but gets null for `clinical_question`, `review_note` and
  `cancel_reason`. A visiting consultant sees only tests they ordered. At most 40 open tests per patient (409).
- The patient is told when a test is ordered and when its result is in. `result_document_id` on the
  patient's side stays null until the test is reviewed. The file itself, though, is an X-ray or report on the record, so it
  already appears in the patient's `documents[]` (section 10) as soon as it is uploaded.

## 20. Clinic: prescriptions

`rx.write` is held by dentists. The front desk can see and reprint prescriptions; a visiting consultant sees only their own.

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/drugs` | `rx.write` | ?`q: string (≥2 ch, ≤60 ch); limit*: int (≥1, ≤30)=12` | `DrugRead[]` | Medicine search by name or brand (2 characters or more) |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/rx-setup` | `rx.write` | - | `RxSetup` | What the writer needs: warnings, templates, dose patterns, and whether you can issue |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/rx-check` | `rx.write` | `RxItemWrite[]` | `AllergyConflict[]` | Checks medicines against allergies and medical history. Body is a plain list |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/prescriptions` | `patients.all` or `patients.contact` or `patients.own` | - | `RxRead[]` | The patient's prescriptions, newest first |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/prescriptions` | `rx.write` | `RxCreate` | 201 `RxRead` | Issues one |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/prescriptions/{rx_id}` | `patients.all` or `patients.contact` or `patients.own` | ?`print*: bool=False` | `RxRead` | One prescription. `print=true` logs a printout |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/prescriptions/{rx_id}/sign` | `rx.write` | - | `RxSignStart` | Signs it digitally (author only) |
| **POST** `/clinics/{clinic_id}/rx-templates` | `rx.write` | `RxTemplateWrite` | 201 `RxTemplateRead` | Saves a template |
| **PUT** `/clinics/{clinic_id}/rx-templates/{template_id}` | `rx.write` | `RxTemplateWrite` | `RxTemplateRead` | Replaces it |
| **DELETE** `/clinics/{clinic_id}/rx-templates/{template_id}` | `rx.write` | - | 204 | Retires it |

**Shapes**

- **`DrugRead`**: `ref: string; generic: string; brand: string?; strength: string; form: string; classes: string[]; dose: string?; days: int?; timing: after_food|before_food|any?; instructions: string?; source: starter|licensed`
- **`RxSetup`**: `alerts: string[]; templates: RxTemplateRead[]; esign_available: bool; can_issue: bool; cannot_issue_reason: string?; dose_patterns: string[]`
- **`RxTemplateRead`**: `id: uuid; name: string; shared: bool; mine: bool; items: RxItemWrite[]; advice: string?`
- **`RxTemplateWrite`**: `name: string (≥2 ch, ≤80 ch); items: RxItemWrite[] (≥1 items, ≤20 items); advice*: string (≤2000 ch)?; shared*: bool=false`
- **`RxItemWrite`**: `drug_ref*: string (≤80 ch)?; generic: string (≥2 ch, ≤200 ch); brand*: string (≤120 ch)?; strength*: string (≤60 ch)?; form*: string (≤40 ch)?; dose: string (≥1 ch, ≤40 ch); days*: int (≥1, ≤365)?; timing*: after_food|before_food|any?; instructions*: string (≤300 ch)?`
- **`AllergyConflict`**: `generic: string; alert: string; kind*: allergy|condition="allergy"; why*: string?`
- **`RxCreate`**: `items: RxItemWrite[] (≥1 items, ≤20 items); diagnosis*: string (≤300 ch)?; advice*: string (≤2000 ch)?; next_visit*: date?; appointment_id*: uuid?; replaces_id*: uuid?; allergy_override*: string (≥3 ch, ≤300 ch)?`
- **`RxRead`**: `id: uuid; number: int; patient_id: uuid; appointment_id: uuid?; author_id: uuid; author_name: string?; diagnosis: string?; advice: string?; next_visit: date?; allergy_override: string?; replaces_number: int?; replaced_by_number: int?; prescriber: Prescriber; patient: RxPatient; items: RxItemRead[]; signature: RxSignatureRead?; created_at: date-time`
- **`RxItemRead`**: `id: uuid; drug_ref: string?; generic: string; brand: string?; strength: string?; form: string?; dose: string; days: int?; timing: after_food|before_food|any?; instructions: string?`
- **`Prescriber`**: `name: string; council: string?; registration_no: string?; qualifications: string[]; clinic_name: string; address: string; phone: string; emergency_phone: string`
- **`RxPatient`**: `name: string; number: int; age: int?; sex: string?`
- **`RxSignatureRead`**: `status: pending|signed|failed; provider: string; signer_name: string?; created_at: date-time`
- **`RxSignStart`**: `status: signed|pending|failed; redirect_url: string?`

- **Who can issue:** the dentist must be verified on FMD, not suspended and with a current registration, and the clinic needs a full
  address with PIN. Otherwise 409; `rx-setup` gives the same reason early in `cannot_issue_reason`.
- **Warnings:** a clash with an allergy, condition or habit makes issuing 409 unless `allergy_override` carries a reason. The rules are a
  small built-in starter set, not a full interaction database.
- A prescription is **never changed**. To correct one, issue a new one with `replaces_id` (author or owner). One already replaced
  is 409. `next_visit` must be after today.
- `prescriber` and `patient` are copies made at that moment, so old prescriptions keep their old details.
- **Signing:** `ESIGN_PROVIDER` is `none` by default, so this route is 503 `Digital signing isn't set up yet. Print the
  prescription and sign it by hand.` Check `esign_available` first. A `pending` answer has a `redirect_url` to finish on.
- **Templates** are yours alone unless `shared: true`, which only the owner can make or change (403).
- Drug search uses FMD's starter list; with `DRUG_DB_PROVIDER=http` a licensed list comes first (`source: "licensed"`).

## 21. Clinic: billing and follow-ups

`billing.collect` (owner, front desk) makes bills and takes money. `money.manage` and `money.view` are the owner's alone. Dentists who
aren't owners have none of these. **Every `*_paise` field is paise; `fee`, `discount` and `lab_cost` in requests are whole rupees.**

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/billing/setup` | `billing.collect` | - | `BillingSetup` | Price list and settings |
| **PUT** `/clinics/{clinic_id}/billing/prices` | `money.manage` | `PricesWrite` | `BillingSetup` | Replaces the whole price list (300 at most) |
| **PUT** `/clinics/{clinic_id}/billing/settings` | `money.manage` | `BillingSettings` | `BillingSetup` | GSTIN and the front desk's discount limit |
| **GET** `/clinics/{clinic_id}/billing/summary` | `money.view` | ?`start: date; end: date` | `BillingSummary` | Totals for a period, up to a year |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/billable` | `billing.collect` | - | `Billable[]` | Finished plan work not billed yet |
| **GET** `/clinics/{clinic_id}/bills` | `billing.collect` | ?`patient_id*: uuid?; status*: open\|paid\|void\|due?; q*: string (≤100 ch)?; start*: date?; end*: date?; limit*: int (≥1, ≤200)=50; offset*: int (≥0)=0` | `BillPage` | Bills, newest first. `q` matches name, mobile or bill number; `status=due` means open |
| **POST** `/clinics/{clinic_id}/bills` | `billing.collect` | `BillCreate` | 201 `BillRead` | Makes a bill, optionally with a first payment |
| **GET** `/clinics/{clinic_id}/bills/{bill_id}` | `billing.collect` | - | `BillRead` | One bill. Opening it is logged |
| **GET** `/clinics/{clinic_id}/bills/{bill_id}/receipt` | `billing.collect` | - | `Receipt` | The bill with the clinic's header, to print |
| **POST** `/clinics/{clinic_id}/bills/{bill_id}/payments` | `billing.collect` | `PaymentCreate` | 201 `BillRead` | Records money received at the desk |
| **POST** `/clinics/{clinic_id}/bills/{bill_id}/void` | `money.manage` | `VoidBill` | `BillRead` | Cancels a bill nobody has paid on |
| **POST** `/clinics/{clinic_id}/bills/{bill_id}/credit-notes` | `money.manage` | `CreditNoteCreate` | 201 `BillRead` | Takes an amount off a bill, refunding any excess |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/advance` | `billing.collect` | - | `AdvanceRead` | The patient's advance and its history |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/advance` | `billing.collect` | `AdvanceDeposit` | 201 `AdvanceRead` | Takes money in advance |
| **POST** `/clinics/{clinic_id}/patients/{patient_id}/advance/refund` | `money.manage` | `AdvanceRefund` | `AdvanceRead` | Hands some back |
| **GET** `/clinics/{clinic_id}/billing/cash-day` | `billing.collect` | ?`day*: date?` | `CashDay` | A day's money by mode, and its close. Today by default |
| **POST** `/clinics/{clinic_id}/billing/cash-close` | `billing.collect` | `CashCloseCreate` | 201 `CashDay` | Closes the day with the counted cash |
| **GET** `/clinics/{clinic_id}/follow-ups` | `billing.collect` | - | `FollowUpItem[]` | Today's call list |
| **POST** `/clinics/{clinic_id}/follow-ups` | `billing.collect` | `FollowUpCreate` | 201 `FollowUpRead` | Logs a call |
| **GET** `/clinics/{clinic_id}/patients/{patient_id}/follow-ups` | `billing.collect` | - | `FollowUpRead[]` | Calls about one patient (100 at most) |

**Shapes**

- **`BillingSetup`**: `prices: PriceRead[]; settings: BillingSettings; can_manage: bool`
- **`PriceRead`**: `id: uuid; code: string?; name: string; fee: int; gst_rate: int; active: bool; category*: string?; minutes*: int?; needs_tooth*: bool=false; needs_surfaces*: bool=false; lab_cost*: int?; tax_category*: exempt|taxable="exempt"`
- **`BillingSettings`**: `gstin*: string (/^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/)?; desk_discount_cap: int (≥0, ≤100)`
- **`PricesWrite`**: `prices: PriceWrite[] (≤300 items)`
- **`PriceWrite`**: `code*: string (≤40 ch)?; name: string (≥2 ch, ≤120 ch); fee: int (≥0, ≤10000000); gst_rate*: 0|5|12|18=0; active*: bool=true; category*: string (≤40 ch)?; minutes*: int (≥5, ≤480)?; needs_tooth*: bool=false; needs_surfaces*: bool=false; lab_cost*: int (≥0, ≤10000000)=0; tax_category*: exempt|taxable?`
- **`BillCreate`**: `patient_id: uuid; appointment_id*: uuid?; lines: BillLineWrite[] (≥1 items, ≤60 items); discount_reason*: returning|family|senior|staff|camp|plan_package|goodwill|other?; note*: string (≤500 ch)?; payment*: FirstPayment?`
- **`BillLineWrite`**: `price_id*: uuid?; plan_item_id*: uuid?; description*: string (≥2 ch, ≤120 ch)?; fee*: int (≥0, ≤10000000)?; qty*: int (≥1, ≤32)=1; discount*: int (≥0, ≤10000000)=0`
- **`FirstPayment`**: `amount_paise: int (≤1000000000, >0); mode: upi|cash|card|bank|insurance|emi|advance; reference*: string (≤100 ch)?`
- **`PaymentCreate`**: `amount_paise: int (≤1000000000, >0); mode: upi|cash|card|bank|insurance|emi|advance; reference*: string (≤100 ch)?`
- **`BillPage`**: `items: BillRead[]; total: int`
- **`BillRead`**: `id: uuid; number: int; invoice_number*: string=""; patient_id: uuid; patient_name: string; patient_number: int; patient_phone: string?; appointment_id: uuid?; status: open|paid|void; lines: BillLineRead[]; subtotal_paise: int; discount_paise: int; discount_reason: returning|family|senior|staff|camp|plan_package|goodwill|other?; gst_paise: int; total_paise: int; paid_paise: int; credited_paise*: int=0; refunded_paise*: int=0; balance_paise: int; note: string?; payments: PaymentRead[]; credit_notes*: CreditNoteRead[]=[]; created_by_name: string; created_by_former*: bool=false; created_at: date-time; void_reason: string?; voided_at: date-time?; voided_by_name: string?; voided_by_former*: bool=false`
- **`BillLineRead`**: `description: string; tooth: string?; qty: int; unit_fee_paise: int; discount_paise: int; gst_rate: int; gst_paise: int; amount_paise: int`
- **`PaymentRead`**: `id: uuid; receipt_number*: string?; amount_paise: int; mode: upi|cash|card|bank|insurance|emi|advance; reference: string?; received_by_name: string; received_by_former*: bool=false; received_at: date-time`
- **`CreditNoteRead`**: `id: uuid; number: string; amount_paise: int; gst_paise: int; reason: string; refund_paise: int; refund_mode: cash|upi|bank|card|advance?; refund_reference: string?; created_by_name: string; created_at: date-time`
- **`CreditNoteCreate`**: `amount_paise: int (≤1000000000, >0); reason: string (≥3 ch, ≤300 ch); refund_mode*: cash|upi|bank|card|advance?; refund_reference*: string (≤100 ch)?; refund_to_original*: bool=false`
- **`VoidBill`**: `reason: string (≥3 ch, ≤300 ch)`
- **`Billable`**: `plan_item_id: uuid; plan_number: int; treatment: string; tooth: string?; qty: int; fee: int; discount*: int=0; done_at: date-time`
- **`Receipt`**: `clinic: ClinicHeader; bill: BillRead; pay_online*: bool=false`
- **`ClinicHeader`**: `name: string; address: string; phone: string?; gstin: string?`
- **`AdvanceRead`**: `balance_paise: int; entries: AdvanceEntry[]`
- **`AdvanceEntry`**: `id: uuid; kind: deposit|applied|from_credit|refunded; amount_paise: int; mode: upi|cash|card|bank|insurance|emi?; reference: string?; receipt_number: string?; bill_invoice_number: string?; note: string?; created_by_name: string; created_at: date-time`
- **`AdvanceDeposit`**: `amount_paise: int (≤1000000000, >0); mode: upi|cash|card|bank; reference*: string (≤100 ch)?; note*: string (≤300 ch)?`
- **`AdvanceRefund`**: `amount_paise: int (≤1000000000, >0); mode: upi|cash|card|bank; reference*: string (≤100 ch)?; note*: string (≤300 ch)?`
- **`CashDay`**: `day: date; flows: ModeFlow[]; cash_expected_paise: int; online_in_paise*: int=0; closed: CashCloseRead?; recent*: CashCloseRead[]=[]`
- **`ModeFlow`**: `mode: upi|cash|card|bank|insurance|emi; in_paise: int; out_paise: int`
- **`CashCloseRead`**: `day: date; cash_expected_paise: int; cash_counted_paise: int; difference_paise: int; note: string?; closed_by_name: string; closed_at: date-time`
- **`CashCloseCreate`**: `day: date; cash_counted_paise: int (≥0, ≤1000000000); note*: string (≤300 ch)?`
- **`BillingSummary`**: `start: date; end: date; collected_paise: int; billed_paise: int; discount_paise: int; outstanding_paise: int; outstanding_bills: int; voided_bills: int; by_mode: ModeTotal[]; by_day: DayTotal[]; by_staff: StaffTotal[]; discounts: DiscountRow[]; plans_presented: int; plans_accepted: int; plans_declined: int`
- **`ModeTotal`**: `mode: upi|cash|card|bank|insurance|emi|advance; amount_paise: int; count: int`
- **`DayTotal`**: `day: date; amount_paise: int`
- **`StaffTotal`**: `name: string; former*: bool=false; amount_paise: int; count: int`
- **`DiscountRow`**: `bill_number: int; patient_name: string; amount_paise: int; reason: returning|family|senior|staff|camp|plan_package|goodwill|other; given_by: string; created_at: date-time`
- **`FollowUpItem`**: `kind: dues|plan|recall|missed|unbilled|other; patient_id: uuid; patient_name: string; patient_number: int; phone: string?; detail: string; amount_paise: int?; since: date-time?; last_outcome: no_answer|will_come|booked|will_pay|paid|not_interested|wrong_number|other?; last_note: string?; last_at: date-time?`
- **`FollowUpCreate`**: `patient_id: uuid; kind: dues|plan|recall|missed|unbilled|other; outcome: no_answer|will_come|booked|will_pay|paid|not_interested|wrong_number|other; note*: string (≤500 ch)?; next_on*: date?`
- **`FollowUpRead`**: `id: uuid; kind: dues|plan|recall|missed|unbilled|other; outcome: no_answer|will_come|booked|will_pay|paid|not_interested|wrong_number|other; note: string?; next_on: date?; created_by_name: string; created_by_former*: bool=false; created_at: date-time`

**Making a bill**

- Each line has exactly one of `price_id` (price list), `plan_item_id` (finished plan work) or `description` with `fee` (owner only).
  Work already billed is 409.
- GST comes from the price list: `(fee × qty − discount) × rate`, rounded to the paisa.
- Any extra discount needs a `discount_reason` (400). The front desk can't go over `desk_discount_cap` percent (403). Discounts
  already agreed in the plan don't count towards it.
- A bill can't be edited. `number` counts up per clinic; `invoice_number` looks like `INV-2026-00042` and restarts each April.

**Money**

- Modes: `upi`, `cash`, `card`, `bank`, `insurance`, `emi`, and `advance` (spends the patient's advance, so no receipt number).
- Paying more than is due is 400; paying a paid or void bill, or repeating a payment `reference`, is 409.
- A bill with money on it can't be voided (409): use a **credit note**. If the patient has then paid too much, say how it goes back
  with `refund_mode`, or send `refund_to_original: true` to return an online payment. 400 if neither is given.
- **Closing the day:** `cash_counted_paise` different from expected needs a `note` (400). Once per day (409), today or up to 7 days
  back.

**Follow-up list**

| `kind` | Who is on it |
| --- | --- |
| `dues` | Any open bill |
| `plan` | A proposed or deferred plan older than 3 days |
| `recall` | Last visit over 180 days ago and nothing booked |
| `missed` | A no-show in the last 60 days, nothing booked |
| `unbilled` | A finished visit in the last 60 days with no bill |

Logging a call with `next_on` hides that item until that day. `not_interested` or `wrong_number` without a date hides it for good.

## 22. Clinic: online payments

**Off by default** (`PAYMENTS_ENABLED=false`). Then `GET .../payments/account` answers `{enabled: false}` and actions are 404. When on,
each clinic has its own Razorpay account opened through FMD, and money goes straight to the clinic's bank.

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/payments/account` | `billing.collect` | - | `PaymentAccountRead` | The clinic's payment account and what it still needs |
| **POST** `/clinics/{clinic_id}/payments/account` | `money.manage` | `PaymentAccountCreate` | 201 `PaymentAccountRead` | Opens it. 5/hour per clinic |
| **POST** `/clinics/{clinic_id}/payments/account/refresh` | `money.manage` | - | `PaymentAccountRead` | Asks the provider for the status now |
| **PUT** `/clinics/{clinic_id}/payments/account/paused` | `money.manage` | `PausedWrite` | `PaymentAccountRead` | Pauses or resumes collecting |
| **GET** `/clinics/{clinic_id}/payments/online` | `billing.collect` | ?`status*: created\|paid\|failed\|cancelled\|expired?; days*: int (≥1, ≤366)=30; limit*: int (≥1, ≤200)=100` | `OnlinePaymentPage` | Online payments of the last `days`, with totals |
| **GET** `/clinics/{clinic_id}/payments/online/{online_id}` | `billing.collect` | - | `OnlinePaymentRead` | One payment; poll it while a QR is on screen |
| **GET** `/clinics/{clinic_id}/payments/payouts` | `money.view` | ?`limit*: int (≥1, ≤100)=30` | `PayoutRead[]` | Money settled to the clinic's bank |
| **GET** `/clinics/{clinic_id}/bills/{bill_id}/online` | `billing.collect` | - | `OnlinePaymentRead[]` | A bill's links, QR codes and checkouts |
| **POST** `/clinics/{clinic_id}/bills/{bill_id}/online/link` | `billing.collect` | `LinkCreate` | 201 `OnlinePaymentRead[]` | Sends a payment link by SMS or email. 60/hour per clinic |
| **POST** `/clinics/{clinic_id}/bills/{bill_id}/online/qr` | `billing.collect` | `QrCreate` | 201 `OnlinePaymentRead` | A one-time UPI QR for the exact amount. 120/hour per clinic |
| **POST** `/clinics/{clinic_id}/bills/{bill_id}/online/{online_id}/cancel` | `billing.collect` | - | `OnlinePaymentRead[]` | Cancels an open link or QR |
| **POST** `/webhooks/payments/razorpay` | signature | - | 204 | For Razorpay only: signed events. 600/min per IP |

**Shapes**

- **`PaymentAccountRead`**: `enabled: bool; status*: none|created|kyc_pending|under_review|needs_clarification|active|suspended|rejected="none"; can_collect*: bool=false; paused*: bool=false; pre_kyc_limit_paise*: int=0; collected_before_kyc_paise*: int=0; requirements*: {…}[]=[]; business_type*: individual|proprietorship|partnership|llp|private_limited|public_limited|trust|society?; legal_name*: string?; pan_last4*: string?; bank_last4*: string?; ifsc*: string?; beneficiary_name*: string?; created_at*: date-time?; status_changed_at*: date-time?; activated_at*: date-time?; can_manage*: bool=false; prefill*: AccountPrefill?`
- **`AccountPrefill`**: `legal_name: string; gstin: string?; contact_name: string; contact_email: string?; contact_phone: string; address_ok: bool`
- **`PaymentAccountCreate`**: `business_type: individual|proprietorship|partnership|llp|private_limited|public_limited|trust|society; legal_name: string (≥3 ch, ≤200 ch); pan: string (≥10 ch, ≤10 ch); bank_account: string (/^[0-9]{9,18}$/); bank_account_confirm: string; ifsc: string (≥11 ch, ≤11 ch); beneficiary_name: string (≥3 ch, ≤120 ch); contact_email: string (≥5 ch, ≤320 ch, /^[^@\s]+@[^@\s]+\.[^@\s]+$/); accept_terms: true`
- **`PausedWrite`**: `paused: bool`
- **`OnlinePaymentPage`**: `items: OnlinePaymentRead[]; paid_paise: int; fees_paise: int`
- **`OnlinePaymentRead`**: `id: uuid; bill_id: uuid?; bill_number: string?; patient_id: uuid; patient_name: string?; patient_number: int?; channel: app|link|qr; amount_paise: int; status: created|paid|failed|cancelled|expired; url: string?; expires_at: date-time; sent_via: string[]; created_by_name: string; created_at: date-time; paid_at: date-time?; method: string?; fee_paise: int?; tax_paise: int?; refunded_paise: int; refund_pending_paise*: int=0; failure_reason*: string?; patient_phone*: string?`
- **`LinkCreate`**: `amount_paise*: int (≤1000000000, >0)?; expire_hours*: int (≥1, ≤720)=72; channels*: sms|email[] (≤2 items)`
- **`QrCreate`**: `amount_paise*: int (≤1000000000, >0)?`
- **`PayoutRead`**: `id: uuid; amount_paise: int; fees_paise: int; tax_paise: int; utr: string?; status: string; settled_at: date-time`

- **Opening the account** needs the clinic's full address and the owner's mobile (400). PAN and bank number are passed to the provider;
  FMD keeps only the last 4 characters. A second one is 409 unless the first was rejected.
- **Account status:** `none`, `created`, `kyc_pending`, `under_review`, `needs_clarification`, `active`, `suspended`, `rejected`.
  Use `can_collect` to decide what to show. Before KYC is complete, total collections are capped (₹15,000 by default, 409 above).
- One live link per bill (409). A new QR closes the old one. Links last 72 hours by default, up to 30 days; a QR 15 minutes.
- When a bill is paid, its other open links and QRs are closed. Money above what is due becomes the patient's advance.
- **Webhook:** the raw body is checked against `X-Razorpay-Signature` (403 if wrong), and each event is handled once.
- In development, `PAYMENTS_PROVIDER=log` fakes the provider. It has no QR image (`url` is null) and `refresh` fails with 400.

## 23. Clinic: menu counts, privacy requests, audit log

### Menu counts

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/shell/counts` | `clinic.view` | - | `ShellCounts` | The number beside each menu item: what needs doing now |

- **`ShellCounts`**: `calendar*: int?; requests*: int?; billing*: int?; follow_ups*: int?; privacy*: int?; staff*: int?`

A count is null when the person may not see that area. `calendar` = visits still to come today; `requests` = FMD requests waiting;
`billing` = open bills with money owed; `follow_ups` = today's call list; `privacy` = open data requests; `staff` = dentists asking to
join. Dentists without `schedule.all` get their own visits only.

### Privacy requests

When someone deletes their FMD account and asks for it, each clinic holding their record gets a request (see
[section 4](#4-account-and-deletion)). The clinic decides, not FMD. Owner only.

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/data-requests` | `privacy.manage` | - | `ClinicDataRequestRead[]` | All requests, open ones first by due date |
| **POST** `/clinics/{clinic_id}/data-requests/{request_id}/decision` | `privacy.manage` | `ClinicDecision` | `ClinicDataRequestRead` | Erase, or keep with a legal reason |

**Shapes**

- **`ClinicDataRequestRead`**: `id: uuid; reference: string; kind: string; status: string; created_at: date-time; due_at: date-time; decided_at: date-time?; decision_note: string?; patients: RequestPatient[]; keep_until*: date?`
- **`RequestPatient`**: `id: uuid; number: int; full_name: string; erased: bool`
- **`ClinicDecision`**: `decision: erase|keep; legal_basis*: dental_records|tax_records|ongoing_treatment|legal_claim?; retain_until*: date?; note*: string (≤1000 ch)?`

- The clinic has `DATA_REQUEST_DUE_DAYS` (90) to answer.
- **`erase`** is allowed only when `CLINICAL_RETENTION_YEARS` (5) have passed since the patient's last activity and no visit is coming up
  (400). It clears the patient's identity; clinical notes and bills stay, without a name. Status becomes `completed`.
- **`keep`** needs `legal_basis` (`dental_records`, `tax_records`, `ongoing_treatment` or `legal_claim`) and a future `retain_until` (422), not
  earlier than `keep_until` (400). Status becomes `rejected`.
- An answered request can't be answered again (409).

### Audit log

Who did what in the clinic and when. Owner only (`audit.view`). Every changing route under `/clinics/{clinic_id}` writes one entry when
it succeeds (except the prescription safety check, which changes nothing); a failed call writes nothing. Opening a patient, a file, a prescription or a bill is also logged, at most once in 15 minutes
per person and record.

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/clinics/{clinic_id}/audit` | `audit.view` | ?`actor*: uuid?; category*: string?; action*: string?; patient*: uuid?; target_type*: string?; target_id*: string?; important*: bool=False; since*: date?; until*: date?; before*: int?; seq*: int?; limit*: int (≥1, ≤200)=50` | `AuditPage` | Newest first. For the next page send `next_before` as `before` |
| **GET** `/clinics/{clinic_id}/audit/filters` | `audit.view` | - | `AuditFilters` | The people, categories and actions to filter by, with labels |
| **GET** `/clinics/{clinic_id}/audit/verify` | `audit.view` | - | `AuditVerification` | Re-checks the whole log for changed or missing entries |
| **GET** `/clinics/{clinic_id}/audit/export` | `audit.view` | ?`actor*: uuid?; category*: string?; action*: string?; patient*: uuid?; target_type*: string?; target_id*: string?; important*: bool=False; since*: date?; until*: date?` | file or plain JSON (see text) | The filtered log as CSV (50,000 rows at most). The download is itself logged |

**Shapes**

- **`AuditPage`**: `items: AuditEntry[]; next_before: int?`
- **`AuditEntry`**: `seq: int; occurred_at: date-time; action: string; summary: string; category: string; category_label: string; important: bool; actor: AuditActor; target: AuditTarget?; patient: AuditPatient?; details: {…}; ip: string?; user_agent: string?; hash: string; prev_hash: string`
- **`AuditActor`**: `type: string; id: uuid?; name: string; role: string?; engagement: string?`
- **`AuditTarget`**: `type: string; id: string?; label: string?`
- **`AuditPatient`**: `id: uuid; number: int; name: string?; erased: bool`
- **`AuditFilters`**: `people: FilterOption[]; categories: FilterOption[]; actions: FilterOption[]`
- **`FilterOption`**: `value: string; label: string; category*: string?`
- **`AuditVerification`**: `ok: bool; entries: int; first_seq: int?; last_seq: int?; head_hash: string?; problem: AuditProblem?; checked_at: date-time`
- **`AuditProblem`**: `seq: int; reason: string; message: string`

- Filters combine. `since` and `until` are days in the clinic's timezone, both included. `important=true` shows only major actions.
  `seq` fetches one entry and ignores the other filters. A wrong category or reversed dates is 422 `bad_filter`.
- `summary` is ready to show after the person's name ("Voided a bill"). `actor.type` is `member`, `patient`, `fmd`, `system` or `integration`
  (Razorpay).
- **Entries can't be edited unnoticed:** each carries the `hash` of itself and the one before. `verify` answers `ok: false` with the first
  bad entry in `problem`.
- Patient details are never copied into the log: a change lists the field names only. Clinic settings keep before and after in
  `details.changes`.

| Category | What it covers |
| --- | --- |
| `team` | Invitations, join requests, roles, people leaving and coming back |
| `settings` | Clinic details, address, hours, photos, logo, treatments, prescription templates |
| `schedule` | Chairs, dentists' hours, leave, closures, extra sessions, bookings, moves, status changes, check-in |
| `patients` | Registering and editing patients, FMD invitations |
| `clinical` | Notes, files, history, chart, plans, prescriptions, tests, finishing visits |
| `billing` | Prices, bills, payments, voids, credit notes, advances, day close, online payments |
| `privacy` | Answers to privacy requests |
| `verification` | Documents and video sent, FMD's decision |
| `access` | Records opened, audit log downloads |

## 24. FMD Admin

For FMD's own staff website. **The app never calls these.** They are here because they explain what happens after a dentist or
clinic submits something.

Admins are separate accounts, made only with `scripts/manage_admins.py`. They have their own cookie (`fmd_admin_session`, 60 minutes idle,
12 hours at most). An FMD user session never works here, and changes are accepted only from `ADMIN_ORIGINS`. Every decision is
recorded with the admin's id, and so is every document opened.

### Sign-in

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **POST** `/admin/auth/login` | public | `AdminLoginRequest` | `AdminLoginChallenge` | Email and password. Emails a 6-digit code |
| **POST** `/admin/auth/resend` | public | `AdminResendRequest` | 204 | Sends the code again |
| **POST** `/admin/auth/verify` | public | `AdminCodeRequest` | `AdminMe` | Checks the code and sets the admin cookie |
| **POST** `/admin/auth/logout` | admin | - | 204 | Ends the session |
| **GET** `/admin/me` | admin | - | `AdminMe` | Who is signed in; 401 `Sign in to FMD Admin` otherwise |

- **`AdminLoginRequest`**: `email: email; password: string (≥1 ch, ≤128 ch)`
- **`AdminLoginChallenge`**: `challenge: string; email_hint: string`
- **`AdminResendRequest`**: `challenge: string (≥20 ch, ≤100 ch)`
- **`AdminCodeRequest`**: `challenge: string (≥20 ch, ≤100 ch); code: string (/^[0-9]{6}$/)`
- **`AdminMe`**: `id: uuid; email: string; full_name: string`

30 attempts an hour per IP. Ten wrong passwords lock the admin for 15 minutes (429). Passwords are at least 12 characters.

### Dentist verification

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/admin/verifications` | admin | ?`status*: submitted\|needs_info\|approved\|rejected?; q*: string (≤100 ch)?` | `CaseSummary[]` | The queue. By default the cases to review, oldest first; `q` matches name, registration number, mobile or FMD Dentist ID |
| **GET** `/admin/verifications/counts` | admin | - | `QueueCounts` | How many in each tab, and how many are overdue (over 36 hours) |
| **GET** `/admin/verifications/reasons` | admin | - | `ReasonOption[]` | Rejection reasons |
| **GET** `/admin/verifications/{case_id}` | admin | - | `CaseDetail` | The full case: documents, checks, warnings, history |
| **GET** `/admin/verifications/{case_id}/documents/{document_id}` | admin | ?`preview*: bool=False` | file or plain JSON (see text) | The file |
| **POST** `/admin/verifications/{case_id}/decision` | admin | `DecisionRequest` | `CaseDetail` | Approve, ask for more, or reject |
| **POST** `/admin/verifications/{case_id}/revoke` | admin | `RevokeRequest` | `CaseDetail` | Takes back the current approval |
| **POST** `/admin/verifications/{case_id}/reopen` | admin | `ReopenRequest` | `CaseDetail` | Puts the dentist's latest rejected case back in the queue |

**Shapes**

- **`QueueCounts`**: `to_review*: int=0; overdue*: int=0; needs_info*: int=0; approved*: int=0; rejected*: int=0`
- **`ReasonOption`**: `code: string; label: string`
- **`CaseSummary`**: `id: uuid; status: draft|submitted|in_review|needs_info|approved|rejected; dentist_name: string; council_name: string; registration_no: string?; submitted_at: date-time?; decided_at*: date-time?; reviewer_name*: string?; resubmitted*: bool=false; overdue: bool; flags: string[]`
- **`CaseDetail`**: `id: uuid; status: draft|submitted|in_review|needs_info|approved|rejected; council: string?; registration_no: string?; registration_year*: int?; registration_type: string; registration_valid_until: date?; hpr_id: string?; dci_id: string?; name_differs: bool; name_on_documents: string?; submitted_at: date-time?; decided_at: date-time?; decision_code: string?; decision_note: string?; qualifications: QualificationRead[]; documents: Dentist:DocumentRead[]; checks: IdentityCheckRead[]; staff_checks*: StaffCheckRead[]=[]; checklist*: {…}?; dentist_id*: uuid?; dentist_public_id*: string?; dentist_name*: string=""; dentist_phone*: string=""; dentist_email*: string?; dentist_email_verified*: bool=false; dentist_since*: date-time?; council_name*: string=""; flags*: string[]=[]; history*: HistoryItem[]=[]; reviewer_name*: string?; reason_label*: string?; resubmitted*: bool=false; previous_request*: string?; other_cases*: OtherCase[]=[]; can_revoke*: bool=false; can_reopen*: bool=false`
- **`StaffCheckRead`**: `provider: string; status: string; liveness_score: num?; face_match_score: num?; document_type: string?; name_on_id: string?; name_match: num?; created_at: date-time`
- **`HistoryItem`**: `event: string; at: date-time; by*: string?; note*: string?`
- **`OtherCase`**: `id: uuid; status: draft|submitted|in_review|needs_info|approved|rejected; submitted_at: date-time?; decided_at: date-time?`
- **`DecisionRequest`**: `decision: approve|needs_info|reject; reason_code*: string?; note*: string (≤1000 ch)?; checklist*: ReviewChecklist?; corrections*: QualificationCorrection[] (≤20 items)=[]`
- **`ReviewChecklist`**: `registration_confirmed: true; evidence: register_site|certificate_qr|good_standing_letter|council_call; evidence_note*: string (≤500 ch)?; identity_confirmed: true; bds_confirmed*: bool=false; verified_specialties*: uuid[]=[]; registration_valid_until*: date?`
- **`QualificationCorrection`**: `qualification_id: uuid; university*: string (≥2 ch, ≤200 ch)?; year*: int (≥1950)?`
- **`RevokeRequest`**: `reason_code: string; note: string (≥10 ch, ≤1000 ch)`
- **`ReopenRequest`**: `note: string (≥5 ch, ≤500 ch)`

- `approve` needs the checklist, `needs_info` a note, `reject` a reason code: `registration_not_found`, `registration_mismatch`,
  `registration_lapsed`, `documents_not_genuine`, `identity_mismatch`, `duplicate_account`.
- **Approving** marks the dentist verified and publishes their degrees and specialties. If they were already verified and
  proposed a new registration, it replaces the old one now. A current renewal date also ends any "renewal due" warning or hiding.
- `needs_info` or `reject` on an already verified dentist leaves the badge in place. Only `revoke` removes it.
- A decided case can't be decided again (409).
- `flags` warns the reviewer about, for example, a photo ID to check by hand, a name that differs, or a registration number, HPR ID or DCI ID
  another account also entered.

### Dentists

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/admin/dentists` | admin | ?`q*: string (≤100 ch)?; status*: verified\|not_verified\|suspended\|deactivated?` | `DentistSummary[]` | Search dentists (200 at most). `status`: `verified`, `not_verified`, `suspended`, `deactivated` |
| **GET** `/admin/dentists/{user_id}` | admin | - | `DentistAdminDetail` | One dentist: their profile, what patients see, cases, history |
| **POST** `/admin/dentists/{user_id}/items/{item_id}/hide` | admin | `ReasonRequest` | `DentistAdminDetail` | Hides one profile entry (award, membership, experience) |
| **POST** `/admin/dentists/{user_id}/items/{item_id}/unhide` | admin | - | `DentistAdminDetail` | Shows it again |
| **POST** `/admin/dentists/{user_id}/{part}/hide` | admin | `ReasonRequest` | `DentistAdminDetail` | Hides `about` or `photo` |
| **POST** `/admin/dentists/{user_id}/{part}/unhide` | admin | - | `DentistAdminDetail` | Shows it again |
| **POST** `/admin/dentists/{user_id}/{action}` | admin | `ReasonRequest` | `DentistAdminDetail` | `suspend`, `reinstate`, `deactivate` or `reactivate` |

**Shapes**

- **`DentistSummary`**: `user_id: uuid; public_id: string; name: string; phone: string?; email: string?; council_name: string?; registration_no: string?; verification_status: string; suspended: bool; active: bool; joined_at: date-time`
- **`DentistAdminDetail`**: `user_id: uuid; public_id: string; name: string; phone: string?; email: string?; council_name: string?; registration_no: string?; verification_status: string; suspended: bool; active: bool; joined_at: date-time; email_verified: bool; city: string?; has_photo: bool; suspended_at: date-time?; suspended_reason: string?; profile: DentistProfileRead; public_view: PublicDentistProfile?; cases: OtherCase[]; moderation: HistoryItem[]`
- **`PublicDentistProfile`**: `public_id: string; name: string; has_photo: bool; council_name: string?; registration_no: string?; registration_year: int?; degrees: DentistDegreeRead[]; specialties: string[]; experience_years: int?; specialist_years: int?; about: string?; languages: string[]; practice_areas: string[]; treatments: string[]; awards: ProfileItemRead[]; memberships: ProfileItemRead[]; experience: ProfileItemRead[]`
- **`ReasonRequest`**: `reason: string (≥5 ch, ≤300 ch)`

`suspend` hides the profile from patients; the dentist can still sign in. `deactivate` blocks the account and signs it out everywhere.
The dentist is emailed the reason. Doing what is already done is 409.

### Clinic verification

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/admin/clinic-verifications` | admin | ?`status*: submitted\|needs_info\|approved\|rejected\|revoked?; q*: string (≤100 ch)?` | `ClinicCaseSummary[]` | The queue. By default the cases to review, oldest first; `q` matches name, city, phone or registration number |
| **GET** `/admin/clinic-verifications/counts` | admin | - | `ClinicQueueCounts` | How many in each tab, and how many are overdue (over 48 hours) |
| **GET** `/admin/clinic-verifications/reasons` | admin | - | `ReasonOption[]` | Reasons to reject or revoke |
| **GET** `/admin/clinic-verifications/{case_id}` | admin | - | `ClinicCaseDetail` | The full case, possible duplicates and what changed since it was sent |
| **GET** `/admin/clinic-verifications/{case_id}/documents/{document_id}` | admin | ?`preview*: bool=False` | file or plain JSON (see text) | A document or the clinic video |
| **GET** `/admin/clinic-verifications/{case_id}/photos/{photo_id}` | admin | - | file or plain JSON (see text) | A clinic photo (JPEG) |
| **POST** `/admin/clinic-verifications/{case_id}/decision` | admin | `ClinicDecisionRequest` | `ClinicCaseDetail` | Approve, ask for more, or reject |
| **POST** `/admin/clinic-verifications/{case_id}/revoke` | admin | `ClinicRevokeRequest` | `ClinicCaseDetail` | Takes the clinic off FMD |

**Shapes**

- **`ClinicQueueCounts`**: `to_review*: int=0; overdue*: int=0; needs_info*: int=0; approved*: int=0; rejected*: int=0`
- **`ClinicCaseSummary`**: `id: uuid; status: draft|submitted|needs_info|approved|rejected|revoked; reason: first|changed|resubmitted; clinic_id: uuid; clinic_name: string; city: string; submitted_at: date-time?; decided_at*: date-time?; reviewer_name*: string?; overdue: bool; flags: string[]`
- **`ClinicCaseDetail`**: `id: uuid; status: draft|submitted|needs_info|approved|rejected|revoked; reason: first|changed|resubmitted; registration_no: string?; note: string?; submitted_at: date-time?; decided_at: date-time?; decision_code: string?; decision_note: string?; documents: ClinicDocumentRead[]; clinic_id: uuid; snapshot: {…}?; checklist: {…}?; clinic: ClinicRead; photos*: PhotoRead[]=[]; submitted_by*: ClinicOwnerRead?; duplicates*: PossibleDuplicate[]=[]; flags*: string[]=[]; changed_since_submit*: string[]=[]; history*: ClinicHistoryItem[]=[]; reviewer_name*: string?; can_revoke*: bool=false; reason_label: string?`
- **`ClinicOwnerRead`**: `full_name: string; phone: string; email: string?; email_verified: bool; is_verified_dentist: bool; identity_check*: IdentityCheckRef?`
- **`IdentityCheckRef`**: `provider: string; provider_session_id: string; created_at: date-time`
- **`PossibleDuplicate`**: `clinic_id: uuid; name: string; city: string; phone: string; listing_status: string; why: string`
- **`ClinicHistoryItem`**: `event: string; at: date-time; by*: string?; note*: string?`
- **`ClinicDecisionRequest`**: `decision: approve|needs_info|reject; reason_code*: string?; note*: string (≤1000 ch)?; checklist*: ClinicChecklist?`
- **`ClinicChecklist`**: `registration_confirmed: true; address_confirmed: true; signboard_confirmed: true; names_match: true; holder_called*: bool=false; video_confirmed*: bool=false; evidence_note*: string (≤500 ch)?`
- **`ClinicRevokeRequest`**: `reason_code: string; note: string (≥10 ch, ≤1000 ch)`

- Reasons: `documents_unreadable`, `address_mismatch`, `name_mismatch`, `not_a_dental_clinic`, `documents_not_genuine`, `duplicate_clinic`,
  `owner_not_verified`.
- **Approving** lists the clinic. It is 409 if the clinic's details changed meanwhile, the person who submitted isn't a verified dentist any more, a
  document holder's letter wasn't confirmed by phone (`holder_called`), or the clinic video wasn't checked (`video_confirmed`).
- **Rejecting a change** (`reason: changed`) leaves the clinic listed, and patients keep seeing the approved details. Rejecting any other
  case of a listed clinic delists it.
- `revoke` works only on the current approval of a listed clinic (409). The owners are told the note.
- Possible duplicates: same phone, same name, or within about 300 m.

### Reports about clinics

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/admin/clinic-reports` | admin | ?`status*: open\|resolved=open; q*: string (≤100 ch)?` | `ReportSummary[]` | Open reports oldest first, or `status=resolved` |
| **GET** `/admin/clinic-reports/counts` | admin | - | `ReportCounts` | Open, overdue (over 72 hours) and resolved |
| **GET** `/admin/clinic-reports/{report_id}` | admin | - | `ReportDetail` | One report, with the reporter, the clinic's owners and its other reports |
| **GET** `/admin/clinic-reports/{report_id}/documents/{document_id}` | admin | - | file or plain JSON (see text) | Proof the reporter attached |
| **POST** `/admin/clinic-reports/{report_id}/resolve` | admin | `ClinicReport:ReportResolve` | `ReportDetail` | Closes it and emails the reporter |

**Shapes**

- **`ReportCounts`**: `open*: int=0; overdue*: int=0; resolved*: int=0`
- **`ReportSummary`**: `id: uuid; clinic_id: uuid; clinic_name: string; city: string; listing_status: string; reason: ownership|closed|wrong_details|other; reason_label: string; status: open|resolved; outcome: upheld|details_fixed|not_upheld|duplicate?; created_at: date-time; resolved_at: date-time?; open_on_clinic: int; overdue: bool`
- **`ReportDetail`**: `id: uuid; status: open|resolved; reason: ownership|closed|wrong_details|other; reason_label: string; message: string; outcome: upheld|details_fixed|not_upheld|duplicate?; outcome_label: string?; resolution_note: string?; internal_note: string?; created_at: date-time; resolved_at: date-time?; resolved_by_name: string?; documents: ReportDocumentRead[]; clinic_id: uuid; clinic_name: string; clinic_city: string; clinic_phone: string; listing_status: string; reporter: ReportPerson; owners: ReportPerson[]; verification_case_id: uuid?; other_reports: ReportOtherItem[]`
- **`ReportDocumentRead`**: `id: uuid; filename: string; content_type: string; size_bytes: int; created_at: date-time`
- **`ReportPerson`**: `full_name: string; phone: string?; email: string?; email_verified: bool; is_verified_dentist: bool`
- **`ReportOtherItem`**: `id: uuid; reason_label: string; status: open|resolved; created_at: date-time`
- **`ClinicReport:ReportResolve`**: `outcome: upheld|details_fixed|not_upheld|duplicate; note_to_reporter: string (≥10 ch, ≤1000 ch); internal_note*: string (≤1000 ch)?`

`outcome` is `upheld`, `details_fixed`, `not_upheld` or `duplicate`. **Closing a report never changes the listing**; a reviewer does that
separately with `revoke`.

### Feed moderation

404 while the feed is off, like the rest of [section 12](#12-feed).

| Route | Who | Send | Get back | What it does |
| --- | --- | --- | --- | --- |
| **GET** `/admin/content/counts` | admin | - | `ModerationCounts` | Posts to review, open reports, overdue ones and legal orders |
| **GET** `/admin/content/review` | admin | - | `AdminPost[]` | Posts waiting, oldest first (100 at most) |
| **GET** `/admin/content/posts/{post_id}` | admin | - | `AdminPost` | One post, whatever its status |
| **GET** `/admin/content/posts/{post_id}/media/{media_id}/{size}` | admin | - | file or plain JSON (see text) | Its photo, before it is public |
| **POST** `/admin/content/posts/{post_id}/decision` | admin | `Decision` | `AdminPost` | `approve`, `reject`, `hide`, `remove` or `restore` |
| **GET** `/admin/content/reports` | admin | ?`status*: open\|resolved=open` | `ReportRead[]` | Open reports by deadline, or resolved ones (200 at most) |
| **POST** `/admin/content/reports` | admin | `AdminReportCreate` | 201 `ReportRead` | Files a complaint that came by email, or a legal order |
| **POST** `/admin/content/reports/{report_id}/resolve` | admin | `Feed:ReportResolve` | `ReportRead` | Closes every open report about the same post or comment |
| **POST** `/admin/content/comments/{comment_id}/remove` | admin | `Decision` | 204 | Removes a comment. `action` must be sent but is ignored; the writer is told `reason` |

**Shapes**

- **`ModerationCounts`**: `review: int; reports: int; overdue: int; legal_orders: int`
- **`AdminPost`**: `id: uuid; kind: photo|reel|article; status: draft|in_review|published|rejected|hidden|removed|deleted; author: ActorCard; collaborators: ActorCard[]; caption: string; topics: string[]; hashtags: string[]; sources: string[]; ai_generated: bool; comments_policy: everyone|followers|dentists|off; reposts_allowed: bool; published_at: date-time?; edited_at: date-time?; media: MediaRead[]; like_count: int; comment_count: int; repost_count: int; viewer: Viewer; flags: FlagRead[]; moderation_reason: string?; submitted_at: date-time?; save_count: int; invites: CollaboratorRead[]; created_by_name: string; open_reports: int`
- **`Decision`**: `action: approve|reject|hide|remove|restore; reason*: string (≤500 ch)=""`
- **`ReportRead`**: `id: uuid; source: user|email|legal_order; reason: string; reason_label: string; message: string; reference: string?; status: open|resolved; due_at: date-time; overdue: bool; created_at: date-time; post_id: uuid?; comment_id: uuid?; comment_body: string?; post_caption: string?; post_status: string?; author: ActorCard?; outcome: string?; resolution_note: string?`
- **`AdminReportCreate`**: `source: email|legal_order; reference: string (≥2 ch, ≤300 ch); reason: patient_identifiable|before_after|misleading|advertising|harassment|spam|intimate|copyright|other; message*: string (≤2000 ch)=""; post_id*: uuid?; comment_id*: uuid?`
- **`Feed:ReportResolve`**: `outcome: no_action|post_hidden|post_removed|comment_removed; note: string (≥2 ch, ≤1000 ch)`

- `reject`, `hide` and `remove` need a reason of at least 5 characters, which the author is told. `restore` is only for `hidden`; `removed` is
  final.
- Deadlines: legal order 3 hours, intimate image 2 hours, anything else 7 days.

## 25. Background jobs, events and messages

### Jobs (`server/scripts`)

| Script | When | What it does |
| --- | --- | --- |
| `events_drain` | Every minute | Turns clinic changes into patients' notifications and SMS |
| `appointment_jobs` | Hourly, at :05 | Lapses unanswered requests, sends reminders, handles overdue dentist registrations |
| `purge_expired` | Daily, 03:00 IST | Erases accounts whose waiting period is over, then deletes old data (below) |
| `purge_search_logs` | Optional | Deletes search logs older than 90 days (`purge_expired` does it too) |
| `search_sync` | Only with Typesense | `--drain` every minute, `--rebuild` nightly and after schema changes, `--create-keys` once |
| `manage_admins` | By hand | Creates, lists, disables and enables FMD Admin accounts; resets a password |
| `seed_demo`, `seed_test_world`, `seed_search_directory` | By hand, local only | Test data (below) |

The first three are installed as cron jobs on the server by `deploy/vm/setup.sh`. On your own machine nothing runs them, but
requests still lapse whenever a calendar or a patient's list is read, and opening notifications handles that person's pending events.
**Reminders do not go out without the hourly job.**

**What each run does**

- **Requests:** one nobody answers in time is cancelled with `cancelled_by: expired`. Visit requests lapse after 48 hours. The patient is told.
- **Reminders:** once per visit, for confirmed visits asked for on FMD that start 2 to 26 hours from now.
- **Registrations:** the day after a dentist's renewal date they are told, and have `REGISTRATION_GRACE_DAYS` (14). After that the profile is
  hidden from patients and they can't prescribe, unless a renewal is already with FMD. Approving it brings everything back.
- **Purge:** removed verification documents after 30 days; a rejected case's documents after 365; a dentist's photo ID 30 days after
  approval; proof from clinic reports that weren't upheld, 365 days after closing; ended sessions after 30; closed invitations after 90.

### Test data

- `seed_demo`: one listed clinic in Indore with two dentists, a front desk, patients, visits, a bill and a waiting request.
- `seed_test_world`: five clinics in different states, about 30 dentists in every verification state, and one patient with months of
  history. **The best one for trying the app.** It needs a local FMD Admin account (`SEED_ADMIN_EMAIL`, `SEED_ADMIN_PASSWORD`).
- `seed_search_directory`: 100 made-up Bangalore dentists for search. They can't sign in.

All three send SMS and email to the log only. The first two use fixed codes and passwords, written in the scripts.

### Events

A clinic change writes a `domain_events` row in the same transaction, so nothing is lost if sending fails. The worker finds the patient's
account by **verified mobile** and writes one notification per account. Failures are retried, waiting up to 30 minutes between tries. The
`kind` list is in [section 11](#11-notifications).

### SMS and email

- `SMS_PROVIDER=log` and `EMAIL_PROVIDER=log` print messages in the server's terminal: that is where the codes are on a local backend.
- With MSG91, a message is sent only if its template id is in `MSG91_TEMPLATES`; others are skipped silently.
- Records (at most once each): `record_treatment_plan_created`, `record_prescription_issued`, `record_invoice_issued`,
  `record_payment_received`.
- Visits: `appointment_requested`, `_confirmed`, `_declined`, `_expired`, `_cancelled`, `_moved`, `_reminder`; `visit_request`,
  `visit_request_accepted`, `_declined`, `_expired`. Also `payment_link`.
- Dentist verification: `verification_approved`, `_needs_info`, `_rejected`, `_revoked`, `_reopened`. These are always emailed to a dentist
  who has an email.

### When a dentist leaves a clinic

Their future visits there are cancelled by the clinic and patients who booked on FMD are told by email and SMS. Their hours, upcoming
extra sessions, leave and any proposed hours are removed.

### Webhooks

- `POST /webhooks/payments/razorpay`: account and product updates, `order.paid`, `payment.captured`, `payment.failed`, `payment_link.*`,
  `qr_code.credited`, `qr_code.closed`, `refund.processed`, `refund.failed`, `settlement.processed`.
- `POST /webhooks/persona`: results of dentists' identity checks.

Both check a signature. The app never calls them.

## 26. Settings

Environment variables that change what the API does (`server/app/core/config.py`; same names in capitals). Database, pool and
key settings are left out. Never put real keys in this file.

| Setting | Default | Effect |
| --- | --- | --- |
| `APP_ENV` | `local` | `production` refuses to start with fake SMS, email, identity, payments, storage or geocoder |
| `ALLOWED_ORIGINS` | the three localhost ports | Websites allowed to make changes |
| `ADMIN_ORIGINS` | `http://localhost:3002` | The same for `/admin` |
| `COOKIE_SECURE`, `COOKIE_DOMAIN` | true, none | Set `COOKIE_SECURE=false` on plain `http://localhost` |
| `PROXY_SECRET`, `TRUSTED_PROXY_HOPS` | none, 0 | How the visitor's real IP is known. The secret is required in production |
| **Features** | | |
| `CONTENT_ENABLED` | false | The feed; 404 when off |
| `CONTENT_REVIEW_FIRST_POSTS` | 3 | Posts FMD reviews before trusting an author |
| `PAYMENTS_ENABLED` | false | Online payments |
| `PAYMENTS_PROVIDER` | `log` | `log` fakes payments; `razorpay` is real and needs the `RAZORPAY_*` keys |
| `PAYMENTS_CHECKOUT_MINUTES`, `PAYMENTS_QR_MINUTES` | 30, 15 | How long a checkout and a desk QR stay open |
| `PAYMENTS_PRE_KYC_LIMIT_PAISE` | 1500000 | Limit (₹15,000) before a clinic's account is fully approved |
| `API_PUBLIC_URL` | `http://localhost:8000` | Where Razorpay sends webhooks |
| `ESIGN_PROVIDER` | `none` | Digital signing of prescriptions; `log` is for development only |
| `DRUG_DB_PROVIDER` | `starter` | The built-in drug list, or `http` for a licensed one |
| `KYC_PROVIDER` | `log` | `log` approves at once, `persona` is real, `manual` asks for a photo ID instead |
| `KYC_MAX_ATTEMPTS` | 3 | After this many failures, staff check by hand |
| `SEARCH_BACKEND` | `postgres` | Or `typesense`, which falls back to Postgres |
| `GEOCODER` | `nominatim` | Address suggestions need `google` (or `log`) |
| **Sign-in** | | |
| `ACCESS_TOKEN_MINUTES` | 15 | Life of the access token |
| `SESSION_IDLE_DAYS`, `SESSION_ABSOLUTE_DAYS` | 14, 60 | Life of a session |
| `REFRESH_REUSE_GRACE_SECONDS` | 30 | How long the previous refresh token is forgiven |
| `OTP_TTL_MINUTES`, `OTP_MAX_ATTEMPTS`, `OTP_RESEND_SECONDS` | 5, 5, 30 | Codes |
| `OTP_HOURLY_LIMIT`, `OTP_DAILY_LIMIT` | 10, 20 | Codes per number. Outside India: 5 and 10 |
| `OTP_IP_BURST_LIMIT`, `OTP_IP_HOURLY_LIMIT` | 3 in 30 s, 30 | Codes per IP |
| `PROOF_TTL_MINUTES`, `MFA_CHALLENGE_TTL_MINUTES` | 10, 5 | Life of a phone proof and a sign-in challenge |
| `LOGIN_MAX_FAILURES`, `LOGIN_LOCKOUT_MINUTES` | 10, 15 | Lockout |
| `LOGIN_IP_HOURLY_LIMIT` | 100 | Sign-in attempts per IP |
| `NOTICE_VERSION` | `2026-10-22` | The privacy notice version people agree to |
| **Files and time limits** | | |
| `UPLOAD_MAX_BYTES`, `VIDEO_MAX_BYTES` | 10 MB, 400 MB | Upload sizes |
| `VIDEO_CODE_HOURS` | 24 | How long the clinic video's code is valid |
| `INVITE_TTL_DAYS` | 7 | How long an invitation is valid |
| `ACCOUNT_DELETION_GRACE_DAYS` | 30 | Days to change your mind |
| `REGISTRATION_GRACE_DAYS` | 14 | After a dentist's renewal date |
| `CLINICAL_RETENTION_YEARS` | 5 | Before a clinic may erase a patient |
| `DATA_REQUEST_DUE_DAYS` | 90 | To answer a privacy request |
| `RETENTION_*_DAYS` | see [section 25](#25-background-jobs-events-and-messages) | What the daily purge deletes |

## 27. What changed since the old backend, and what it means for the app

Compared with `main` ([09-backend-reference.md](09-backend-reference.md)).

### How far the app matches (measured 25 Dec 2026)

The app's own client and models (real-backend mode, not demo) were run against a local copy of staging `1cc8baa`.

Of the 348 routes, 101 are for this app: the rest are the clinic desk (159), the feed (43, switched off), FMD Admin (42) and
health or webhooks (3). **The app uses 60 of the 101** (56 when first measured, plus
`GET /public/clinics/{id}`, `DELETE /me/deletion`, `GET /me/notifications` and `POST /me/notifications/read`).

| Area | State |
| --- | --- |
| Sign-up, sign-in, codes, two-step, forgot password, sessions | Works |
| Personal details, photo, address lookup, email, password, devices | Works |
| Dentist profile and its sections | Works |
| Find a dentist, suggestions, dentist page | Works, with the dentist's clinics; the new search filters aren't used |
| Dentist verification | Works: with the photo ID (`KYC_PROVIDER=manual`) or an automatic provider |
| Notifications | Works: the bell, the list, and phone alerts while the app is open. Tapping one opens the list, because the screens it links to aren't connected yet |
| Booking, records, bills, clinic links, asking for account deletion | Not connected (demo data, or no screen). "Keep my account" works |

**Fixed on 25 Dec 2026** (run against a local staging backend with `KYC_PROVIDER=manual`): the photo ID upload, college
suggestions, a dentist's Clinic tab, the locality on search cards, "Keep my account" for an account waiting to be deleted, and
the wrong "You're offline" message.

**Fixed after the full audit, same day** (every connected screen compared with the server and the website): notifications; the
expired-registration warnings and a changed registration waiting for FMD; "You're verified" for a dentist with no application;
the simulated identity check (`KYC_PROVIDER=log`), which opened a web page the phone can't reach; "Sign out of all devices",
which looked done when the server never got it; a Book button that led to a demo screen; the clinic's fee and "Open now" on
search cards; and texts that promised demo-only features.

**Still to fix**

| Problem | Seen | Fix |
| --- | --- | --- |
| Clinics that match a search aren't shown | `GET /providers` also returns `clinics[]` and `clinic_total` | A clinic strip, as on the website |
| No filter for open now, fee or distance | `open_now`, `fee_max`, `lat`, `lng`, `within_km`, `sort=distance` | Add them to Filters |
| An account can't be deleted from the app | `GET /me/deletion`, `POST /me/deletion/code`, `POST /me/deletion` | A delete screen; needed for the Play Store |
| Appointments can't be read | The server sends `starts_at` and a `clinic` object, not `date`, `time` and `public_id` | New model when booking is connected |

The clinic code in `clinic_repository.dart` is also out of date (creating a clinic, inviting by email, member status), but no screen
uses it: clinics are managed in Clinic OS. `test/live` still tests it, so one live test fails for that reason.

### Works differently

- A verified dentist who changes their registration **keeps the badge**. The new number waits in `pending_registration` until FMD approves.
- The dentist profile can carry `renewal_due_by` and `hidden_for_renewal`: the app shows a warning.
- `GET /clinics/{id}` returns `permissions[]`. Decide what to show from those, not from the role name.
- Search has `open_now`, `fee_max`, distance (`lat`, `lng`, `within_km`, `sort=distance`), and returns clinics too.

### New on the server, only demo data in the app until now

| Area | Section |
| --- | --- |
| Booking, visit requests, cancelling | [9](#9-patient-booking) |
| Records, plans, prescriptions, tests, bills, paying | [10](#10-the-patients-own-records-and-payments) |
| Notifications | [11](#11-notifications) |
| Feed | [12](#12-feed) |
| Deleting the account | [4](#4-account-and-deletion) |
| Running a clinic | [13](#13-clinic-registration-profile-listing) to [23](#23-clinic-menu-counts-privacy-requests-audit-log) |

### App calls that don't exist on staging

The app's real (non-demo) code was compared with the 348 routes. These calls would get 404 or 405.

| The app calls | Use on staging |
| --- | --- |
| `GET /providers/{id}/slots`, `/venues`, `/clinic` | `GET /providers/{public_id}/availability`, `GET /public/clinics/{id}/availability`, `GET /public/clinics/{id}` |
| `POST /me/appointments` | `POST /public/clinics/{id}/appointment-requests`, or `POST /providers/{public_id}/visit-requests` for a dentist without a listed clinic |
| `GET /me/appointments/{id}`, `/reschedule`, `PATCH`, `/complete` | The list, and `PATCH /me/appointments/{id}` (branch `feat/app-payments`). Nothing for `/complete` |
| `/me/records*`, `/me/shares*` | `GET /me/dental-records*` (read only: patients can't upload or share) |
| `GET /me/payments`, `/me/payments/orders*`, `/attempts*`, `/verify` | `POST /me/bills/{id}/pay` or `POST /me/appointments/{id}/pay` (branch `feat/app-payments`), then `POST /me/payments/{id}/confirm`; the bills are in `/me/dental-records` |
| `/me/notifications/preferences` | Nothing |
| `GET /clinics/{id}/appointments`, `/today` | `GET /clinics/{id}/calendar` |
| `/clinics/{id}/schedule` | `/clinics/{id}/hours*` |
| `GET /clinics/{id}/reports` | `GET /clinics/{id}/billing/summary` |
| `/clinics/{id}/tasks*`, `/shared`, `/suppliers*` | Nothing |
| `/explore/*`, `/me/following`, `/me/saved-dentists`, `/me/cover` | `/public/feed` and `/content/*` for posts, likes, comments, follows, reports and deleting (done in `union_explore.dart`). No moments, clips, covers or saved dentists |
| `/assistant/*`, `/jobs/*`, `/me/chats*`, `/me/edge*`, `/me/membership*`, `/company*`, `/scholar*`, `GET /reference/areas` | Nothing: demo only |

`UnionBackend` (`lib/core/api/demo/union_backend.dart`) does this translation in the app, and answers the "nothing" rows on the phone.

Other calls match a route by address, but `/me/appointments`, `/me/notifications`, bills and clinic patients were written against demo
data. Compare their fields with the shapes in this file before switching them on.

### What the backend still can't do

- **No push notifications** and nowhere to register a device: the app has to ask `/me/notifications`.
- **Patients can't move a visit.** They cancel and ask again.
- Patients can accept or decline a plan, not put it off. Only the clinic can record that.
- **Changes need an allowed `Origin`.** A phone app has no website address, so on staging and production its writes are refused unless
  the backend team allows the app. Settle this before release.
- Feed posts are photos only: no videos or articles yet.

### Easy to get wrong

- Plans and the price list are in **rupees**; bills and payments are in **paise**.
- A confirmed request arrives as `appointment.updated`, titled "has moved".
- `consent` must be `true` to ask for a visit.
- Teeth use FDI numbers (11 to 48, 51 to 85). Signatures are PNG data URLs.

### Suggested order for the app

1. The `Origin` question, with the backend team.
2. Deleting the account, then booking and appointments.
3. The patient's records and bills; paying once `PAYMENTS_ENABLED` is on.
4. The dentist's clinic screens.
5. The feed, once it is switched on.
