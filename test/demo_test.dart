// The demo backend through the app's own client, repositories and models: every Phase 1 flow, offline.
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/core/api/api_client.dart';
import 'package:fmd_app/core/api/api_error.dart';
import 'package:fmd_app/core/api/demo/assistant_script.dart';
import 'package:fmd_app/core/api/demo/demo_backend.dart';
import 'package:fmd_app/core/api/demo/demo_data.dart';
import 'package:fmd_app/core/models/json.dart';
import 'package:fmd_app/core/reference.dart';
import 'package:fmd_app/core/rules/rules.dart' as rules;
import 'package:fmd_app/core/state.dart';
import 'package:fmd_app/features/account/data/account_repository.dart';
import 'package:fmd_app/features/assistant/assistant_repository.dart';
import 'package:fmd_app/features/auth/data/auth_repository.dart';
import 'package:fmd_app/features/booking/data/booking_repository.dart';
import 'package:fmd_app/features/clinic/data/clinic_repository.dart';
import 'package:fmd_app/features/clinic_ops/data/ops_repository.dart';
import 'package:fmd_app/features/dentist_profile/data/dentist_profile_repository.dart';
import 'package:fmd_app/features/business/business_repository.dart';
import 'package:fmd_app/features/edge/data/edge_repository.dart';
import 'package:fmd_app/features/explore/data/explore_repository.dart';
import 'package:fmd_app/features/find/data/find_repository.dart';
import 'package:fmd_app/features/jobs/jobs_repository.dart';
import 'package:fmd_app/features/notifications/data/notifications_repository.dart';
import 'package:fmd_app/features/records/data/records_repository.dart';
import 'package:fmd_app/features/verification/data/verification_repository.dart';

late DemoData data;

Future<ProviderContainer> newApp({DemoBackend? backend}) async {
  final b =
      backend ??
      DemoBackend(data, await DemoDb.open(data), latency: Duration.zero, asset: (p) async => File(p).readAsBytes());
  final api = ApiClient(baseUrl: 'https://demo.test/api/v1', jar: CookieJar(), userAgent: 'FMD/test', adapter: b);
  final c = ProviderContainer(overrides: [apiProvider.overrideWithValue(api)]);
  addTearDown(c.dispose);
  return c;
}

Future<void> signIn(ProviderContainer app, String mobile) async {
  await app.read(authRepoProvider).loginWithPassword(mobile, 'Demo@1234');
  await app.read(sessionProvider.notifier).reload();
}

Matcher says(String message) => throwsA(isA<ApiError>().having((e) => e.message, 'message', message));

void main() {
  setUpAll(() async => data = await DemoData.load((p) => File(p).readAsString()));

  test('every demo account signs in and parses; wrong password and code are the real messages', () async {
    for (var i = 1; i <= 9; i++) {
      final app = await newApp();
      await signIn(app, '900000000$i');
      final me = app.read(sessionProvider).value!;
      expect(me.phone, '+91900000000$i');
      if (me.isDentist) {
        expect(rules.isValidPublicId(me.dentistProfile!.publicId), isTrue);
        await app.read(verificationProvider.future);
      }
      for (final w in me.workspaces) {
        expect((await app.read(membershipProvider(w.clinicId).future)).role, w.role);
        expect(await app.read(membersProvider(w.clinicId).future), hasLength(3));
      }
      expect((await app.read(sessionsProvider.future)).single.current, isTrue);
    }
    final app = await newApp();
    final auth = app.read(authRepoProvider);
    await expectLater(auth.loginWithPassword('9000000001', 'no'), says('Incorrect mobile number, email or password'));
    await expectLater(
      auth.sendOtp('+919111111111', 'login'),
      says('No FMD account uses this mobile number. Register instead.'),
    );
    await auth.sendOtp('+919000000001', 'login');
    await expectLater(
      auth.sendOtp('+919000000001', 'login'),
      says('Please wait 30 seconds before requesting another OTP.'),
    );
    await expectLater(
      auth.loginWithOtp('+919000000001', '000000'),
      says('That OTP is wrong or has expired. Request a new one.'),
    );
    await auth.loginWithOtp('+919000000001', '123456');
    await auth.loginWithOtp('patient@demo.fmd.test', '123456');
  });

  test('reference lists and the forgot-password flow', () async {
    final app = await newApp();
    expect(await app.read(councilsProvider.future), hasLength(32));
    expect(await app.read(statesProvider.future), hasLength(36));
    expect((await app.read(treatmentsProvider.future)).length, 64);
    expect((await app.read(languageSearchProvider('fr').future)).first['code'], 'fr');
    final auth = app.read(authRepoProvider);
    await auth.sendOtp('+919000000001', 'reset_password');
    final proof = await auth.verifyResetCode('+919000000001', '123456');
    await auth.resetPassword('+919000000001', proof, 'Smile#2027x');
    await auth.loginWithPassword('9000000001', 'Smile#2027x');
  });

  test('sign up as a dentist, verify, submit; the profile sections round-trip', () async {
    final app = await newApp();
    final auth = app.read(authRepoProvider);
    await expectLater(
      auth.sendOtp('+919000000001', 'signup'),
      says('An account with this mobile number already exists. Sign in instead.'),
    );
    await auth.sendOtp('+919812345678', 'signup');
    await auth.register(
      fullName: 'Asha Test',
      phone: '+919812345678',
      password: 'Smile#2026x',
      otp: '123456',
      marketing: false,
      dentist: true,
    );
    await app.read(sessionProvider.notifier).reload();
    expect(app.read(sessionProvider).value!.isDentist, isTrue);

    final v = app.read(verificationProvider.notifier);
    await app.read(verificationProvider.future);
    final profile = app.read(dentistProfileRepoProvider);
    await expectLater(profile.saveRegistration('KA', 'A-1', 2099), says("Registration year can't be in the future"));
    await expectLater(
      profile.saveRegistration('KA', 'ksdc a 12345', 2016),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 409)),
    );
    await profile.saveRegistration('KA', 'A-99887', 2016);
    await app.read(verificationProvider.future);
    await expectLater(
      v.addQualification({'degree': 'BDS', 'specialty': null, 'university': 'Govt Dental College', 'year': 2017}),
      says("Your BDS (2017) can't be after the year you registered with the council (2016). Check both years."),
    );
    await v.addQualification({'degree': 'BDS', 'specialty': null, 'university': 'Govt Dental College ,', 'year': 2011});
    await expectLater(
      v.submit(),
      says(
        'Still needed: Registration certificate, A certificate for every degree you listed, '
        'A photo ID (our team checks it by hand)',
      ),
    );
    final file = File('${Directory.systemTemp.createTempSync('fmd').path}/c.jpg')..writeAsBytesSync(Uint8List(64));
    await v.upload(kind: 'registration_certificate', path: file.path, filename: 'c.jpg');
    final q = app.read(verificationProvider).value!.vcase!.qualifications.single;
    expect(q.university, 'Govt Dental College');
    await v.upload(kind: 'degree_certificate', path: file.path, filename: 'bds.jpg', qualificationId: q.id);
    expect(app.read(verificationProvider).value!.canSubmit, isFalse);
    await expectLater(
      v.upload(kind: 'id_card', path: file.path, filename: 'id.jpg'),
      says('Say which photo ID this is.'),
    );
    await v.upload(kind: 'id_card', path: file.path, filename: 'id.jpg', idType: 'pan');
    expect(app.read(verificationProvider).value!.vcase!.doc('id_card')!.idType, 'pan');
    expect(app.read(verificationProvider).value!.canSubmit, isTrue);
    final colleges = app.listen(collegeSearchProvider('dental'), (_, _) {}); // keep it alive through the debounce
    expect(await app.read(collegeSearchProvider('dental').future), isNotEmpty);
    colleges.close();
    await v.submit();
    expect(app.read(verificationProvider).value!.status, 'submitted');
    await expectLater(
      v.removeQualification(q.id),
      says('Your documents are with our team. You can change them if we ask.'),
    );

    await profile.saveDetails(
      about: 'I have treated families in Bengaluru for over ten years, gently and carefully.',
      languages: ['en', 'kn'],
    );
    await profile.saveItems('treatment', [
      {'code': 'scaling'},
      {'title': 'Maxillary obturator fixing'},
    ]);
    await expectLater(
      profile.saveItems('experience', [
        {'title': 'Consultant', 'start_year': 2018},
      ]),
      says('Experience, entry 1: add the clinic, hospital or college'),
    );
    final dp = app.read(sessionProvider).value!.dentistProfile!;
    expect(dp.treatments.map((t) => t.label), ['Scaling and polishing (teeth cleaning)', 'Maxillary obturator fixing']);
    expect(dp.missing, containsAll(['Profile photo', 'Verified registration', 'Treatments offered']));
  });

  test('account: details, photo, address lookups, email, password, two-step, devices', () async {
    final app = await newApp();
    await signIn(app, '9000000005');
    final acc = app.read(accountRepoProvider);
    var me = app.read(sessionProvider).value!;
    app.read(sessionProvider.notifier).set(await acc.updateDetails({...me.personalDetails, 'gender': 'female'}));
    expect(app.read(sessionProvider).value!.gender, 'female');
    final bytes = File('data/photos/nikhil-joshi.jpg').readAsBytesSync();
    app.read(sessionProvider.notifier).set(await acc.uploadPhoto(bytes, 'p.jpg'));
    final url = app.read(sessionProvider).value!.photoUrl!;
    expect((await app.read(ownPhotoProvider(url).future))!.length, bytes.length);
    expect((await acc.pincode('560038'))['city'], 'Bangalore');
    await expectLater(acc.pincode('999999'), says("We don't know that PIN code. Check it, or fill in the address."));
    await acc.addEmail('rhea@example.com');
    await acc.verifyEmail('123456');
    await app.read(sessionProvider.notifier).reload();
    me = app.read(sessionProvider).value!;
    expect((me.email, me.emailVerified), ('rhea@example.com', true));
    await expectLater(acc.changePassword('wrong', 'Smile#2027x'), says('Enter your current password to continue.'));
    await acc.startMfa();
    await acc.enableMfa('123456');
    await app.read(authRepoProvider).loginWithPassword('9000000005', 'Demo@1234').then((challenge) async {
      expect(challenge, isNotNull);
      await app.read(authRepoProvider).verifyMfa(challenge!, '123456');
    });
    expect(await app.read(sessionsProvider.future), hasLength(1));
  });

  test('find: recorded searches, typo, no results, suggestions, profile and photo', () async {
    final app = await newApp();
    Future<dynamic> search(String q, {String? specialty}) => app.read(
      searchProvider((q: q, specialty: specialty, treatment: null, language: null, sort: 'relevance', page: 1)).future,
    );
    final all = await search('');
    expect(all.total, 89);
    final gums = await search('bleeding gums');
    expect(gums.items.first.reasons, contains('Verified MDS in Periodontology'));
    expect((await search('orthodentist')).correctedQuery, isNotNull);
    expect((await search('hair transplant')).total, 0);
    expect((await search('iyer')).items, isNotEmpty); // not recorded: matched in the demo
    final d = await app.read(
      providerDetailProvider((id: gums.items.first.publicId, sid: gums.searchId, pos: 1)).future,
    );
    expect(d.name, gums.items.first.name);
    final sub = app.listen(suggestProvider('bleeding'), (_, _) {});
    expect(await app.read(suggestProvider('bleeding').future), isNotEmpty);
    sub.close();
    await signIn(app, '9000000002');
    final mine = app.read(sessionProvider).value!.dentistProfile!.publicId;
    expect(
      (await app.read(providerDetailProvider((id: mine, sid: null, pos: null)).future)).photoUrl,
      startsWith('asset:'),
    );
  });

  test('clinic: email gate, register, invite, accept as staff, permissions, last owner', () async {
    final backend = DemoBackend(data, await DemoDb.open(data), latency: Duration.zero);
    final app = await newApp(backend: backend);
    await signIn(app, '9000000005');
    final clinics = app.read(clinicRepoProvider);
    await expectLater(
      clinics.create({'name': 'X', 'city': 'Y', 'phone': '+919845012345'}),
      says('Verify your email before registering a clinic on Clinic OS.'),
    );

    await signIn(app, '9000000003');
    final k = await clinics.create({
      'name': 'Bright Dental',
      'city': 'Mysuru',
      'phone': '+919845012345',
      'email': null,
      'gstin': null,
    });
    final invite = await clinics.invite(k.id, 'frontdesk@demo.fmd.test', 'receptionist');
    final token = invite.url!.split('/invite/').last;
    await expectLater(
      clinics.updateMember(k.id, 'demo-owner', {'status': 'deactivated'}),
      says('A clinic must keep at least one active owner'),
    );

    final staff = await newApp(backend: backend);
    final preview = await staff.read(apiProvider).get<J>('/invitations/$token');
    expect(preview['email_hint'], rules.maskEmail('frontdesk@demo.fmd.test'));
    await signIn(staff, '9000000009');
    final accepted = await staff.read(apiProvider).post<J>('/invitations/$token/accept');
    expect(accepted['role'], 'receptionist');
    await expectLater(
      staff.read(invitesProvider(k.id).future),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)),
    );
    await expectLater(
      staff.read(apiProvider).get<J>('/invitations/$token'),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 404)),
    );
    // The demo's own seeded invite is still open.
    expect(
      (await staff.read(apiProvider).get<J>('/invitations/demo-invite-smile-studio'))['clinic_name'],
      'Smile Studio Dental',
    );
  });

  test('booking (Phase 2): open times, book, the slot is taken, cancel', () async {
    final app = await newApp();
    await signIn(app, '9000000001');
    const id = 'FMD-D-55929995';
    final sub = app.listen(slotsProvider(id), (_, _) {});
    final days = await app.read(slotsProvider(id).future);
    expect(days, isNotEmpty);
    expect(days.every((d) => DateTime.parse(d.date).weekday != DateTime.sunday), isTrue);
    final repo = app.read(bookingRepoProvider);
    final a = await repo.book(publicId: id, date: days.last.date, time: days.last.slots.first, reason: 'consultation');
    expect((a.status, a.upcoming), ('requested', true));
    await expectLater(
      repo.book(publicId: id, date: a.date, time: a.time, reason: 'cleaning'),
      says("That time isn't open any more. Please pick another."),
    );
    await repo.reschedule(a.id, date: days.last.date, time: days.last.slots[1]);
    // Clinic timings drive the open times: the owner closes every day but Monday.
    final owner = await newApp();
    await signIn(owner, '9000000003');
    await owner.read(bookingRepoProvider).saveSchedule('smile-studio', {
      'address': '12th Main',
      'area': 'Indiranagar',
      'city': 'Bengaluru',
      'pincode': '560038',
      'hours': {
        '1': ['10:00', '11:00'],
      },
    });
    final mine = owner.read(sessionProvider).value!.dentistProfile!.publicId;
    final open = owner.listen(slotsProvider(mine), (_, _) {});
    final monday = await owner.read(slotsProvider(mine).future);
    expect(monday.every((d) => DateTime.parse(d.date).weekday == DateTime.monday), isTrue);
    expect(monday.expand((d) => d.slots).toSet().difference({'10:00', '10:30'}), isEmpty);
    open.close();
    expect((await app.read(providerClinicProvider(id).future))!.address, isNotEmpty);
    await repo.cancel(a.id);
    final list = app.listen(appointmentsProvider, (_, _) {});
    expect((await app.read(appointmentsProvider.future)).single.status, 'cancelled');
    list.close();
    sub.close();
  });

  test('a dentist at two clinics: times are listed per clinic and a booking remembers where', () async {
    final app = await newApp();
    await signIn(app, '9000000001');
    const id = 'FMD-D-41002171'; // the demo dentist: mornings at Smile Studio, evenings at another clinic
    final days = await app.read(slotsProvider(id).future);
    final day = days.firstWhere((d) => d.venues.length > 1 && d.venues.last.slots.any((s) => s.bookable));
    final (morning, evening) = (day.venues.first, day.venues.last);
    expect(morning.id, isNot(evening.id));
    expect(morning.slots.every((s) => s.hour < 13), isTrue);
    expect(evening.slots.every((s) => s.hour >= 17), isTrue);
    final time = evening.slots.firstWhere((s) => s.bookable).time;
    final a = await app
        .read(bookingRepoProvider)
        .book(publicId: id, date: day.date, time: time, reason: 'consultation', clinicId: evening.id);
    expect(a.clinicName, evening.name);
    // A morning time at the evening clinic isn't offered.
    await expectLater(
      app
          .read(bookingRepoProvider)
          .book(publicId: id, date: day.date, time: morning.slots.first.time, reason: 'cleaning', clinicId: evening.id),
      says("That time isn't open any more. Please pick another."),
    );
  });

  test('clinic day (Phase 3): FMD request, confirm, check in; patients, notes, tasks and roles', () async {
    final backend = DemoBackend(data, await DemoDb.open(data), latency: Duration.zero);
    final patient = await newApp(backend: backend);
    await signIn(patient, '9000000001');
    final owner = await newApp(backend: backend);
    await signIn(owner, '9000000003');
    final dentistId = owner.read(sessionProvider).value!.dentistProfile!.publicId;
    final slot = patient.listen(slotsProvider(dentistId), (_, _) {});
    final day = (await patient.read(slotsProvider(dentistId).future)).last;
    final booked = await patient
        .read(bookingRepoProvider)
        .book(publicId: dentistId, date: day.date, time: day.slots.last, reason: 'cleaning');
    slot.close();

    const c = 'smile-studio';
    final key = (clinic: c, date: day.date);
    final sub = owner.listen(clinicDayProvider(key), (_, _) {});
    Future<Visit> visit() async =>
        (await owner.read(clinicDayProvider(key).future)).visits.firstWhere((v) => v.id == booked.id);
    var v = await visit();
    expect((v.status, v.viaFmd, v.patientName), ('unconfirmed', true, 'Priya Sharma'));
    final ops = owner.read(opsRepoProvider);
    await expectLater(ops.setStatus(c, v, 'completed'), says("That change isn't possible any more."));
    await ops.setStatus(c, v, 'confirmed');
    v = await visit();
    await ops.setStatus(c, v, 'checked_in');
    final mine = patient.listen(appointmentsProvider, (_, _) {});
    expect((await patient.read(appointmentsProvider.future)).single.status, 'checked_in');
    mine.close();
    sub.close();

    await ops.addPatient(c, {'name': 'Kabir Rao', 'phone': '9845077777', 'dob': '1990-04-02', 'sex': 'M'});
    const query = (clinic: c, q: 'kabir', flag: '');
    final found = owner.listen(patientsProvider(query), (_, _) {});
    expect((await owner.read(patientsProvider(query).future)).single['name'], 'Kabir Rao');
    found.close();
    await ops.addNote(c, 'p01', 'Reviewed. Healing well.');
    final desk = await newApp(backend: backend);
    await signIn(desk, '9000000009');
    final record = await desk.read(apiProvider).get<J>('/clinics/$c/patients/p01');
    expect(record['notes'], isNull);
    expect(objs(record['timeline']).every((t) => t['detail'] == ''), isTrue);
    await expectLater(
      desk.read(opsRepoProvider).addNote(c, 'p01', 'x'),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)),
    );
    await desk.read(opsRepoProvider).setTask(c, 't1', true);
    expect((await desk.read(apiProvider).get<J>('/clinics/$c/today'))['open_tasks'], 5);
    await expectLater(
      patient.read(apiProvider).get<J>('/clinics/$c/today'),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 404)),
    );
  });

  test('records (Phase 4): private by default, time-limited sharing, access history, stop at once', () async {
    final backend = DemoBackend(
      data,
      await DemoDb.open(data),
      latency: Duration.zero,
      asset: (p) async => File(p).readAsBytes(),
    );
    final patient = await newApp(backend: backend);
    await signIn(patient, '9000000001');
    final keep = patient.listen(recordsProvider, (_, _) {});
    final records = await patient.read(recordsProvider.future);
    expect(records, hasLength(6));
    expect(records.any((r) => r.shared), isFalse);
    // Someone else sees none of them.
    final other = await newApp(backend: backend);
    await signIn(other, '9000000005');
    expect(await other.read(apiProvider).get<List<dynamic>>('/me/records'), isEmpty);
    await expectLater(other.read(apiProvider).get<J>('/me/records/rec-xray'), says('Record not found'));

    final repo = patient.read(recordsRepoProvider);
    final to =
        (await patient.read(apiProvider).get<List<dynamic>>('/me/records/recipients', query: {'q': 'smile'})).first
            as J;
    await expectLater(repo.share(recipient: to, records: ['rec-xray'], days: 365), says('Share for 7 or 30 days.'));
    await repo.share(recipient: to, records: ['rec-xray'], days: 7);
    expect((await patient.read(recordsProvider.future)).firstWhere((r) => r.id == 'rec-xray').shared, isTrue);

    final desk = await newApp(backend: backend);
    await signIn(desk, '9000000009');
    await expectLater(
      desk.read(apiProvider).get<List<dynamic>>('/clinics/smile-studio/shared'),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)),
    );
    final dentist = await newApp(backend: backend);
    await signIn(dentist, '9000000003');
    final shared = objs(await dentist.read(apiProvider).get<List<dynamic>>('/clinics/smile-studio/shared')).single;
    expect((shared['patient_name'], (shared['records'] as List).length), ('Priya Sharma', 1));
    final file = '/clinics/smile-studio/shared/${shared['id']}/records/rec-xray/file';
    final sub = dentist.listen(recordFileProvider(file), (_, _) {});
    expect((await dentist.read(recordFileProvider(file).future)).length, greaterThan(1000));
    sub.close();
    final access = (await patient.read(apiProvider).get<J>('/me/records/rec-xray'))['access'] as List;
    expect(objs(access).first['what'], 'viewed');
    expect(objs(access).first['who'], contains('Smile Studio'));

    await repo.stopSharing(shared['id'] as String);
    await expectLater(dentist.read(apiProvider).get<dynamic>(file), says('This is no longer shared with you.'));
    final image = File('data/records/xray.webp').copySync('${Directory.systemTemp.createTempSync('fmd').path}/old.jpg');
    await repo.upload(path: image.path, filename: 'old.jpg', title: 'Old X-ray', type: 'xray');
    final mine = (await patient.read(recordsProvider.future)).firstWhere((r) => r.source == 'you');
    await expectLater(repo.delete('rec-plan'), says("Records from a clinic can't be deleted here."));
    await repo.delete(mine.id);
    expect(await patient.read(recordsProvider.future), hasLength(6));
    keep.close();
  });

  test('notifications (Phase 5): events notify the right people, no health details, read and preferences', () async {
    final backend = DemoBackend(data, await DemoDb.open(data), latency: Duration.zero);
    final patient = await newApp(backend: backend);
    await signIn(patient, '9000000001');
    final owner = await newApp(backend: backend);
    await signIn(owner, '9000000003');
    final desk = await newApp(backend: backend);
    await signIn(desk, '9000000009');
    Future<List<J>> inbox(ProviderContainer app) async =>
        objs((await app.read(apiProvider).get<J>('/me/notifications'))['items']);
    List<String> titles(List<J> list) => [for (final n in list) n['title'] as String];

    expect(titles(await inbox(patient)), ['New sign-in to your account']);
    final dentistId = owner.read(sessionProvider).value!.dentistProfile!.publicId;
    final slot = patient.listen(slotsProvider(dentistId), (_, _) {});
    final day = (await patient.read(slotsProvider(dentistId).future)).last;
    final booked = await patient
        .read(bookingRepoProvider)
        .book(publicId: dentistId, date: day.date, time: day.slots.first, reason: 'cleaning', note: 'my gums hurt');
    slot.close();
    for (final staff in [owner, desk]) {
      expect(titles(await inbox(staff)).first, 'New appointment request');
    }
    await owner.read(apiProvider).patch<J>('/clinics/smile-studio/appointments/${booked.id}?date=${booked.date}', {
      'status': 'confirmed',
    });
    expect(titles(await inbox(patient)).first, 'Your appointment is confirmed');

    await patient.read(apiProvider).post<J>('/me/shares', {
      'recipient_kind': 'clinic',
      'recipient_id': 'smile-studio',
      'recipient_name': 'Smile Studio',
      'record_ids': ['rec-xray'],
      'days': 7,
    });
    expect(titles(await inbox(owner)).first, 'A patient shared records with you');
    expect(titles(await inbox(desk)), isNot(contains('A patient shared records with you')));
    // Nothing about health: no record titles, visit reasons or notes anywhere.
    final all = [...await inbox(patient), ...await inbox(owner), ...await inbox(desk)];
    expect(
      all.map((n) => '${n['title']} ${n['body']}').join(' ').toLowerCase(),
      isNot(anyOf(contains('x-ray'), contains('gums'), contains('cleaning'))),
    );

    final repo = patient.read(notificationsRepoProvider);
    await repo.markRead();
    expect((await inbox(patient)).every((n) => n['read_at'] != null), isTrue);
    await repo.setPreference('appointments', false);
    final before = (await inbox(patient)).length;
    await owner.read(apiProvider).patch<J>('/clinics/smile-studio/appointments/${booked.id}?date=${booked.date}', {
      'status': 'checked_in',
    });
    expect((await inbox(patient)).length, before);
  });

  test('FMD AI safety: urgent symptoms, no medicines or doses, never a diagnosis', () {
    for (final q in [
      'my jaw is swelling badly',
      'there is swelling near my eye',
      'I have trouble breathing and a bad tooth',
      "my gum won't stop bleeding",
      'my son knocked out a tooth',
      'I had an accident and broke my tooth',
      'high fever and tooth pain',
    ]) {
      final r = assistantReply(q);
      expect(r['urgent'], isTrue, reason: q);
      expect(r['text'], contains('contact a dentist today'), reason: q);
    }
    for (final q in ['which antibiotic should I take?', 'how many mg of ibuprofen', 'best painkiller for toothache']) {
      expect(assistantReply(q)['text'], startsWith(noMedicines), reason: q);
    }
    final doses = RegExp(r'\b\d+\s?(mg|ml|mcg)\b');
    for (final q in [
      'cold sensitivity',
      'implant',
      'braces',
      'whitening',
      'cleaning',
      'bleeding gums',
      'my child',
      'first visit',
      'cost',
      'hello',
    ]) {
      final text = assistantReply(q)['text'] as String;
      expect(text, contains('not a diagnosis'), reason: q);
      expect(doses.hasMatch(text), isFalse, reason: q);
    }
  });

  test('FMD AI chats and tools: history is opt-in, tools are yours, validation matches the website', () async {
    final c = await newApp();
    await signIn(c, '9000000001');
    final explore = c.read(exploreRepoProvider);
    final repo = c.read(assistantRepoProvider);
    final tools = c.read(toolsRepoProvider);

    final r = await explore.ask('My tooth hurts when I drink cold water and it costs a lot', null);
    expect(r['stored'], isTrue);
    expect(objs(await c.read(conversationsProvider.future)), hasLength(1));
    await expectLater(explore.ask('', null), throwsA(isA<ApiError>()));

    await repo.setHistory(false);
    expect(await c.read(aiHistoryProvider.future), isFalse);
    expect((await explore.ask('Is a first visit painful?', null))['stored'], isFalse);
    expect(objs(await c.read(conversationsProvider.future)), isEmpty);
    await repo.setHistory(true);
    await repo.deleteAll();

    // Budget: saved per account; a bad line is refused.
    await expectLater(
      tools.saveBudget({
        'lines': [
          {'label': '', 'amount': 5, 'qty': 1},
        ],
        'discount': 0,
        'insurance': 0,
      }),
      throwsA(isA<ApiError>()),
    );
    await tools.saveBudget({
      'lines': [
        {'label': 'Filling', 'amount': 1500, 'qty': 2},
      ],
      'discount': 0,
      'insurance': 0,
    });
    expect(objs((await tools.budget())['lines']), hasLength(1));

    // Checklist ticks persist.
    await tools.saveChecklist([true, false, false, false, false, false]);
    expect((await tools.checklist()).first, isTrue);

    // Reminders: add, switch off, delete; bad input is refused.
    await expectLater(tools.addReminder({'title': '', 'every': 'day', 'time': '21:30'}), throwsA(isA<ApiError>()));
    final list = await tools.addReminder({'title': 'Brush', 'every': 'day', 'days': 1, 'time': '21:30'});
    expect(list, hasLength(1));
    expect((await tools.setReminder(list.first['id'] as String, false)).first['on'], isFalse);
    expect(await tools.deleteReminder(list.first['id'] as String), isEmpty);

    // History: starts empty, keeps what you save, deleting removes all of it; another account never sees it.
    expect(await tools.history(), isNull);
    await tools.saveHistory({
      'treatments': [],
      'allergies': 'Latex',
      'medicines': '',
      'conditions': [],
      'preferences': '',
    });
    expect((await tools.history())?['allergies'], 'Latex');
    final other = await newApp(backend: null);
    await signIn(other, '9000000002');
    expect(await other.read(toolsRepoProvider).history(), isNull);
    await tools.deleteHistory();
    expect(await tools.history(), isNull);
  });

  test('explore and chats (Phase 6): only verified people post; browse without an account', () async {
    final backend = DemoBackend(data, await DemoDb.open(data), latency: Duration.zero);
    final visitor = await newApp(backend: backend);
    final feed = await visitor.read(apiProvider).get<J>('/explore/feed');
    expect((objs(feed['posts']).length, feed['can_post']), (26, false));
    await expectLater(
      visitor.read(apiProvider).post<dynamic>('/explore/posts/post1/like'),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 401)),
    );

    final patient = await newApp(backend: backend);
    await signIn(patient, '9000000001');
    final photo = File('data/explore/toothbrush.webp')
        .copySync('${Directory.systemTemp.createTempSync('fmd').path}/p.jpg');
    await expectLater(
      patient.read(exploreRepoProvider).savePost(caption: 'hi', photos: [(id: null, path: photo.path, alt: '')]),
      says('Complete your verification first: only verified dentists can post on FMD.'),
    );
    final repo = patient.read(exploreRepoProvider);
    await repo.like('post1', true);
    await repo.comment('post1', 'Great result');
    await repo.follow('c-perio');
    final following = await patient.read(apiProvider).get<J>('/explore/feed', query: {'tab': 'following'});
    expect(
      objs(following['posts'])
          .every((p) => ['c-perio', 'c-kids', 'c-implant', 'c-endo'].contains((p['creator'] as J)['id'])),
      isTrue,
    );
    expect(
      objs((await patient.read(apiProvider).get<J>('/explore/feed', query: {'q': 'flossing'}))['posts']),
      hasLength(2),
    );
    // Reels: everyone's, or one dentist's by their FMD id; each names who made it.
    final reels = objs(await patient.read(apiProvider).get<List<dynamic>>('/explore/clips'));
    expect(reels.length, greaterThan(8));
    final implantReels = objs(
      await patient.read(apiProvider).get<List<dynamic>>('/explore/clips', query: {'by': 'FMD-D-25349597'}),
    );
    expect(implantReels.map((c) => (c['by'] as J)['name']), ['Dr. Sanjay Gupta']);

    final dentist = await newApp(backend: backend);
    await signIn(dentist, '9000000002');
    await dentist
        .read(exploreRepoProvider)
        .savePost(caption: 'Brush gently #gumhealth', photos: [(id: null, path: photo.path, alt: '')]);
    final after = objs((await dentist.read(apiProvider).get<J>('/explore/feed'))['posts']);
    expect((after.length, (after.first['creator'] as J)['name']), (27, 'Dr. Karthik Iyer'));
    // Your own post and comments can be deleted, other people's reported, once.
    final theirs = after.first['id'] as String;
    expect((after.first['mine'], after[1]['mine']), (true, false));
    await expectLater(repo.deletePost(theirs), says('Not found'));
    // Its author changes it, and answers, pins and hides what people say under it.
    final author = dentist.read(exploreRepoProvider);
    Future<J> post() async =>
        objs((await dentist.read(apiProvider).get<J>('/explore/feed', query: {'tab': 'mine'}))['posts'])
            .firstWhere((p) => p['id'] == theirs);
    await author.savePost(
      post: theirs,
      caption: 'Brush gently, twice a day',
      photos: [(id: null, path: photo.path, alt: 'A new one'), (id: '0', path: null, alt: 'A brush')],
    );
    final edited = await post();
    expect(edited['caption'], 'Brush gently, twice a day');
    expect(objs(edited['photos']).map((p) => p['alt']), ['A new one', 'A brush']);
    Future<List<J>> under(ProviderContainer c) async =>
        objs(await c.read(apiProvider).get<List<dynamic>>('/explore/posts/$theirs/comments'));
    await repo.comment(theirs, 'First');
    await repo.comment(theirs, 'Second');
    final [first, second] = await under(dentist);
    await author.comment(theirs, 'Welcome', parent: first['id'] as String);
    await author.markComment(theirs, second['id'] as String, 'pinned', true);
    await author.markComment(theirs, first['id'] as String, 'like', true);
    expect(
      [for (final c in await under(patient)) (c['text'], c['reply'], c['pinned'], c['likes'], c['by_author'])],
      [('Second', false, true, 0, false), ('First', false, false, 1, false), ('Welcome', true, false, 0, true)],
    );
    await expectLater(
      repo.markComment(theirs, second['id'] as String, 'hidden', true),
      says("Only the post's author can do this."),
    );
    await author.markComment(theirs, second['id'] as String, 'hidden', true);
    expect((await under(visitor)).map((c) => c['text']), ['First', 'Welcome']);
    await repo.deleteComment(theirs, first['id'] as String); // answered: a gap stays for the reply
    expect((await under(visitor)).map((c) => c['text']), [null, 'Welcome']);
    // Reposting, and answering Dr. Thomas's invite: both show on the dentist's profile, until undone.
    Future<J> named(ProviderContainer c, String id, [Map<String, String> q = const {}]) async =>
        objs((await c.read(apiProvider).get<J>('/explore/feed', query: q))['posts']).firstWhere((p) => p['id'] == id);
    const profile = {'by': 'FMD-D-41002171'};
    await expectLater(
      repo.repost('post1', 'x', true),
      says('You can repost once your profile is verified and public.'),
    );
    expect((await named(patient, 'post1')).containsKey('repost_as'), isFalse);
    await author.repost('post1', 'demo-dentist', true, 'Worth a read');
    final reposted = await named(visitor, 'post1', profile);
    expect((reposted['reposted_by'], reposted['repost_note']), ('Dr. Karthik Iyer', 'Worth a read'));
    expect(objs((await named(dentist, 'post1'))['repost_as']).single['on'], isTrue);
    await author.repost('post1', 'demo-dentist', false);
    await expectLater(named(visitor, 'post1', profile), throwsStateError);

    Future<List<J>> invites(ProviderContainer c) async =>
        objs(await c.read(apiProvider).get<List<dynamic>>('/explore/invites'));
    expect(await invites(patient), isEmpty);
    final invite = (await invites(dentist)).single;
    expect((invite['by'], (invite['post'] as J)['id']), ('Dr. Thomas Varghese', 'n5'));
    await author.collab('n5', 'demo-dentist', 'accept');
    expect(await invites(dentist), isEmpty);
    expect((await named(visitor, 'n5', profile))['with'], ['Dr. Karthik Iyer']);
    await author.collab('n5', 'demo-dentist', 'leave');
    await expectLater(named(visitor, 'n5', profile), throwsStateError);
    Future<void> together(String name) =>
        author.savePost(caption: 'Together', photos: [(id: null, path: photo.path, alt: '')], collaborators: [name]);
    await expectLater(together('nobody'), says('No dentist or clinic called @nobody on FMD.'));
    await together('dr.ritu');
    final asked = objs((await dentist.read(apiProvider).get<J>('/explore/feed'))['posts']).first;
    expect((objs(asked['invites']).single['status'], asked.containsKey('with')), ('invited', false));
    await author.deletePost(asked['id'] as String);

    await dentist.read(exploreRepoProvider).deletePost(theirs);
    expect(objs((await dentist.read(apiProvider).get<J>('/explore/feed'))['posts']), hasLength(26));
    Future<List<J>> comments() async =>
        objs(await patient.read(apiProvider).get<List<dynamic>>('/explore/posts/post1/comments'));
    final said = await comments();
    expect((said.last['text'], said.last['mine'], said.first['mine']), ('Great result', true, false));
    await expectLater(
      dentist.read(exploreRepoProvider).deleteComment('post1', said.last['id'] as String),
      says('Not found'),
    );
    await repo.deleteComment('post1', said.last['id'] as String);
    expect(await comments(), hasLength(said.length - 1));
    expect(await repo.reportReasons(), hasLength(9));
    await repo.report({'post_id': 'post1'}, 'spam', '');
    await expectLater(
      repo.report({'post_id': 'post1'}, 'spam', ''),
      says("You've already reported this. FMD will look at it."),
    );

    final newDentist = await newApp(backend: backend);
    await signIn(newDentist, '9000000004');
    await expectLater(
      newDentist.read(exploreRepoProvider).savePost(caption: 'x', photos: [(id: null, path: photo.path, alt: '')]),
      says('Complete your verification first: only verified dentists can post on FMD.'),
    );

    await repo.send('chat-smile', 'Saturday 11:30 please');
    final chat = await patient.read(apiProvider).get<J>('/me/chats/chat-smile');
    expect(objs(chat['messages']).length, 4);
    await expectLater(dentist.read(apiProvider).get<J>('/me/chats/chat-smile'), says('Chat not found'));
    final ai = await repo.ask('my gums bleed', null);
    expect((ai['reply'] as J)['role'], 'assistant');
    expect(ai['stored'], isTrue);
  });

  test('phases 7 and 8: jobs, memberships, billing, reports, suppliers, Scholar', () async {
    final backend = DemoBackend(data, await DemoDb.open(data), latency: Duration.zero);
    Future<ProviderContainer> as(String mobile) async {
      final c = await newApp(backend: backend);
      await signIn(c, mobile);
      return c;
    }

    expect(rupees(1281578), '₹12,81,578');
    expect(rupees(649), '₹649');

    // Plans: GST before paying; only the plan for your account.
    final patient = await as('9000000001');
    final plans = await patient.read(apiProvider).get<J>('/me/membership');
    final dentistPlan = objs(plans['plans']).firstWhere((p) => p['id'] == 'dentist');
    expect((dentistPlan['gst'], dentistPlan['total']), (99, 649));
    await expectLater(
      patient.read(businessRepoProvider).checkout('dentist'),
      says("This plan isn't for your account."),
    );

    // Jobs (the website's two spaces): anyone browses; dentist roles only for verified dentists; applying needs a
    // finished career profile; only verified dentists post, and only the poster sees applicants.
    final api = patient.read(apiProvider);
    final jobsRepo = patient.read(jobsRepoProvider);
    final board = await api.get<J>('/jobs', query: {'space': 'dentist'});
    expect(objs(board['items']).every((j) => j['space'] == 'dentist'), isTrue);
    expect(objs(board['items']).any((j) => j['id'] == 'job-expired'), isFalse, reason: 'expired listings never show');
    expect(objs((await api.get<J>('/jobs', query: {'space': 'team', 'city': 'Mumbai'}))['items']), hasLength(1));
    expect(objs((await api.get<J>('/jobs', query: {'q': 'endodontist'}))['items']).single['id'], 'job-endo-bjh');
    final home = await api.get<J>('/jobs/home');
    expect(home['can_post'], isFalse);
    expect(objs(home['featured']), hasLength(6));
    await expectLater(jobsRepo.apply('job-assoc-smile', ''), says('Dentist roles are for verified dentists.'));
    await expectLater(jobsRepo.apply('job-assist-smile', ''), says('Finish your profile first: Qualifications, CV'));
    await jobsRepo.saveCareer({
      'name': 'Priya Sharma',
      'phone': '+919000000001',
      'email': 'patient@demo.fmd.test',
      'city': 'Bengaluru',
      'qualifications': 'Diploma in Dental Hygiene',
      'cv': {'name': 'priya.pdf'},
    });
    await jobsRepo.apply('job-assist-smile', 'Keen to learn');
    await expectLater(jobsRepo.apply('job-assist-smile', ''), says("You've already applied."));
    final mine = objs((await api.get<J>('/jobs/applications'))['items']).single;
    expect(((mine['job'] as J)['id'], mine['status']), ('job-assist-smile', 'sent'));
    expect(
      (await jobsRepo.toggleSaved('job-assist-smile'), await jobsRepo.toggleSaved('job-assist-smile')),
      (true, false),
    );
    await jobsRepo.report('job-assist-smile', 'fake', '');
    await expectLater(
      jobsRepo.report('job-assist-smile', 'fake', ''),
      says("You've already reported this job. FMD's team is reviewing it."),
    );
    await expectLater(jobsRepo.report('job-desk-bjh', 'other', ''), says("Tell us what's wrong."));
    await expectLater(
      api.get<J>('/jobs/mine'),
      says('Complete your verification first: only verified dentists can post jobs.'),
    );
    await expectLater(
      jobsRepo.post({'title': 'Chairside assistant', 'role': 'assistant'}),
      says('Complete your verification first: only verified dentists can post jobs.'),
    );
    await expectLater(patient.read(apiProvider).get<J>('/jobs/employers/nobody'), says("This employer isn't on FMD"));

    final dentist = await as('9000000002');
    final dJobs = dentist.read(jobsRepoProvider);
    // A dentist's profile starts from the account: city and CV are still missing.
    await expectLater(dJobs.apply('job-assoc-smile', ''), says('Finish your profile first: City, CV'));
    final dc = (await dentist.read(apiProvider).get<J>('/jobs/career'))['profile'] as J;
    expect((dc['qualifications'], dc['registration_no']), ('BDS, MDS', 'KSDC-A-12345'));
    await dJobs.saveCareer({
      ...dc,
      'city': 'Bengaluru',
      'cv': {'name': 'cv.pdf'},
    });
    await dJobs.apply('job-assoc-smile', '');

    final owner = await as('9000000003');
    final oApi = owner.read(apiProvider);
    final listings = objs((await oApi.get<J>('/jobs/mine'))['items']);
    final assoc = listings.firstWhere((j) => j['id'] == 'job-assoc-smile');
    expect((assoc['applicant_count'], assoc['new_count']), (5, 2));
    expect(listings.map((j) => j['id']), isNot(contains('job-assoc-kor')), reason: "only your own clinic's jobs");
    final applicants = objs((await oApi.get<J>('/jobs/job-assoc-smile/applicants'))['items']);
    expect(applicants.every((a) => a['status'] != 'sent'), isTrue, reason: 'opening them marks them seen');
    await owner.read(jobsRepoProvider).setStatus('job-assoc-smile', '${applicants.first['id']}', 'shortlisted');
    await expectLater(patient.read(apiProvider).get<J>('/jobs/job-assoc-smile/applicants'), says('Not your job.'));
    await expectLater(owner.read(jobsRepoProvider).setStatus('job-assoc-kor', 'x', 'seen'), says('Not your job.'));

    // Billing at the desk (any member), reports for owners only.
    final reception = await as('9000000009');
    final before = (await owner.read(apiProvider).get<J>('/clinics/smile-studio/bills'))['today'] as int;
    await reception.read(businessRepoProvider).bill('smile-studio', {
      'patient': 'Walk-in',
      'mode': 'Cash',
      'items': [
        {'what': 'Consultation', 'amount': 500},
      ],
    });
    expect((await owner.read(apiProvider).get<J>('/clinics/smile-studio/bills'))['today'], before + 500);
    await expectLater(reception.read(apiProvider).get<J>('/clinics/smile-studio/reports'), throwsA(isA<ApiError>()));
    final report = await owner.read(apiProvider).get<J>('/clinics/smile-studio/reports');
    expect(objs(report['days']), hasLength(7));

    // Suppliers: a quote request reaches the company, and its reply comes back.
    await owner.read(businessRepoProvider).requestQuote('smile-studio', {
      'company_id': 'demo-company',
      'product_id': 'pr-gloves',
      'quantity': 20,
    });
    final company = await as('9000000010');
    final quotes = objs((await company.read(apiProvider).get<J>('/company'))['quotes']);
    expect((quotes.single['clinic_name'], quotes.single['quantity']), ('Smile Studio Dental', 20));
    await company
        .read(businessRepoProvider)
        .replyQuote(quotes.single['id'] as String, '₹400 a box, delivered tomorrow');
    final back = objs((await owner.read(apiProvider).get<J>('/clinics/smile-studio/suppliers'))['quotes']);
    expect(back.single['status'], 'answered');
    // Only verified dentists list jobs: companies and unverified dentists are told to verify first.
    await expectLater(
      company.read(jobsRepoProvider).post({'title': 'Sales trainee', 'role': 'other'}),
      says('Complete your verification first: only verified dentists can post jobs.'),
    );
    await expectLater(
      owner.read(jobsRepoProvider).post({
        'title': 'Dental nurse',
        'role': 'assistant',
        'city': 'Pune',
        'description': 'Chairside help for a busy clinic on weekdays.',
        'salary_min': '18000',
        'salary_max': '12000',
      }),
      says('Enter the salary range lowest first, or leave it empty.'),
    );
    final ok = await owner.read(jobsRepoProvider).post({
      'title': 'Dental nurse',
      'role': 'assistant',
      'type': 'part_time',
      'city': 'Pune',
      'area': 'Baner',
      'description': 'Chairside help for a busy clinic on weekdays.',
      'requirements': 'Diploma\nKind with patients',
      'salary_min': '15000',
      'salary_max': '20000',
    });
    expect((ok['space'], strs(ok['requirements']).length, (ok['employer'] as J)['id']), ('team', 2, 'smile-studio'));
    expect(
      objs((await patient.read(apiProvider).get<J>('/jobs', query: {'q': 'dental nurse'}))['items']),
      hasLength(1),
    );
    await owner.read(jobsRepoProvider).close('${ok['id']}');
    expect(objs((await patient.read(apiProvider).get<J>('/jobs', query: {'q': 'dental nurse'}))['items']), isEmpty);
    expect((await patient.read(apiProvider).get<J>('/jobs/${ok['id']}'))['state'], 'closed');
    await owner.read(jobsRepoProvider).renew('${ok['id']}');
    expect((await patient.read(apiProvider).get<J>('/jobs/${ok['id']}'))['state'], 'active');
    await expectLater(patient.read(apiProvider).get<J>('/company'), says('This is for dental company accounts.'));

    // Scholar: students with the membership only; the quiz is scored on the server.
    await expectLater(patient.read(apiProvider).get<J>('/scholar'), says('FMD Scholar is for dental students.'));
    final student = await as('9000000005');
    expect(objs((await student.read(apiProvider).get<J>('/scholar'))['topics']), hasLength(5));
    final r = await student.read(businessRepoProvider).submitQuiz('pulpitis', [2, 0, 1, 2, 1]);
    expect((r['score'], r['of']), (5, 5));
  });

  test('profile data: a dentist\'s posts, saved posts and dentists, following, cover', () async {
    final backend = DemoBackend(data, await DemoDb.open(data), latency: Duration.zero);
    final c = await newApp(backend: backend);
    await signIn(c, '9000000001');
    final api = c.read(apiProvider);
    final repo = c.read(exploreRepoProvider);
    final orthoPosts = objs((await api.get<J>('/explore/feed', query: {'by': 'FMD-D-14747285'}))['posts']);
    expect(orthoPosts, isNotEmpty);
    expect(orthoPosts.every((p) => (p['creator'] as J)['book'] == 'FMD-D-14747285'), isTrue);

    // The Me tab stays open in the background: keeping a post elsewhere must reach its count.
    final saved = myPostsProvider('saved');
    addTearDown(c.listen(saved, (_, _) {}).close);
    expect(await c.read(saved.future), isEmpty);
    await repo.keep(orthoPosts.first['id'] as String, true);
    expect(await c.read(saved.future), hasLength(1));
    expect(objs((await api.get<J>('/explore/feed', query: {'tab': 'mine'}))['posts']), isEmpty);

    // The profile follows by the creator id the server gives for that dentist.
    final before = await api.get<J>('/explore/creators/FMD-D-14747285');
    expect(before['following'], isFalse);
    await repo.follow(before['id'] as String);
    final creator = await api.get<J>('/explore/creators/FMD-D-14747285');
    expect((creator['following'], creator['posts']), (true, orthoPosts.length));
    expect(objs(await api.get<List<dynamic>>('/me/following')).map((c) => c['book']), contains('FMD-D-14747285'));

    await repo.saveDentist('FMD-D-14747285');
    expect(objs(await api.get<List<dynamic>>('/me/saved-dentists')).single['public_id'], 'FMD-D-14747285');
    await repo.saveDentist('FMD-D-14747285');
    expect(await api.get<List<dynamic>>('/me/saved-dentists'), isEmpty);
    await expectLater(repo.saveDentist('nobody'), says('Dentist not found'));

    await repo.setCover('data:image/jpeg;base64,AAAA');
    expect(c.read(sessionProvider).value!.raw['cover'], 'data:image/jpeg;base64,AAAA');
    await expectLater(repo.setCover('https://example.com/x.jpg'), says('Choose a picture under 500 KB'));
  });

  test('state persists between launches and sign-out ends the session', () async {
    String? saved;
    Future<DemoBackend> launch() async => DemoBackend(
      data,
      await DemoDb.open(data, read: () async => saved, write: (s) async => saved = s),
      latency: Duration.zero,
    );
    final jar = CookieJar();
    ProviderContainer app(DemoBackend b) => ProviderContainer(
      overrides: [
        apiProvider.overrideWithValue(
          ApiClient(baseUrl: 'https://demo.test/api/v1', jar: jar, userAgent: 'FMD/test', adapter: b),
        ),
      ],
    );
    final first = app(await launch());
    await signIn(first, '9000000001');
    first.dispose();
    final second = app(await launch());
    expect((await second.read(sessionProvider.future))!.fullName, 'Priya Sharma');
    await second.read(sessionProvider.notifier).signOut();
    await second.read(sessionProvider.notifier).reload();
    expect(second.read(sessionProvider).value, isNull);
    second.dispose();
  });

  test('FMD Edge: a request is coordinated, options are chosen, and the choice books a visit', () async {
    edgeStep = Duration.zero;
    addTearDown(() => edgeStep = const Duration(seconds: 8));
    final app = await newApp();
    await signIn(app, '9000000001');
    final repo = app.read(edgeRepoProvider);
    final body = {
      'need': 'implants',
      'area': 'Jayanagar',
      'timing': 'This week',
      'method': 'phone',
      'value': '98765 43210',
      'consent': true,
    };
    await expectLater(repo.create({...body, 'consent': false}), throwsA(isA<ApiError>()));
    await expectLater(repo.create({...body, 'value': '12345'}), throwsA(isA<ApiError>()));
    final made = await repo.create(body);
    expect(made.status, 'new');
    // each read moves the coordinator one step: in touch, arranging, then options
    var r = made;
    for (var i = 0; i < 4 && !r.waitingForYou; i++) {
      r = await app.refresh(edgeProvider(made.ref).future);
    }
    expect(r.waitingForYou, isTrue);
    expect(r.options, hasLength(2));
    expect(r.options.every((o) => o.pending), isTrue);
    await repo.message(made.ref, 'Mornings are best');
    // passing on every option makes the coordinator look again, with different dentists
    for (final o in r.options) {
      await repo.respond(made.ref, o.id, accept: false);
    }
    r = await app.refresh(edgeProvider(made.ref).future);
    for (var i = 0; i < 4 && !r.waitingForYou; i++) {
      r = await app.refresh(edgeProvider(made.ref).future);
    }
    expect(r.options.where((o) => o.pending), hasLength(2));
    final pick = r.options.firstWhere((o) => o.pending);
    await repo.respond(made.ref, pick.id, accept: true);
    r = await app.refresh(edgeProvider(made.ref).future);
    expect(r.status, 'confirmed');
    final visits = await app.refresh(appointmentsProvider.future);
    expect(visits.single.dentistName, pick.dentistName);
    expect(visits.single.status, 'confirmed');
    // a finished request can't be written to
    await expectLater(repo.message(made.ref, 'hello'), throwsA(isA<ApiError>()));
    app.dispose();
  });
}
