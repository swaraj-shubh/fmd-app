// Integration test against a real local backend (main-websie/server), through the app's own client,
// repositories and state. Skipped unless FMD_API_BASE and FMD_API_LOG are set:
//
//   FMD_API_BASE=http://localhost:8000/api/v1 FMD_API_LOG=/path/to/api.log flutter test test/live
//
// The backend must run with APP_ENV=local, KYC_PROVIDER=manual, SMS_PROVIDER=log, EMAIL_PROVIDER=log (codes are read
// from its log) and be seeded with `uv run python -m scripts.seed_search_directory --yes`.
@Tags(['live'])
library;

import 'dart:io';
import 'dart:math';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/core/api/api_client.dart';
import 'package:fmd_app/core/api/api_error.dart';
import 'package:fmd_app/core/models/json.dart';
import 'package:fmd_app/core/reference.dart';
import 'package:fmd_app/core/rules/rules.dart' as rules;
import 'package:fmd_app/core/state.dart';
import 'package:fmd_app/features/account/data/account_repository.dart';
import 'package:fmd_app/features/auth/data/auth_repository.dart';
import 'package:fmd_app/features/clinic/data/clinic_repository.dart';
import 'package:fmd_app/features/dentist_profile/data/dentist_profile_repository.dart';
import 'package:fmd_app/features/find/data/find_repository.dart';
import 'package:fmd_app/features/verification/data/verification_repository.dart';
import 'package:image/image.dart' as img;

String? _setting(String name, String defined) => Platform.environment[name] ?? (defined.isEmpty ? null : defined);
final base = _setting('FMD_API_BASE', const String.fromEnvironment('FMD_API_BASE'));
final logPath = _setting('FMD_API_LOG', const String.fromEnvironment('FMD_API_LOG'));

/// The newest code the API logged for [to] since [from] (a log offset).
Future<String> codeFor(String to, int from) async {
  for (var i = 0; i < 40; i++) {
    final text = File(logPath!).readAsStringSync().substring(from);
    final otp = RegExp('DEV OTP for ${RegExp.escape(to)} \\([a-z_]+\\): (\\d{6})').allMatches(text).lastOrNull;
    final mail = RegExp('DEV email to ${RegExp.escape(to)}:[\\s\\S]*?\\b(\\d{6})\\b').allMatches(text).lastOrNull;
    final m = otp ?? mail;
    if (m != null) return m[1]!;
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  throw StateError('no code logged for $to');
}

/// Sends a code, waiting out the backend's per-IP limit (3 per 30 s) like a user would.
Future<void> sendWithRetry(Future<void> Function() send) async {
  for (var i = 0; ; i++) {
    try {
      return await send();
    } on ApiError catch (e) {
      if (e.status != 429 || i > 3) rethrow;
      await Future<void>.delayed(const Duration(seconds: 31));
    }
  }
}

int logSize() => File(logPath!).lengthSync();

String randomMobile() => '+918${(Random().nextInt(900000000) + 100000000)}';

/// A sharp, certificate-like test image.
File certificate(String name) {
  final im = img.Image(width: 900, height: 640);
  img.fill(im, color: img.ColorRgb8(250, 248, 240));
  for (var y = 40; y < 600; y += 28) {
    img.drawLine(im, x1: 60, y1: y, x2: 840, y2: y, color: img.ColorRgb8(20, 20, 20), thickness: 3);
  }
  final f = File('${Directory.systemTemp.createTempSync('fmd').path}/$name.png')..writeAsBytesSync(img.encodePng(im));
  return f;
}

ProviderContainer newApp() {
  final api = ApiClient(baseUrl: base!, jar: CookieJar(), userAgent: 'FMD/test (Linux; integration)');
  return ProviderContainer(overrides: [apiProvider.overrideWithValue(api)]);
}

Future<String> signUp(ProviderContainer app, {required bool dentist, String password = 'Smile#2026x'}) async {
  final phone = randomMobile();
  final auth = app.read(authRepoProvider);
  final at = logSize();
  await sendWithRetry(() => auth.sendOtp(phone, 'signup'));
  await auth.register(
    fullName: dentist ? 'Asha Test' : 'Ravi Test',
    phone: phone,
    password: password,
    otp: await codeFor(phone, at),
    marketing: false,
    dentist: dentist,
  );
  await app.read(sessionProvider.notifier).reload();
  return phone;
}

void main() {
  final skip = base == null || logPath == null
      ? 'set FMD_API_BASE and FMD_API_LOG to run against a local backend'
      : null;
  final today = DateTime.now().toIso8601String().substring(0, 10);

  test(
    'sign up as a dentist, complete verification and submit',
    skip: skip,
    timeout: const Timeout(Duration(minutes: 4)),
    () async {
      final app = newApp();
      await signUp(app, dentist: true);
      var me = (await app.read(sessionProvider.future))!;
      expect(me.isDentist, isTrue);
      expect(rules.isValidPublicId(me.dentistProfile!.publicId), isTrue);

      final v = app.read(verificationProvider.notifier);
      var s = await app.read(verificationProvider.future);
      if (s.vcase == null) await v.start();

      void sameAsServer() {
        // The ported rules must say what the server says, at every step.
        final st = app.read(verificationProvider).value!;
        final dp = app.read(sessionProvider).value!.dentistProfile!.raw;
        expect(
          [
            for (final r in rules.requirements(dp, st.vcase?.raw, today))
              {'key': r.key, 'label': r.label, 'done': r.done},
          ],
          [
            for (final r in st.requirements) {'key': r.key, 'label': r.label, 'done': r.done},
          ],
        );
        expect(rules.canSubmit(dp, st.vcase?.raw, today), st.canSubmit);
      }

      await app.read(dentistProfileRepoProvider).saveRegistration('KA', 'KA-T${Random().nextInt(9999999)}', 2016);
      s = await app.read(verificationProvider.future);
      sameAsServer();

      await v.updateCase({
        'registration_type': 'permanent',
        'registration_valid_until': null,
        'hpr_id': null,
        'dci_id': null,
        'name_differs': false,
        'name_on_documents': null,
      });
      final reg = certificate('registration');
      await v.upload(kind: 'registration_certificate', path: reg.path, filename: 'registration.png');
      sameAsServer();

      // A year problem the server reports and the client rules predict.
      await expectLater(
        v.addQualification({
          'degree': 'BDS',
          'specialty': null,
          'university': 'Govt Dental College, Bengaluru',
          'year': 2017,
        }),
        throwsA(
          isA<ApiError>().having((e) => e.message, 'message', contains("can't be after the year you registered")),
        ),
      );
      await v.addQualification({
        'degree': 'BDS',
        'specialty': null,
        'university': 'Govt Dental College, Bengaluru ',
        'year': 2011,
      });
      s = app.read(verificationProvider).value!;
      final bds = s.vcase!.qualifications.single;
      expect(bds.university, rules.cleanCollege('Govt Dental College, Bengaluru '));
      sameAsServer();
      expect(s.canSubmit, isFalse);

      await v.upload(
        kind: 'degree_certificate',
        path: certificate('bds').path,
        filename: 'bds.png',
        qualificationId: bds.id,
      );
      sameAsServer();
      expect(app.read(verificationProvider).value!.canSubmit, isFalse);
      // KYC_PROVIDER=manual, as in production: the photo ID is required.
      await expectLater(
        v.upload(kind: 'id_card', path: certificate('id').path, filename: 'id.png'),
        throwsA(isA<ApiError>().having((e) => e.message, 'message', 'Say which photo ID this is.')),
      );
      for (final t in rules.idTypes.keys) {
        await v.upload(kind: 'id_card', path: certificate('id').path, filename: 'id.png', idType: t);
        expect(app.read(verificationProvider).value!.vcase!.doc('id_card')!.idType, t);
      }
      final colleges = app.listen(collegeSearchProvider('dental'), (_, _) {}); // keep it alive through the debounce
      expect(await app.read(collegeSearchProvider('dental').future), isNotEmpty);
      colleges.close();
      s = app.read(verificationProvider).value!;
      sameAsServer();
      expect(s.canSubmit, isTrue, reason: s.requirements.where((r) => !r.done).map((r) => r.label).join(', '));

      await v.submit();
      s = app.read(verificationProvider).value!;
      expect(s.status, 'submitted');
      expect(s.canEdit, isFalse);
      await app.read(sessionProvider.notifier).reload();
      expect(app.read(sessionProvider).value!.dentistProfile!.verificationStatus, 'pending');

      // Editing after submit: the server's own message.
      await expectLater(
        v.addQualification({'degree': 'MDS', 'specialty': 'periodontology', 'university': 'X College', 'year': 2015}),
        throwsA(
          isA<ApiError>().having(
            (e) => e.message,
            'message',
            'Your documents are with our team. You can change them if we ask.',
          ),
        ),
      );

      // The profile hub's sections round-trip, with the server's completeness.
      final repo = app.read(dentistProfileRepoProvider);
      await repo.saveDetails(
        about: 'I have treated families in Bengaluru for over ten years, gently and carefully.',
        languages: ['en', 'kn'],
      );
      await repo.saveItems('treatment', [
        {'code': 'scaling'},
        {'code': 'consultation'},
        {'title': 'Maxillary obturator fixing'},
      ]);
      me = app.read(sessionProvider).value!;
      final dp = me.dentistProfile!;
      expect(dp.treatments.map((t) => t.label), contains('Maxillary obturator fixing'));
      final c = rules.completeness(dp.raw, me.photoUrl != null);
      expect(c.percent, dp.percent);
      expect(c.missing, dp.missing);
      app.dispose();
    },
  );

  test(
    'an account scheduled for deletion is refused everywhere until it is kept',
    skip: skip,
    timeout: const Timeout(Duration(minutes: 4)),
    () async {
      final app = newApp();
      final phone = await signUp(app, dentist: false);
      final api = app.read(apiProvider);
      final at = logSize();
      await sendWithRetry(() => api.post<void>('/me/deletion/code'));
      await api.post<J>('/me/deletion', {'otp': await codeFor(phone, at)});
      final session = app.read(sessionProvider.notifier);
      await session.reload();
      expect(app.read(sessionProvider).value!.deletionScheduledFor, isNotNull);
      final acc = app.read(accountRepoProvider);
      await expectLater(acc.sessions(), throwsA(isA<ApiError>().having((e) => e.status, 'status', 423)));
      await acc.keepAccount();
      await session.reload();
      expect(app.read(sessionProvider).value!.deletionScheduledFor, isNull);
      expect(await acc.sessions(), isNotEmpty);
      app.dispose();
    },
  );

  test('search "bleeding gums" and open a profile', skip: skip, () async {
    final app = newApp();
    final r = await app.read(
      searchProvider((q: 'bleeding gums', specialty: null, treatment: null, language: null, sort: 'relevance', page: 1))
          .future,
    );
    expect(r.total, greaterThan(0));
    expect(r.interpretedAs, isNotEmpty);
    expect(r.searchId, isNotNull);
    final first = r.items.first;
    expect(rules.isValidPublicId(first.publicId), isTrue);
    final d = await app.read(providerDetailProvider((id: first.publicId, sid: r.searchId, pos: 1)).future);
    expect(d.publicId, first.publicId);
    expect(d.name, first.name);

    final typo = await app.read(
      searchProvider((q: 'orthodentist', specialty: null, treatment: null, language: null, sort: 'relevance', page: 1))
          .future,
    );
    expect(typo.correctedQuery, isNotNull);

    final none = await app.read(
      searchProvider((
        q: 'hair transplant',
        specialty: null,
        treatment: null,
        language: null,
        sort: 'relevance',
        page: 1,
      )).future,
    );
    expect(none.total, 0);
    expect(none.relax.map((x) => x.drop), contains('q'));

    final sub = app.listen(suggestProvider('bleeding'), (_, _) {}); // keep it alive through the debounce
    expect((await app.read(suggestProvider('bleeding').future)).map((s) => s.kind), isNotEmpty);
    sub.close();
    app.dispose();
  });

  test(
    'add and verify an email, register a clinic and create an invite',
    skip: skip,
    timeout: const Timeout(Duration(minutes: 4)),
    () async {
      final app = newApp();
      await signUp(app, dentist: false);
      final clinics = app.read(clinicRepoProvider);

      await expectLater(
        clinics.create({'name': 'Smile Test', 'city': 'Bengaluru', 'phone': '+919845012345'}),
        throwsA(
          isA<ApiError>().having(
            (e) => e.message,
            'message',
            'Verify your email before registering a clinic on Clinic OS.',
          ),
        ),
      );

      final email = 'owner${Random().nextInt(999999)}@example.com';
      final acc = app.read(accountRepoProvider);
      var at = logSize();
      await sendWithRetry(() => acc.addEmail(email));
      await acc.verifyEmail(await codeFor(email, at));
      await app.read(sessionProvider.notifier).reload();
      expect(app.read(sessionProvider).value!.emailVerified, isTrue);

      final k = await clinics.create({
        'name': 'Smile Test',
        'city': 'Bengaluru',
        'phone': '+919845012345',
        'email': null,
        'gstin': null,
      });
      await app.read(sessionProvider.notifier).reload();
      final me = app.read(sessionProvider).value!;
      expect(me.workspaces.single.role, 'owner');

      final invite = await clinics.invite(k.id, 'reception${Random().nextInt(999999)}@example.com', 'receptionist');
      expect(invite.url, contains('/invite/'));
      final token = invite.url!.split('/invite/').last;
      final preview = await app.read(apiProvider).get<J>('/invitations/$token');
      expect(preview['clinic_name'], 'Smile Test');
      expect(preview['email_hint'], rules.maskEmail(invite.email));
      expect((await app.read(invitesProvider(k.id).future)).map((i) => i.id), contains(invite.id));

      // The last owner can't be removed: the database keeps one.
      await expectLater(
        clinics.updateMember(k.id, me.id, {'status': 'deactivated'}),
        throwsA(isA<ApiError>().having((e) => e.message, 'message', 'A clinic must keep at least one active owner')),
      );

      // A receptionist accepts and sees the clinic, but can't manage staff (403 from the server).
      final staff = newApp();
      at = logSize();
      await signUp(staff, dentist: false);
      final accepted = await staff.read(apiProvider).post<J>('/invitations/$token/accept');
      expect(accepted['role'], 'receptionist');
      await expectLater(
        staff.read(invitesProvider(k.id).future),
        throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)),
      );
      expect((await staff.read(membershipProvider(k.id).future)).role, 'receptionist');
      app.dispose();
      staff.dispose();
    },
  );

  test(
    'an expired access token refreshes once; a wrong code is never retried',
    skip: skip,
    timeout: const Timeout(Duration(minutes: 4)),
    () async {
      final jar = CookieJar();
      final api = ApiClient(baseUrl: base!, jar: jar, userAgent: 'FMD/test');
      final app = ProviderContainer(overrides: [apiProvider.overrideWithValue(api)]);
      await signUp(app, dentist: false);
      // Drop the access cookie: the next call must refresh (rotating fmd_refresh) and succeed.
      final uri = Uri.parse(base!);
      final kept = (await jar.loadForRequest(uri)).where((c) => c.name == 'fmd_refresh').toList();
      await jar.deleteAll();
      await jar.saveFromResponse(uri, kept.map((c) => c..path = '/').toList());
      await app.read(sessionProvider.notifier).reload();
      expect(app.read(sessionProvider).value, isNotNull);

      final phone = app.read(sessionProvider).value!.phone;
      await app.read(sessionProvider.notifier).signOut();
      expect(app.read(sessionProvider).value, isNull);
      await expectLater(
        app.read(authRepoProvider).loginWithOtp(phone, '000000'),
        throwsA(isA<ApiError>().having((e) => e.status, 'status', anyOf(400, 401))),
      );
      app.dispose();
    },
  );
}
