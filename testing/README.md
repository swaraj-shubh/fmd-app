# Phone test: the app against the real backend

**Tested:** 25 Dec 2026, on a real Android phone over USB, with the backend running on the laptop.
**App:** branch `staging`, real mode (`FMD_DATA=api`). **Backend:** `APP_ENV=local`; sections 1 to 9 on branch `staging` (`1cc8baa`), section 10 on
`feat/app-payments`, which adds one route to it.

Every tick was done by hand-style taps in the installed app, signed in as a demo user, and checked against the server's own log.
The number after a tick is its screenshot in [screenshots/](screenshots/) (the phone's status bar is cropped off).

- `[x]` works on the phone
- `[ ]` not tested on the phone (the reason is next to it)

## Result

| | |
| --- | --- |
| Screens the app connects to the backend | All work, after the fixes below |
| The demo's screens on the real backend | Back, for patients and dentists ([section 10](#10-the-full-app-on-the-real-backend)) |
| App bugs found | 8, all fixed ([list](#bugs-found-and-fixed-in-the-app)) |
| Backend bugs found | 1, for the backend team ([details](#for-the-backend-team)) |
| Not tested | [List](#not-tested) |

## The demo data

`server/scripts/seed_demo.py` makes it, through the real API, so every rule applies. Only the dentists' and the clinic's
verification are set directly. SMS and email go to the server log, so no real phone gets anything. A second run changes nothing.
The password for all of them is `PASSWORD` in that script.

| Demo user | Mobile | What they are | Tested |
| --- | --- | --- | --- |
| Priya Sharma | +91 90000 00101 | Verified dentist, owns the clinic | Yes |
| Arjun Mehta | +91 90000 00102 | Verified dentist, works at the clinic | Yes |
| Neha Verma | +91 90000 00103 | Front desk | Yes |
| Rahul Gupta | +91 90000 00104 | Patient with a visit request waiting | Yes |
| Sunita Joshi, Aman Khan, Meera Iyer | …105, 106, 107 | Patients in the clinic's own list | No app login needed |

It also makes the listed clinic **FMD Demo Dental Clinic** (Vijay Nagar, Indore) with hours, prices, visits for tomorrow, and one
finished visit with a chart, plan, prescription and bill.

`server/scripts/seed_test_world.py` is a bigger set (5 clinics, about 30 dentists in every verification state). It was **not** run.

## Checklist

### 1. Visitor, not signed in

- [x] Welcome screen ([01](screenshots/01-welcome.jpg))
- [x] Find a dentist opens without an account ([02](screenshots/02-visitor-find.jpg)) · `GET /providers`, `GET /reference/treatments`, `GET /reference/mds-specialties`, `GET /reference/languages`
- [x] Suggestions while typing ([03](screenshots/03-suggestions.jpg)) · `GET /providers/suggest`
- [x] Search by treatment ([04](screenshots/04-search-root-canal.jpg)) and by name, with the clinic on the card ([06](screenshots/06-search-priya-clinic-card.jpg))
- [x] Nothing found: offers a wider search ([05](screenshots/05-search-no-match.jpg))
- [x] Sort ([11](screenshots/11-sort-menu.jpg)), filters ([12](screenshots/12-filters.jpg), [13](screenshots/13-filtered.jpg)) and page 2 ([14](screenshots/14-page-2.jpg))
- [x] How FMD orders results ([10](screenshots/10-how-fmd-orders.jpg))
- [x] Dentist preview ([07](screenshots/07-dentist-preview.jpg)) and full profile ([08](screenshots/08-public-profile.jpg)) · `GET /providers/{id}`, `GET /providers/{id}/photo`
- [x] The profile's Clinic tab: address, split hours, open now ([09](screenshots/09-public-profile-clinic.jpg)) · `GET /public/clinics/{id}`

### 2. Signing in and out

- [x] Wrong password is refused ([15](screenshots/15-login-wrong-password.jpg)), the right one opens Home ([16](screenshots/16-home-patient.jpg)) · `POST /auth/login/password`, `GET /auth/me`
- [x] Log in with a one-time code ([35](screenshots/35-login-otp.jpg)) · `POST /auth/otp`, `POST /auth/login/otp`
- [x] Log in with an email address
- [x] Two-step login ([31](screenshots/31-login-second-step.jpg)) · `POST /auth/mfa/verify`
- [x] Forgot password ([36](screenshots/36-forgot-password.jpg), [37](screenshots/37-reset-password.jpg), [38](screenshots/38-password-reset-done.jpg)) · `POST /auth/password/reset`
- [x] Sign out · `POST /auth/logout`
- [x] Stays signed in after the app is closed and reopened · `POST /auth/refresh` when the session is old

### 3. New account

- [x] Register as a dentist: the mobile field shows the whole number ([39](screenshots/39-phone-field-fixed.jpg)), consent is required ([62](screenshots/62-join.jpg), [63](screenshots/63-register-dentist.jpg))
- [x] The code signs the new account in ([64](screenshots/64-signup-code.jpg), [65](screenshots/65-home-new-dentist.jpg)) · `POST /auth/register`, `POST /auth/otp/verify`

### 4. Account and security (Rahul)

- [x] Me and Settings ([18](screenshots/18-me-patient.jpg), [23](screenshots/23-settings-account.jpg))
- [x] Edit birthday, gender, address and emergency contact; saved values matched the database ([19](screenshots/19-edit-details.jpg), [22](screenshots/22-me-after-save.jpg)) · `PATCH /me`
- [x] PIN code fills the city and state ([20](screenshots/20-address-filled.jpg)) · `GET /me/address/pincode/{pin}`
- [x] A half-filled address warns ([21](screenshots/21-address-incomplete-warning.jpg))
- [x] Add a photo ([40](screenshots/40-photo-choices.jpg), [41](screenshots/41-photo-added.jpg)) and remove it · `PUT`, `GET`, `DELETE /me/photo`
- [x] Email: add, wrong code ([25](screenshots/25-wrong-code.jpg)), verify ([26](screenshots/26-email-verified.jpg)), change ([32](screenshots/32-change-email.jpg)), remove · `POST /me/email`, `/verify`, `/change-start`, `/remove`, `DELETE /me/email`
- [x] Two-step verification on ([27](screenshots/27-2fa-on.jpg)) and off · `POST /me/mfa/start`, `POST` and `DELETE /me/mfa`
- [x] Change password: rules tick as you type ([33](screenshots/33-password-rules.jpg)); Log in opens and says why ([34](screenshots/34-password-changed.jpg)) · `POST /me/password`
- [x] See devices ([28](screenshots/28-sessions.jpg)) and sign one out ([29](screenshots/29-session-signed-out.jpg)) · `GET /me/sessions`, `DELETE /me/sessions/{id}`
- [x] Sign out of all devices ([30](screenshots/30-sign-out-everywhere.jpg)) · `POST /auth/logout-all`
- [x] Account waiting to be deleted: only "Keep my account" and Log out ([80](screenshots/80-keep-my-account.jpg)); keeping it brings everything back · `DELETE /me/deletion`. The deletion was requested through the API, because the app has no screen for that yet.

### 5. Dentist profile (Priya)

- [x] Dentist Home ([42](screenshots/42-home-dentist.jpg)) and My profile ([43](screenshots/43-my-dentist-profile.jpg))
- [x] About ([44](screenshots/44-about-editor.jpg)) and languages ([45](screenshots/45-languages-editor.jpg)) · `PATCH /me/dentist-profile/details`
- [x] Areas ([46](screenshots/46-areas-editor.jpg)), treatments ([47](screenshots/47-treatments-editor.jpg)), experience ([48](screenshots/48-experience-editor.jpg)), awards ([49](screenshots/49-awards-editor.jpg)), memberships ([50](screenshots/50-memberships-editor.jpg)) · `PUT /me/dentist-profile/items/{kind}`
- [x] Profile strength goes up ([51](screenshots/51-profile-filled.jpg), [52](screenshots/52-profile-strength.jpg)), and the public page shows it ([53](screenshots/53-own-public-profile.jpg))
- [x] A verified dentist changes the registration number: the badge stays and the new number waits ([55](screenshots/55-registration-form.jpg), [56](screenshots/56-after-registration-change.jpg), [57](screenshots/57-registration-waiting.jpg)); typing the old number back withdraws it · `PUT /me/dentist-profile`

### 6. Verification

- [x] "You're verified" for a verified dentist ([54](screenshots/54-verify-verified-dentist.jpg)) · `GET /me/verification`
- [x] Step 1, registration and certificate ([66](screenshots/66-verify-start.jpg), [67](screenshots/67-upload-choices.jpg)) · `POST /me/verification/documents`
- [x] Step 2, degree, college search and degree certificate ([68](screenshots/68-degrees-step.jpg), [69](screenshots/69-degree-added.jpg)) · `POST /me/verification/qualifications`, `GET /reference/colleges`
- [x] Step 3, identity ([70](screenshots/70-identity-step.jpg)) · `POST /me/verification/identity`, `/identity/refresh`. The laptop's backend uses the test provider, which passes everyone.
- [x] Step 4, review, consent, submit ([71](screenshots/71-review-step.jpg), [72](screenshots/72-under-review.jpg), [73](screenshots/73-home-pending.jpg)) · `POST /me/verification/submit`
- [ ] Editing or deleting parts of a saved draft (`POST`/`PATCH /me/verification`, `PATCH`/`DELETE` a qualification, `DELETE` a document): not tested on the phone

### 7. Other roles

- [x] Dentist who works at a clinic, Arjun ([58](screenshots/58-home-associate.jpg), [59](screenshots/59-settings-dentist-workspace.jpg))
- [x] "Get Clinic OS" sheet ([60](screenshots/60-get-clinic-os.jpg))
- [x] Front desk, Neha ([61](screenshots/61-home-front-desk.jpg))

### 8. Notifications

- [x] Empty list ([17](screenshots/17-notifications-empty.jpg))
- [x] The clinic answers a visit request, and the phone shows an alert about 16 seconds later ([74](screenshots/74-phone-alert.jpg)) · `GET /me/notifications`
- [x] Bell count and list ([75](screenshots/75-notification-list.jpg)); mark one read ([76](screenshots/76-notification-read.jpg)); mark all read ([78](screenshots/78-all-read.jpg)) · `POST /me/notifications/read`
- [x] Tapping the alert opens the list ([77](screenshots/77-alert-opens-list.jpg))

### 9. No connection

- [x] "You're offline" appears within about 2 seconds ([79](screenshots/79-offline.jpg)), and Try again loads the list once the connection is back

### 10. The full app on the real backend

The demo's screens, with the server's data where it has any. **Real** means the server answered; **sample** means the phone did, because
the backend has no such feature yet. Sample data never shows in a production build.

- [x] Home with the rising mascot, next visit, habits and shortcuts: patient ([83](screenshots/83-home-patient.jpg), [100](screenshots/100-home-tiles.jpg)), dentist ([105](screenshots/105-home-dentist.jpg), [106](screenshots/106-home-dentist-tiles.jpg)) · real visit and account
- [x] Search, with each dentist's next free time ([84](screenshots/84-find-patient.jpg), [85](screenshots/85-find-priya.jpg), [86](screenshots/86-sheet-priya.jpg)) · real · `GET /providers`, `/providers/{id}/availability`
- [x] Book a visit: times, review, sent ([87](screenshots/87-book-times.jpg), [88](screenshots/88-book-review.jpg), [89](screenshots/89-booked.jpg)) · real · `POST /public/clinics/{id}/appointment-requests`
- [x] My appointments, and the clinic confirming one ([90](screenshots/90-my-visits.jpg), [91](screenshots/91-visit-confirmed-list.jpg), [92](screenshots/92-visit-confirmed.jpg)) · real · `GET /me/appointments`
- [x] Move a visit, edit its note, see its history ([93](screenshots/93-reschedule-review.jpg), [94](screenshots/94-visit-edited.jpg)) · real · `PATCH /me/appointments/{id}`
- [x] The clinic's bill on the visit, payments and receipt ([97](screenshots/97-visit-bill.jpg), [95](screenshots/95-payments.jpg), [98](screenshots/98-receipt.jpg)) · real · `GET /me/dental-records`
- [x] Pay the clinic's bill in the app: checkout, UPI approval, receipt, bill settled ([110](screenshots/110-bill-can-pay.jpg), [111](screenshots/111-checkout-bill.jpg), [112](screenshots/112-upi-approve.jpg), [113](screenshots/113-bill-paid.jpg), [114](screenshots/114-receipt-online.jpg)) · real, test mode · `POST /me/bills/{id}/pay`, `/me/payments/{id}/confirm`
- [x] Pay the consultation fee while booking, by card with an OTP: the visit is confirmed at once ([115](screenshots/115-book-pay-online.jpg), [116](screenshots/116-visit-paid.jpg)) · real, test mode · `POST /me/appointments/{id}/pay`
- [x] Cancel a paid visit 14 hours ahead: half comes back, with a notification ([117](screenshots/117-cancel-half-refund.jpg), [118](screenshots/118-visit-refunded.jpg)) · real, test mode · `POST /me/appointments/{id}/cancel`
- [x] Notifications ([104](screenshots/104-notifications.jpg)) · real; their on/off settings are sample
- [x] Records ([101](screenshots/101-records.jpg)) · clinic files real, own uploads and sharing sample
- [x] Explore ([82](screenshots/82-explore-union.jpg), [107](screenshots/107-explore-dentist.jpg)) and booking a dentist from it, tagged Demo ([96](screenshots/96-explore-sample-dentist.jpg)) · sample (before Explore was connected)
- [x] Explore on the real feed ([119](screenshots/119-explore-real-feed.jpg)); like, keep and follow survive a refresh ([121](screenshots/121-after-refresh.jpg)), and the Following tab ([122](screenshots/122-following.jpg)) · real · `/public/feed`, `/content/*`
- [x] Comments, and one with a phone number refused ([124](screenshots/124-comment-added.jpg)) · real · `/content/posts/{id}/comments`
- [x] Discover: topics ([125](screenshots/125-discover-topics.jpg)), one topic ([126](screenshots/126-topic-gums.jpg)), a word ([127](screenshots/127-search-flossing.jpg)) · real
- [x] A dentist's posts on their profile ([128](screenshots/128-profile-real-posts.jpg)), and the kept post under Me ([131](screenshots/131-me-saved.jpg)) · real
- [x] As a dentist: a price is refused ([133](screenshots/133-post-refused.jpg)), a tip goes live ([134](screenshots/134-post-published.jpg)) and shows on the profile ([135](screenshots/135-me-own-posts.jpg)) · real
- [x] Report a post: the menu ([136](screenshots/136-post-menu.jpg)), the reasons ([137](screenshots/137-report-post.jpg)), a note for "Something else" ([138](screenshots/138-report-needs-note.jpg)), sent ([140](screenshots/140-report-sent.jpg)) · real · `POST /content/reports`
- [x] A repost names who reposted it ([139](screenshots/139-reposted-by.jpg)) · real
- [x] Delete your own comment ([142](screenshots/142-own-comment-menu.jpg), [143](screenshots/143-delete-comment.jpg)); the count follows · real · `DELETE /content/comments/{id}`
- [x] Closed comments say why ([144](screenshots/144-comments-closed.jpg)). The sheet was too narrow at first: fixed · real
- [x] A hashtag, searched on the server ([145](screenshots/145-hashtag-search.jpg)) · real · `/public/feed?tag=`
- [x] As a dentist, delete your own post ([146](screenshots/146-own-post-menu.jpg), [147](screenshots/147-delete-post.jpg), [148](screenshots/148-post-deleted.jpg)) · real · `DELETE /content/posts/{id}`
- [x] As a dentist, Me shows your clinic's posts and a refused one with FMD's note ([150](screenshots/150-refused-post.jpg), [151](screenshots/151-refused-menu.jpg)). Changed, its photos reordered and one described, then sent again: it goes live ([154](screenshots/154-resent.jpg)) · real · `/content/posts/{id}`
- [x] A hint stops a phone number before you post ([153](screenshots/153-caption-hints.jpg)) · real
- [x] Edit a live post's photo description · real · `PATCH /content/posts/{id}`
- [x] Comments on your own post: answer as its author, like, pin ([156](screenshots/156-author-menu.jpg), [157](screenshots/157-comments-as-author.jpg)), hide ([158](screenshots/158-comment-hidden.jpg)) · real
- [x] The refused post's tile ([149](screenshots/149-me-refused.jpg)) and form ([152](screenshots/152-edit-refused.jpg)). Sent again; the next post opened at the first tap · real
- [x] Two photos picked from the gallery ([159](screenshots/159-new-post-two-photos.jpg)), posted as the clinic · real
- [x] A patient likes and answers the dentist's comment ([170](screenshots/170-patient-replies.jpg)); there is no Repost in their menu · real
- [x] Inviting a colleague: an unknown @name is refused and nothing is posted ([160](screenshots/160-unknown-name.jpg)); one who accepts is named ([171](screenshots/171-with-colleague.jpg)) · real · `PATCH /content/posts/{id}`
- [x] An invite's notification ([168](screenshots/168-notifications.jpg)) opens Me with the new invite. Read it ([161](screenshots/161-invites.jpg)), decline one, accept one ([162](screenshots/162-invite-accepted.jpg)) · real · `/content/collab-invites`
- [x] Leave a post you joined ([163](screenshots/163-joined-post-menu.jpg), [165](screenshots/165-leave-post.jpg)) · real
- [x] Repost as the clinic: a price in the note is refused ([164](screenshots/164-repost-refused.jpg)); then it shows on Me ([166](screenshots/166-me-repost.jpg), [167](screenshots/167-reposted-card.jpg)), on a dentist's profile ([172](screenshots/172-dentist-profile-reposts.jpg)) and under Following ([173](screenshots/173-following-repost.jpg)). Undoing it: automatic and live tests only · real · `/content/posts/{id}/reposts`
- [x] Moments and Clips open ([132](screenshots/132-clips.jpg)) · sample
- [ ] A post waiting for FMD's review, on the phone: checked by `test/live/explore_test.dart` against the running server
- [x] FMD AI ([82](screenshots/82-fmd-ai-union.jpg)), Jobs ([108](screenshots/108-jobs-dentist.jpg)), Edge ([102](screenshots/102-edge.jpg)), Chats ([103](screenshots/103-chats.jpg)): they open · sample
- [x] Me with posts, saved and cover ([99](screenshots/99-me-patient.jpg), [109](screenshots/109-me-dentist.jpg)) · account real, the rest sample
- [x] Ask a dentist with no clinic for a visit ([129](screenshots/129-book-no-clinic.jpg), [130](screenshots/130-visit-request-sent.jpg)) · real · `POST /providers/{id}/visit-requests`
- [ ] "City or area" and "Available today" in Find, on the phone (area is covered by the automatic run)
- [ ] A clinic's X-ray file, on the phone
- [ ] Netbanking, wallet and EMI on a real bill, on the phone (UPI and card were tested; EMI needs a bill of ₹3,000 or more)

## Bugs found and fixed in the app

| # | What was wrong | Now | Checked by |
| --- | --- | --- | --- |
| 1 | The country code filled the mobile field, so the number had no room (sign-up too) | The number shows in full | Phone, test |
| 2 | Forms stayed open after saving | They close | Phone, test |
| 3 | After a password change, the message showed one screen too late | Log in opens with it | Phone, test |
| 4 | With no connection, "Loading" stayed for 35 to 40 seconds | "You're offline" in about 2 seconds | Phone, test |
| 5 | College search asked the server for every letter | Once, when typing pauses | Test |
| 6 | Step 1 of verification didn't show a new number waiting for FMD | It does | Phone |
| 7 | The app kept asking for notifications while an account waited to be deleted (always refused) | It doesn't ask | Code only |
| 8 | A dentist without a specialty was labelled "Dentist" twice | Once | Code only |
| 9 | "Saved" under Me stayed at the old number after keeping a post, until a pull to refresh | It changes at once | Phone, test |
| 10 | An empty "Pick a time / Continue" bar under the visit request form | Gone when there is no time to pick | Phone, test |
| 11 | "G(" on the circle for "Gum (flap) surgery" | "GF" | Phone |

**Explained:** the first tap after opening the app can seem ignored. The mascot's opening animation takes about 3 seconds, and a tap
anywhere skips it. That is by design.

## For the backend team

- **Fixed on `feat/app-payments`: a confirmed visit said it "has moved".** When a clinic confirms a request, the in-app notification reads "Your visit at … has
  moved", while the SMS for the same event says it's confirmed. The confirm step sends `appointment.updated`
  (`app/services/schedule_service.py:1667`), and that event always uses the "moved" text (`app/services/events.py:155-157`).
- **An oral surgeon's posts say "MDS (Oral)".** `_specialty_short` (`app/services/content_service.py`) cuts "Oral & Maxillofacial Surgery" at the "&".
- **The app needs an allowed `Origin`.** The local server accepts the app's changes; the hosted ones will refuse them until this is
  settled.

## Not tested

- [ ] Use my current location · `GET /me/address/reverse`. It would send the phone owner's real location.
- [ ] Taking a photo with the camera (choosing a file was tested)
- [ ] FMD approving, rejecting or asking for more, then the dentist sending it again. Needs an FMD Admin login.
- [ ] Expired or soon-expiring registration warnings. They need changed dates in the database; covered by automatic tests.
- [ ] Photo ID upload with a person checking it (`KYC_PROVIDER=manual`). The laptop's server uses the test provider. Checked earlier the same day without the phone.
- [ ] An MDS degree
- [ ] The hosted staging server
- [ ] iPhone

**The backend has no API for these, so they are sample data on the phone:** Explore's Moments and Clips, Jobs, FMD AI, Edge, membership, chats,
saved dentists, cover photo, own record uploads and sharing, and notification settings. SaveIN EMI and membership payment have no backend either.

**Payments were tested in test mode only.** No real money moved, and Razorpay itself was not contacted: that needs FMD's partner keys and
Razorpay's own checkout in the app.

## Automatic tests

- `flutter analyze`: no issues. `dart format`: no changes.
- Demo mode: 137 passed, 2 skipped (they only run in a production build, where they pass).
- `test/live/full_app_test.dart` books, moves, edits and cancels a visit, then pays for another and gets the refund, on the running backend: passed.
- `test/live/explore_test.dart` reads, likes, keeps, follows, comments, replies, pins, hides, posts, edits, invites a colleague and reposts on the running backend, then undoes it all: passed.
- Backend (branch `feat/app-payments`): 429 passed, 4 skipped (they need a Typesense server).

## What the test left in the demo database

- **Rahul:** birthday, gender, address and emergency contact; three extra visits on 29 Dec, all cancelled or declined, and their notifications. His original request is untouched. Also one confirmed visit with Priya on 26 Dec at 11:00, with a ₹1,600 bill, now fully paid (₹1,350 of it in the app), two paid visits that were cancelled and refunded, several cancelled visits and one withdrawn visit request.
- **Priya:** a filled-in profile and one unsent verification draft. Her registration is back to the original.
- **FMD Demo Dental Clinic:** a test payment account, and one consultation fee of ₹300 instead of ₹300 to ₹500 (a range can't be paid
  online).
- **Explore:** 20 of the app's sample posts under the test dentists and the demo clinic, with 18 readers who comment (backend branch
  `feat/content-seed`, `scripts/seed_content.py`; `--remove` takes them out). Six were left out because the feed's rules don't allow them.
- **Kavya Demo** (+91 90000 00190): a new test dentist, waiting for review.
- Passwords are back to the demo one. To start clean, reset the local database and run the seed script again.

## Doing it again

1. Start the backend on port 8000 and run `seed_demo.py` once.
2. Connect the phone and run `adb reverse tcp:8000 tcp:8000`, so the phone's `localhost:8000` is the laptop.
3. Install a build made with `FMD_DATA=api` and `FMD_API_BASE=http://localhost:8000/api/v1`.
4. For payments, start the backend from its `feat/app-payments` branch with `PAYMENTS_ENABLED=true`, run `alembic upgrade head`, and open the
   clinic's payment account (Clinic OS, Billing, Online payments).
5. One-time codes are printed in the backend's log.
