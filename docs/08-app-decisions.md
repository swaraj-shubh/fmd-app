# App decisions and doc/backend gaps

Written while building Phase 1 (29 Nov 2026). When the docs and the backend code disagreed, the code won.

## Decisions (owner, 29 Nov 2026)

| Question (01-context "still open") | Decision |
|---|---|
| Auth: cookie jar or token response | **Cookie jar.** `PersistCookieJar` stored in `flutter_secure_storage`; one shared refresh (`lib/core/api/api_client.dart`). A token response stays a backend option (BLOCKERS.md #2). |
| Light theme in v1 | **Dark only.** All colours live in `lib/app/theme/tokens.dart`, so a light twin is one file. |
| Receptionists in Clinic OS | **Yes, read-only,** exactly as the server allows: Home, Staff (read-only) and Settings (read-only). |
| Welcome screen line "Book appointments and keep your records in one place" | **Dropped** (no booking yet). The patient Home line is shortened to "Find trusted dentists near you." for the same reason. |
| App id | `io.findmydentist.fmd_app` (Android application id and iOS bundle id). |

## Structure changes from 06-flutter-structure.md

- **Models are hand-written** in `lib/core/models/`, one class per schema in `server/app/schemas/*`, reading only
  the fields the app uses. They're small, have no code generation step, and the live tests parse real responses.
  Generate them from `/openapi.json` if they grow.
- **State:** `features/*/data/` holds both the repository and its Riverpod providers (no separate `state/`
  folder: they're a few lines each).
- **`features/home/`** was added for B1.
- **Clinic OS routes** are `/clinic/home`, `/clinic/staff` and `/clinic/settings`, with the chosen workspace in
  app state (`activeClinicProvider`). go_router doesn't allow a path parameter as a tab branch's first location.
- Flutter 3.50 moved Material and Cupertino into `package:material_ui` and `package:cupertino_ui`.
- No `app_links` package: Flutter's built-in deep linking hands `/invite/<token>` to go_router.

## Where the docs and the backend differ

| Docs say | Backend does | App does |
|---|---|---|
| 03 B2: 429 "Too many searches from your connection. Wait a minute and try again." | `providers.py _limit`: "Too many searches. Wait a minute and try again." | Shows the server's message. |
| 03 B10: identity by hand has "Nothing to do here" | With `KYC_PROVIDER=manual` (production) a photo ID is required: label "A photo ID (our team checks it by hand)", upload `kind=id_card` with `id_type`. The local default is `log`, which passes at once. | Asks which ID it is, then uploads it (as the web's `PhotoId`). `tool/run_local_backend.sh` sets `manual`. The step also handles automatic providers. |
| 02: refresh failure is "401 + cleared cookies" | The message is "Your session has ended. Log in again." | Log in shows that message after a session the server ended. |
| 02: `login` is "phone or email" | `auth_service._find` normalises the phone itself; the web sends the field as typed. | Sends it as typed, like the web. |
| 04: "Password needs …" | The server's own message is "Password must include …". | The client check runs first, so users see "Password needs …". |
| 03 C5: the web says invitees use "this mobile number" | Invites go by email. | Says email. |
| 01: a staging environment | No staging URL in the backend repo. | `env/staging.json` is a placeholder (BLOCKERS.md #8). |

## Wording the docs don't give (app-only)

These are the only strings not copied from the docs, the prototype or the backend team's apps:

- Code screen with fewer than 6 digits: "Enter the 6-digit OTP."
- Offline: "You're offline" / "Check your connection and try again."; other load failures: "Couldn't load this" + the API message.
- Not a member of a clinic (404 on a clinic route): "You don't have access to this clinic" / "You may have been removed from it, or the link is for another account." → Back to FMD Main.
- Location errors use the web's sentences, with "this site in your browser" changed to "FMD in your phone's settings".
- Devices: the app's own sessions read "FMD app on Android 15 (Xiaomi 23076RN4BI)".
- A verification case that hasn't been started (a patient who just added a registration): "Start your application" / "Four short steps, about 10 minutes." / Start verification.
- Non-manual identity (never in production): "Test mode: the identity check passes at once.", "Start identity check", "I've finished: check again".

## Quality notes

- The blurry-photo warning uses the variance of the Laplacian on a 480 px grey copy, with a fixed threshold
  (`blurThreshold` in `lib/features/verification/ui/upload_slot.dart`). Tune it on real certificate photos.
- Profile photos are cropped to a centre square on the phone before upload (the web shows "a square crop").
- iOS has never been built here (Linux); CI builds it unsigned on macOS.

## Demo mode (owner, 29 Nov 2026)

For now the app runs on demo data; the real APIs are synced later. `FMD_DATA=demo` (default) answers the
endpoints in `apis.md` on the phone (`lib/core/api/demo/`, data in `data/`) through the same client the real
API uses. `FMD_DATA=api` talks to the backend.

Where the demo is simpler than the backend, so check these against the real one:

- Search and suggestions are recorded backend answers; anything not recorded is a plain word match (no concern
  vocabulary or typo fixing).
- OTP is always 123456; no SMS or email is sent. Only the 30 s resend limit is applied.
- Uploaded certificates are not kept (only their names), so "get document file" answers 404.
- Location lookup returns one recorded address.
- A submitted verification is moved to "in review" after 20 s and approved after 60 s, in place of FMD Admin.
- FMD Admin and the Persona webhook are not served.

## Website look and Phase 2 (owner, 29 Nov 2026)

- **UI reference is now the website's phone view** (`fmd-website/web`): its Obsidian Royal values, light primary
  buttons, logo + menu top bar and labelled bottom tab bar. This replaces the floating icon-only dock of
  05-design.md. Screen layouts inside are still Phase 1's.
- **Phase 2 (booking) started in demo mode** against proposed endpoints (`apis-phase2.md`). Hidden in `api` builds.
- Not copied from the website: ratings and reviews, follow and posts, fees (07-roadmap.md "Don't copy"; the
  backend has none of them), Explore and FMD AI tabs (Phase 6).

## Bottom bar, profiles, Find and Phase 2 completed (owner, 29 Nov 2026)

- **No top bar.** The bottom bar is the `phone_prototype` floating dock (icons only, five columns). This replaces
  the website tab bar noted above.
- **Find a dentist and the profile pages** follow the website's phone view: search card, area, Available today,
  treatment circles, large cards, and a cover + avatar header. Still not copied: reviews, fees, follow, posts.
- **Phase 2** (demo, `apis-phase2.md`): book, reschedule, cancel; clinic location and weekly timings (owner
  edits in Clinic OS → Settings), shown on the dentist's profile and driving the open times.
- Clinic names and areas of the demo dentists come from the backend's test directory (`data/locations.json`).

## Phase 3: Clinic OS day (29 Nov 2026)

- Demo only (`apis-phase3.md`): today's counts, calendar with check-in, patients with notes, tasks, laid out like
  the website's clinic pages. FMD Manager (AI), money and billing, reports and branches are later phases.
- Clinic OS dock (demo): Today, Calendar, Patients, Tasks, Settings. Staff is reached from Today.
- A demo clinic now confirms its own dentists' FMD requests; other dentists' requests still auto-confirm.
- Receptionists run the desk but don't see clinical notes or visit details. Confirm this with the owner.

## Phase 4: records (29 Nov 2026)

- Patients get a Records tab (demo); dentists reach it from Home (their dock is full).
- Sharing is for 7 or 30 days only. The website also offers "until I stop"; left out, to keep shares limited in time.
- Record images are the website's mock documents (`fmd-website/web/public/img/records`). All demo data.

## Phase 6: Explore, chat, FMD AI (29 Nov 2026)

- Demo tabs now match the website's phone view: Home, Find, Explore, FMD AI, Me (in the draft's dock). Visits,
  Records, and a dentist's My profile and Verification are reached from Home. API builds keep the Phase 1 tabs.
- FMD AI is scripted (owner's choice). Photos are the website's CC0 / public-domain pictures; reels are FMD's own.
- Added `video_player` for the clips.

## Phases 7 and 8 (29 Nov 2026)

- Jobs and Membership are reached from Home; Billing, Reports, Jobs and Suppliers from Clinic OS Today. No new
  dock tabs.
- Demo account 05 is now a dental student (FMD Scholar); 10 is a dental company. Scholar questions are copied
  from the website's sample topics.
- Checkout is a demo: it activates the membership and writes an invoice number, and charges nothing.

## Profile pages match the website's phone layout (5 Dec 2026)

- One shared kit (`lib/core/widgets/profile_kit.dart`) with the website's sizes: 128 px cover, 112 px photo in a
  ring (blue and "Verified" once checked, amber "In review", grey otherwise), Book/Follow/Save or New post/Edit
  profile/Settings, counts, bio, highlights, a pinned tab bar.
- **Dentist profile** (`/dentists/:id`): Posts | About | Book | Clinic. **Me** (`/account`): Posts | Videos | Saved |
  About; Settings (details, security) moved behind the gear to `/account/settings`.
- Left out on purpose: the **Reviews** tab and the review count (the brief says no ratings or reviews), and **fees**
  (the backend has no fee fields). Both are one tab / one card to add if the owner decides otherwise.
- Not copied: the website's cover photos (unclear origin); `data/covers/` are generated bokeh covers. The four
  Highlights pictures are the website's own small treatment illustrations (`assets/img/hl-*.webp`).
- Reference screenshots of the website are in `website-shots/` (git-ignored, local only).

## Synced with the website's 4 Dec 2026 changes (5 Dec 2026)

- Added: the "Join FMD as" role step before sign-up (`/join`: Patient, Dentist, Clinic owner). Clinic owner creates the
  account first, then sets up the clinic, because the backend registers clinics only for signed-in accounts.
- Already in the app: the emergency contact (Edit details; the backend keeps it optional, both fields or neither).
- Not ported, the backend can't serve them: star ratings (also against the no-reviews rule), consultation case cards,
  employer profile pages, student and company sign-up. The light themes (Porcelain/Midnight) are web-only; the app
  stays dark.

## Dentist preview sheet and iPhone feel (5 Dec 2026)

- **Find: a tap on a result opens a preview sheet** (`features/find/ui/dentist_sheet.dart`), ported from the website's
  `DentistSheet` (Search.tsx): rises over 67% of the screen on a 600 ms ease (`cubic-bezier(.22,1,.36,1)`) with a 60% scrim,
  28 px top corners, a grab handle. Photo, name, Verified, clinic, next slot and languages show at once (they come with the
  result); about and treatments load behind a skeleton. Footer: Full profile / Book.
  Drag the handle down past 110 px (or tap outside, or the X) to close; drag up past 70 px and release to grow to full
  screen (480 ms) and open the profile. The sheet is dropped without a second animation when a page opens from it.
- Left out: the consultation fee row (the backend has no fee fields), the website's double-click to open and the wide-screen side panel.
- **iPhone feel, app-wide:** Cupertino page slide with swipe-back (already), rubber-band scrolling (`BouncingScrollPhysics`),
  no Android ripple, cards and buttons shrink to 97% while pressed (`PressScale`), light haptics on dock switches and the
  sheet, 28 px bottom-sheet corners. All respect "reduce motion" (animations off).

## Tab animations (5 Dec 2026)

- Profile tab bar (dentist and Me): one underline slides between tabs, the icon and label fade to the active colour, the
  active icon grows a little, and a light haptic click marks the switch.
- Tab content (`TabSwitch` in `core/widgets/ui.dart`): fades and slides 7% in the direction of travel (next tab from the
  right, previous from the left) over 300 ms on the website's ease; the leaving tab floats on top so the page doesn't keep its
  height. Used for the profile tabs, Posts | Reels, and Settings (Account | Security).
- `Segmented` pills (all screens): the highlight slides between options.
- "Reduce motion" swaps instantly.

## FMD AI, ported from the website (assistant page)

- **Live mascot**: the website's four WebM clips (`assets/video/assistant-{idle,listening,thinking,explaining}.webm`)
  play through `video_player` and crossfade by mood: idle, listening (you're typing), thinking (answer on its way),
  explaining (answer typing out). Only the current mood plays, and it pauses when the tab is off-screen. Android's
  player drops the alpha channel, so a colour-matrix cutout turns the black background transparent. Reduced motion
  shows the still image.
- **Chat**: new-chat greeting, the question typed in at the website's pace, thinking dots (min 1.8 s), the answer typed
  out with a caret, pieces rising out of blur, urgent red card with Call 112, "Educational guidance, not a diagnosis",
  action buttons, copy / helpful / not helpful. Languages en/hi/te/kn/ta (the demo answers in English and says so).
  Attach up to 3 images (PDF and mic input are left out: need extra plugins and permissions).
- **Drawer** (the website's sidebar): new chat, search, the four tools, saved chats with delete / delete all,
  "Save my chats" switch (history is stored only when on), your account.
- **Tools** (`/assistant/tools/:tool`): treatment budget (estimate, copy as CSV), insurance explainer (claim checklist,
  policy terms), reminders (yours; FMD doesn't monitor), dental history (kept only if you choose; delete removes it all).
  Demo-only data kept per account in the demo backend; the website keeps these in the browser.
- Left out: the website's desktop rail, voice input, PDF attachments.

## Three apps: FMD One, FMD Clinic OS, FMD Scholar

- **FMD One** is used by everyone. Clinic desk work (workspaces, calendar, patients, tasks, staff, billing, reports,
  suppliers, records shared with a clinic) belongs to **FMD Clinic OS**; study (topics, flashcards, quizzes) belongs
  to **FMD Scholar**. Those screens are removed from this app. Home shows a handoff card instead
  ("Open FMD Clinic OS" for dentists and clinic staff, "Open FMD Scholar" for students) that opens the sister app's
  link (`Config.clinicOsUrl`, `Config.scholarUrl`; the installed app claims it, otherwise its web page opens).
  Clinic notifications and the account's "Open in Clinic OS" use the same handoff. The data layer for the clinic
  endpoints stays for those apps and for the tests.
- **Bottom bar by role** (`dockTabsFor` in `lib/shells/dock.dart`, each tab has its name under the icon; FMD AI is
  always the middle tab): patient: Home, Find, FMD AI, Explore, Me · dentist, clinic staff, student, company: Home,
  Explore, FMD AI, Jobs, Me (Find is a card on Home for them) · live build (no Explore, Jobs or FMD AI yet): Home,
  Find, Profile and Verify (dentists), Me. Jobs is a tab, not a pushed page; patients reach no Jobs.
- The Settings gear is now a real cog (it looked like a sun).

## Home, simplified, and who may post

- Home is a greeting, one card for what matters most to your role, then big two-column shortcuts. The "Are you a dentist?"
  card is gone (you pick your role when you sign up).
  - Patient: next visit (or "Find a dentist"); Find, Ask FMD AI, My records, Appointments, Explore.
  - Dentist: your dentist profile (verification status, or completeness once verified); Appointments, Share a post,
    Post a job, Find, FMD AI, Jobs, FMD Clinic OS, Membership.
  - Clinic staff: FMD Clinic OS card; Find, FMD AI, Explore, Jobs, Clinic OS. Student: FMD Scholar card; Find, FMD AI,
    Jobs, Explore, Membership. Company: company page card; Jobs, Explore, FMD AI, Find, Membership.
- **No Clinic OS or Scholar content in this app.** Anything about them (Home cards and tiles, a clinic notification,
  "Get FMD Clinic OS" in the account) opens a "Get the app" sheet that links to the app.
- **Only dentists with a verified registration** post on Explore, list jobs, or do other management. Unverified
  dentists see the buttons and a lock; tapping says "Complete your verification first" with a link to verification.
  Patients, students, companies and staff are told it is for verified dentists. The demo backend enforces it too
  (companies and clinic owners who aren't verified dentists can no longer post).

## FMD Jobs, as on the website

- Same structure as the website's /jobs: a landing page with two doors (Dentist roles, Clinic team) and Featured
  employers; a board per space with search, role chips and City/Type/Experience filters (the bar slides away while you
  scroll down); the job page (photos, who and where, facts, day to day, needs, perks, apply card, report); the employer
  page; My applications; Career profile; Your listings with applicants; Post/Edit job. Same sample jobs and photos.
- Dentist roles take verified dentists only. Applying needs a finished career profile (name, phone, email, city,
  qualifications, CV; dentists also council registration). The profile starts from your account; the CV is a demo
  marker, nothing is uploaded.
- Only verified dentists post, renew, close, and see applicants (clinic owners for their clinic's jobs).
- Not ported: Consultation (visiting specialists for a case), the website's third door. Endpoints are proposed, under
  `/jobs/...`, answered by `demo_jobs.dart` only.

## Jobs motion (`lib/features/jobs/job_motion.dart`)
Every Jobs page slides in (`jobPage`), lists and sections rise in with a stagger (`Reveal`), counts tick up (`CountUp`), in-place state changes cross-fade (`Swap`, `KeepIcon`), logos fly to the page they open (Hero), and a sent application ends on a drawn check (`DoneBadge`). All of it stops when the phone's "remove animations" setting is on. The job page has a swipeable photo header that collapses into a title bar.

## Explore demo content and motion
- **Photos:** ~44 free-licence photos from Wikimedia Commons (CC0, public domain, CC BY, CC BY-SA), cropped to 4:5 WebP in `data/explore/` (also used for Jobs employers in `assets/img/jobs/`). Each one's author and licence is in `data/explore.json` → `credits`. Keep that list if you add or swap photos.
- **People:** 14 creators (verified dentists, a clinic, a student) with their real profile portraits as avatars; 26 posts (carousels, comments), 16 moments, 9 new reels by dentists (`data/reels/r-*.mp4`, built from the photos with ffmpeg: blurred backdrop, slow zoom, crossfades).
- **Where they show:** posts, moments and reels in Explore; a dentist's profile (Posts and Reels tabs, `/explore/clips?by=<id or FMD id>`); Karthik's own Me tab. The demo patient follows three creators so Following isn't empty on a fresh install.
- **Motion** (shared toolkit now in `lib/core/widgets/motion.dart`): staggered feed, topic and tile entrances, animated pills, gradient moment rings, auto-advancing moments with a filling bar, like and keep bounce, double-tap heart burst, image dots, animated like count, reel viewer transition.

## Home: mascot hero (`lib/features/home/`)
The live mascot (left) greets you by name for the time of day, then rotates a quote of the day and a "tap me" nudge in a typed speech bubble; a pulsing ring invites a tap. A tap opens FMD AI through a portal (colour grows from the mascot, it flies to the middle, then melts into the assistant). Question chips carry a prompt into FMD AI. Today's smile habits (morning brush, floss, night brush) are saved on the phone per account; two of three keeps the streak. Post and moment times are short ("5 h", no "ago"). Demo builds only; live builds keep the plain greeting.

## Tab sliding (`lib/shells/tab_slider.dart`)
Tabs move with your finger: drag left or right (outside anything that scrolls sideways, which keeps its own swipe) and the neighbouring page follows one-to-one; release past halfway or with a fling and it settles, otherwise it springs back. At either end of the dock the page resists. Tapping a dock tab plays the same slide. No fading: the page you leave shrinks a little and rounds its corners like a card while the new one slides in beside it. The dock has one pill that glides to the active tab, the active icon swells, and swiping the dock also moves a tab. Demo builds preload every tab so a swipe always reveals a real page; a tab that isn't built yet shows a skeleton page. Every tab keeps its state. A jump with its own transition (the mascot or a question chip on Home) sets `TabSlide.skipNext`. All of it stops when "remove animations" is on.

Tab sliding, speed and long jumps: the pages are drawn from one position number (the finger sets it, a tap animates it), so tapping a far tab sweeps through every tab in between (Home to Me passes Explore, FMD AI, Jobs). Speed is about 150 ms for one tab plus 85 ms per extra tab, never over 0.6 s; letting go after a drag settles in 110-300 ms depending on how fast you flicked.

## Home cold-open (`lib/features/home/home_intro.dart`)
Every cold start and every sign-in (demo builds), Home opens with a short intro: a glowing tile rises from the FMD AI tab in the dock, the mascot springs out of it and arcs up to its place trailing two orbiting ribbons and sparkles, lands with a squash and a ring of light, then the speech bubble pops in and the greeting types. About 3.3 s; tap anywhere to skip. Drawn entirely with `CustomPainter` in the app's blue (no new video or image assets); the flying mascot is the same idle clip as the hero. It does not play when "remove animations" is on, and a Home rebuild within 10 s of the last play doesn't replay it. The typed greeting now counts whole characters, so an emoji can't show half-typed.

Mascot video continuity: the four mood videos are now one shared player each for the whole app (`_Clip` in `lib/features/assistant/mascot.dart`), so any two mascots on screen show the very same frame; the cold-open's flying mascot, the Home mascot and the tap-through portal all hand over without a pose jump (the portal used a still picture before). Home stays on the idle clip (no mid-greeting crossfade between clips, which showed two ghosted mascots). The expanding rings behind the Home mascot are replaced by `MascotAura`: one slow blue ribbon circling it and a few twinkling sparkles, the same language as the cold-open.

Speaking mascot on Home: while a line is being typed (and when tapped) the Home mascot plays the explaining clip, then returns to idle when the line is done. The two clips share a standing pose, and the switch is a hard cut (`AssistantMascot(fade: Duration.zero)`), because the clips are cut out by brightness (their dark eyes are see-through), so anything kept underneath, or a cross-fade, shows as ghosted double eyes. The explaining clip is preloaded. `AssistantMascot.fade` still defaults to 500 ms on the assistant page, where a new mood now fades in over the old one instead of both dipping. The resting ribbon turns about 0.4 times a second (`MascotAura.turns` over `MascotAura.loop`); the cold-open flight turns about 2 a second. Ribbon segments use square caps (round caps made a beaded look) and the ribbon has a pointed head.

## FMD AI page redesign (`lib/features/assistant/`)
- **Entrance, every time the tab comes on screen** (`_enter`, 2 s, replayed when the tab's `TickerMode` turns on, so it also plays under the Home portal and the tab slide): the mascot rises and grows out of a glow with the ribbon-and-sparkle aura (`MascotAura`), then the greeting ("Good evening, Name"), the gradient headline, the sub-line, four starter cards (pop in one after another) and the composer sliding up. Under "remove animations" it is shown at once.
- **Welcome:** tap the mascot for a hop and an idea typed into the box; starter cards type their question into the box and send it; the box rotates example questions while empty and unfocused; a light circles the box border while focused; the send button is a glowing gradient that pops in when there is something to send and shows a spinner while it answers.
- **Chat:** your messages are blue gradient bubbles; the avatar beside each answer breathes a ring of light and says "answering…" while it types; the thinking line rotates phrases; after the latest answer, three follow-up chips (what to do at home, when to see a dentist, explain simply) send a new question.
- Still scripted replies behind the safety rules; nothing new is promised that the backend can't serve.

FMD AI thread: the mascot no longer sits beside the box; it is under the latest answer's copy and rating row (thinking while the answer comes, explaining while it types), with the follow-up questions in a column on the right beside it. The box is full width. A starter card closes the keyboard when it sends.

FMD AI and the keyboard: the tab bar's Scaffold already shrinks a tab for the keyboard and reports a zero inset to it, so the page reads the keyboard from the view (`View.of(context).viewInsets`, refreshed in `didChangeMetrics`). That is what drops the dock-height spacer under the box (the "blank space above the keyboard") and shrinks the welcome while typing.

Home cold-open, when it plays: only on a cold start and on a sign-in. `homeIntroDue` (lib/core/state.dart) is true at launch, Home clears it when it plays the intro, and it is set again whenever the session ends (sign-out, or the server ending it). Any other time Home is built (a rebuild, coming back to the tab, a refresh) the mascot is simply there, with no 10-second timer involved.

## Booking by clinic (demo only, `lib/features/booking/`)
- A dentist can practise at several clinics, with different days and hours at each (e.g. Mon–Sat mornings at one, Mon–Fri evenings at another). Times now belong to a clinic. The demo backend builds this in `lib/core/api/demo/demo_venues.dart`; the backend has no such thing yet, so it stays demo-only (see `docs/07-roadmap.md`).
- Demo API: `GET /providers/{id}/venues`; each day in the slots response has `venues[]` (clinic, area, distance, fee, tags, `slots[{time,state}]`) beside the flat `slots` list; `POST /me/appointments` and reschedule take `clinic_id` and store the clinic name and area on the appointment.
- Slot state is `open`, `few` (filling fast) or `full` (booked, struck through).
- `SlotPicker` (`slot_picker.dart`) follows BookMyShow: a date strip, Morning/Afternoon/Evening chips, a legend, a note when the dentist is at more than one clinic that day, then one card per clinic with its time chips. The profile's Book tab and the booking screen share it. Tapping a time opens `/book/:id?clinic=&date=&time=` with it preselected.
- The profile's "Choose your visit" card was removed: the Book tab is the picker plus one "Book an appointment" button. Review and Booked steps and the appointments list show the clinic; the Clinic tab lists every clinic with address, timing and fee.

## FMD Edge (demo only, `lib/features/edge/`)
- **What it is:** a human coordinator (the website's `/concierge`) who finds verified dentists with open times and arranges the visit. FMD coordinates; the dentist treats. Not an emergency service (112 is shown on the page and on "Urgent follow-up").
- **Where:** a gold "FMD Edge" tile under "What would you like to do?" on Home (patients and students; demo only). Pages `/edge` (landing), `/edge/new` (request) and `/edge/:ref` (one request). The backend has no Edge; demo routes are `/me/edge` (+ `/config`, `/{ref}`, `/messages`, `/cancel`, `/proposals/{id}/respond`) in `demo_edge.dart`.
- **Beyond the website:** the landing page shows your open requests first (status, a five-stage line, "N options are waiting for you"), then how it works, needs to start from (tap one to preselect it), the promise, an emergency notice, and questions. The request is three short steps (need and who it is for; when, where, language, budget; how to reach you with a summary and consent) with the error always shown above the buttons. The phone number is prefilled from the account.
- **Options, not a form to wait on:** the coordinator replies with two real options (a verified dentist, clinic and an open time from the booking slots, with the consultation fee). "Choose and book" books a confirmed appointment at once (it appears under Appointments and the clinic is told); "Not for me" on both makes the coordinator look again with different dentists. Messages go to the coordinator and are acknowledged. Cancel any time while open. At most 3 open requests.
- **Demo pacing:** each coordinator step takes 8 s (`edgeStep`; tests set it to zero) and runs when the request is read, so the app checks every 3–4 s while a page is open.
- **Privacy:** notifications say only "Your coordinator has options for you" and carry no need or notes. The form asks for no medical history.

## Mascot animation, made light (Home and FMD AI)
- **Why:** on a phone, Home ran at about 13 fps (median frame 78 ms). The ribbon was two ribbons of 70 short strokes each, and every stroke was drawn twice with a blur mask (behind and in front of the mascot), plus blurred halos on every sparkle; the cold-open did the same with 158 sparkles. Typing the greeting also rebuilt the whole hero about 30 times a second.
- **Now (about 68–86 fps on the same phone, no frame over 33 ms):** no blur masks anywhere; the glow is a wider, fainter copy of the same shape. One thin ribbon, drawn as seamless tapered quads (`_trail` in `home_intro.dart`), 4 resting sparkles (was 11), 48 sparkles in the rising mascot (was 158) and one ribbon there too. Sparkles share one unit star path instead of building a path each. The tile's glow no longer pulses (an animated blur re-drawn every frame).
- **Layers:** the aura, the mascot video, the bubble's box and the bubble's text each sit on their own `RepaintBoundary`; typing updates only the text (a `ValueNotifier`), and the hero rebuilds only when talking starts or stops. The typing timer pauses while Home is on another tab. `MascotAura` is shared, so the FMD AI page's mascot got the same lighter ribbon.
- **How to measure:** `adb shell dumpsys SurfaceFlinger --latency "<the app's SurfaceView layer>"` (Flutter draws into a SurfaceView, so `gfxinfo` shows no frames).

## Appointment page and payments (demo only)
- Tapping an appointment opens `/appointments/:id`: when and where, dentist, clinic, editable note, payment, the treatment
  bill, a history timeline, Reschedule, Cancel (the refund is shown first), copy details, Book again. The list card only
  shows the payment state and "Manage".
- The checkout is a demo of Razorpay's flow, built so the real one is a swap (docs/apis-payments.md): the server owns the
  amount and checks the signature; the app only shows steps. Methods: UPI, cards, netbanking, wallets and SaveIN EMI.
- Booking offers "Pay now online" or "Pay at the clinic" when the clinic lists a fee. Online confirms on payment. A
  membership is active only after it is paid and verified (it used to activate at once).
- EMI is hidden under ₹3,000 on purpose: a consultation fee is too small for it, a treatment bill is not.
- "Demo: mark visit completed" exists only in demo mode, to reach the bill.

## Payment look and feel (demo only)
- The checkout is the reason to pay in the app, so it is built to feel good: a gradient amount card that counts up, three
  perks (confirmed instantly, refund if you cancel in time, receipt saved), icon method tiles that open smoothly, a
  "talking to your bank" screen with pulsing rings, and a success screen with a drawn tick, confetti and a chime. A
  failure shakes once and says you were not charged. The receipt is a ticket. Shared effects are in `core/widgets/fx.dart`.
- **Sound only when a payment completes** (one short chime, `assets/sound/success.wav`, played with the `video_player`
  already in the app, so no new package). No sounds for taps, steps or failures.
- Effects are cheap on purpose: one painter each, no blur masks, a fixed confetti seed (see the mascot lessons above).
- Appointments: a card per visit with a date block, a status accent and a live "in X" line; "Pay to confirm" is amber.
  The visit page has a gradient hero with a progress tracker, quick actions and a payment card that sells paying online.
- Headers use the plain FMD picture under a flat dark veil (no colour gradient); the state shows in the solid pill and a thin
  line along the bottom edge. The shield mascot sits top right so it never covers an amount.
- My appointments is a two-page swipe (Upcoming | Past): the page follows the finger and the pill follows the page. The
  shell's tab slider leaves sideways scrollers alone, so the two swipes do not fight.

## Phone notifications (floating pop-ups)
- `AlertsHost` (wraps the app in `main.dart`) keeps the 20 s `/me/notifications` poll alive and shows each NEW unread item as a
  real Android heads-up notification (`flutter_local_notifications`, channel `fmd_alerts`, max importance). Tapping it opens the
  item's link. The first list after a sign-in only sets the baseline, so old items never pop up. Android 13+ asks for permission
  once, after sign-in. The small icon is a white mascot silhouette, the large picture is the app icon.
- Local only: it works while the app process is alive (foreground or background). Delivery to a closed app needs FCM and a
  backend that sends pushes, which does not exist yet (see `docs/apis-phase5.md`).
- Build: the plugin needs `compileSdk` 37 and core library desugaring (`android/app/build.gradle.kts`). The icons are looked up
  by name, so `res/raw/keep.xml` stops the release resource shrinker from removing them (without it: `invalid_icon`, no alert).

## Auth synced to the new backend

- **Phones are international.** The server stores E.164 and accepts valid numbers from 50 countries, so the app uses `phone_numbers_parser` (`lib/core/rules/rules.dart`) with a country picker on `PhoneField` (India first, then A–Z). A number typed without `+` is read in the picked country (India by default, as the server does). Login and forgot-password take `+<country code>…` for numbers outside India.
- **Validity follows the server** (`is_valid_number` + supported country), not "10 digits". Messages match the web app.
- **Changing the password ends this session too.** `POST /me/password` revokes every session including the current one, so the app clears the cookies and returns to Log in with "Password changed. Log in with your new password." (`Session.endedByServer`).
- **Origin.** Non-GET calls need an allowed `Origin`; a native app sends none, so staging/production writes return 403 until the backend exempts the app. `FMD_ORIGIN` (build define, unset by default) sends one for test builds. A local backend (`APP_ENV=local`) needs nothing.

## Synced to the backend's `staging` branch (25 Dec 2026)

- **Photo ID.** One government ID, chosen from the server's five types. Aadhaar only with the number masked. The texts that promised a "quick selfie check" now say photo ID, because the server doesn't ask for a selfie. `test/fixtures/api-recorded-session.json` is from before this rule, so `test/rules_test.dart` checks identity separately and `test/live` checks it against a running server.
- **Account waiting to be deleted.** The server answers 423 to everything but signing out and keeping the account, so the router sends every page to `/account/keep` while `deletion_scheduled_for` is set. Asking for deletion in the app isn't built yet.
- **Clinic tab.** A production build lists the dentist's `clinics[]` and reads each from `/public/clinics/{id}`; a day can have two sessions. Demo mode keeps its own venues.
- **"You're offline"** shows only for connection failures. An answer the app can't read says "Something went wrong on our side".
- **Notifications in real mode.** The bell, the list and the phone alerts read `{items, unread}` from the server, and the demo backend answers in the same shape. Their links open the visit list and records; a production build shows the list only.
- **A verified dentist's registration.** A change waits in `pending_registration` and leads to verification; the badge stays. An expired one warns first (`renewal_due_by`), then says patients can't see the profile (`hidden_for_renewal`).
- **"Sign out of all devices"** shows the error when the server couldn't be reached, and keeps the user signed in. A normal sign-out still always works on this phone.
- **A production build offers only what the backend serves:** no Book button in the dentist preview, and Home and Join don't mention features that are demo only.

## One app: the demo's screens on the real backend (25 Dec 2026)

- **Why:** people liked the demo, so the real-backend app shows the same screens instead of hiding what isn't connected.
- **How:** `UnionBackend` (`lib/core/api/demo/union_backend.dart`), a Dio adapter, so no screen changed its data code. It sends what the backend serves straight through, translates booking, visits, bills and clinic files between the two shapes, and answers the rest on the phone from `data/` for the signed-in person.
- **On the phone only (sample data):** Explore's Moments and Clips, Jobs, Scholar, companies, FMD AI, Edge, membership, chats, saved dentists, cover photo, record uploads and sharing, notification preferences. When the backend gets one, delete its line in `onPhone`.
- **Explore is on the server's feed** (`union_explore.dart`, 26 Dec 2026): posts, topics, likes, saves, comments (with replies), follows and
  posting. While the server's feed is off (404) the phone's sample posts are shown instead. What changed on the screens:
  - The white pill on a photo is the post's topic; the author's trailing #tags are shown once, on their own line.
  - Discover lists the server's 15 topics. The server finds a hashtag in every post, but can't
    search words or names: for those the app looks through the first 100 posts.
  - Like and Keep send what they now are (`{on: true|false}`), not "flip it".
  - New post: the tick now says no patient can be identified, which is what the server records. Wording FMD must check first goes to
    review: the app says so, and the post waits on your profile as "Waiting for FMD review".
  - Message is hidden for real dentists: chats have no backend, so they would never get it.
  - Students can't post on the server (only dentists and clinics).
  - The "..." menu: Report on other people's posts and comments (the server's reasons), Delete on your own. A post on your own profile
    no longer offers Follow. Jobs uses the same report sheet, which now says thanks in the sheet instead of a toast.
  - A repost says "Reposted by ..." with its note. Closed comments say why instead of showing a box that would be refused.
  - Comments: like and reply (one level). On your own post you answer as its author, not as a patient, and can pin one comment or hide
    others' from everyone else. A deleted comment that was answered leaves "Comment deleted" above its replies.
  - New post: up to 10 photos, in any order, each with a description that screen readers read out. A hint under the caption says what the
    server would refuse or have FMD check. "Post as" shows when you may post for a clinic too, so a clinic's owner can post without being
    a dentist.
  - Editing a live post changes its words and descriptions only: the server keeps the photos. Unchanged words aren't sent again, because
    the server would check them again and could take the post off the feed.
  - The Me tab shows your clinics' posts next to your own, and those FMD refused or took down, with FMD's note. A refused one can be
    changed and sent again. Website drafts aren't shown.
  - Topics still come from #tags; editing never removes a topic chosen on the website.
  - Repost (in the "..." menu, for verified dentists and clinics): with an optional note, as yourself or your clinic, and undone from the
    same place. It isn't offered on a post already on that profile, or when the author turned reposts off.
  - Collaborators: up to 5 @names when writing a post, until it is submitted (the server fixes them then). An unknown name stops the post
    with the server's message. Those who accept are named under the author ("With ...").
  - An invite waits on the Me tab, where its notification leads: read the post, then accept or decline. "Leave this post" is in its menu
    later. You comment on a post you joined as the dentist or clinic.
  - Posts you joined and your reposts show on your profile and on Me, marked, but reposts aren't in the "posts" count.
  - Not in the app yet: sources, who may comment, turning reposts off, "Made with AI". They keep the server's defaults.
- **Sample dentists** (the authors in Moments, Clips and Jobs) aren't on the server. Their profile and visits stay on the phone, tagged Demo; Edge offers only them, so a real dentist is never "booked" without hearing of it.
- **Production hides sample data** (`Config.full` is false there). Booking and visits are real now but hidden with it: decide which to switch on for the first release.
- **Changing a visit** needs the server's `PATCH /me/appointments/{id}` (backend branch `feat/app-payments`). Without it the app asks for the new time and then cancels the old visit, and Edit note stays off.
- **A dentist with no listed clinic** has no times to pick: Book shows a visit request form (`POST /providers/{id}/visit-requests`).
- **Paying online is real where the server allows it** (`PAYMENTS_ENABLED`, and a clinic with a payment account): the clinic's bill, and the consultation fee when booking (backend branch `feat/app-payments`). Otherwise the app says to pay at the clinic. The server makes the order, decides the amount and checks the signature; paying confirms the visit; cancelling refunds by the demo's rule (more than 24 hours ahead all, 4 to 24 half, later nothing; all of it when the clinic cancels).
- **The checkout screens are for the server's test mode only** (key `rzp_test_log`, no money moves). Against a real Razorpay key the app refuses instead of pretending. Real payments need Razorpay's own checkout in the app (their Flutter plugin, a full Android build) and FMD's partner keys on the server.
- **A fee shown as a range** (₹300 to ₹500) can't be paid online: there's no exact amount. **SaveIN EMI** runs only in the test checkout; **membership** payment is still a sample on the phone.
