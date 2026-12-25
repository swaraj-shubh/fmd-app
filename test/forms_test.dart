// Widget tests: each form's validation, server error and busy states. Server answers are the real
// bodies recorded from the API (test/fixtures/api-recorded-session.json).
import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/app/config.dart';
import 'package:fmd_app/app/theme/tokens.dart';
import 'package:fmd_app/core/api/api_client.dart';
import 'package:fmd_app/core/api/api_error.dart';
import 'package:fmd_app/core/models/me.dart';
import 'package:fmd_app/core/state.dart';
import 'package:fmd_app/core/widgets/ui.dart';
import 'package:fmd_app/features/account/ui/edit_details_screen.dart';
import 'package:fmd_app/features/account/ui/keep_account_screen.dart';
import 'package:fmd_app/features/account/ui/security_widgets.dart';
import 'package:fmd_app/features/auth/ui/auth_screens.dart';
import 'package:fmd_app/features/auth/ui/code_screen.dart';
import 'package:fmd_app/features/dentist_profile/ui/registration_form.dart';
import 'package:fmd_app/features/find/ui/profile_screen.dart';
import 'package:fmd_app/features/verification/ui/upload_slot.dart';
import 'package:fmd_app/features/verification/ui/verification_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_api.dart';

final truth = jsonDecode(File('test/fixtures/api-recorded-session.json').readAsStringSync()) as Map<String, dynamic>;
Map<String, dynamic> recorded(String k) => truth['errors'][k] as Map<String, dynamic>;
Map<String, dynamic> get meJson => truth['me_after_signup'] as Map<String, dynamic>;

/// Pumps [screen] at `/` with a fake API. Any other route renders `elsewhere: path`.
Future<FakeAdapter> pump(WidgetTester t, Widget screen, FakeAdapter api, {bool signedIn = false}) async {
  t.view.physicalSize = const Size(1080, 6000); // tall: every form fits without scrolling
  t.view.devicePixelRatio = 2.6;
  addTearDown(t.view.reset);
  api.routes.putIfAbsent(
    '/auth/me',
    () =>
        (o) => signedIn ? (200, meJson, {}) : (401, err('unauthorized', 'Not authenticated'), {}),
  );
  final client = ApiClient(baseUrl: 'http://api.test/api/v1', jar: CookieJar(), userAgent: 'FMD/test', adapter: api);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => screen)],
    errorBuilder: (_, s) => Scaffold(body: Text('elsewhere: ${s.uri.path}')),
  );
  final container = ProviderContainer(overrides: [apiProvider.overrideWithValue(client)]);
  addTearDown(container.dispose);
  await t.runAsync(() => container.read(sessionProvider.future)); // the app's splash waits for this too
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
    ),
  );
  await t.pumpAndSettle();
  return api;
}

Future<void> tapText(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text).last);
  await t.tap(find.text(text).last);
  await t.pump();
}

Future<void> typeInto(WidgetTester t, String label, String value) async {
  final field = find.descendant(
    of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
    matching: find.byType(TextField),
  );
  await t.enterText(field.first, value);
}

void main() {
  testWidgets('photo ID (KYC by hand): choose which ID first, then upload', (t) async {
    final state = {
      'case': {'id': 'c', 'status': 'draft', 'qualifications': <Object>[], 'documents': <Object>[]},
      'requirements': [
        {'key': 'identity', 'label': 'A photo ID (our team checks it by hand)', 'done': false},
      ],
      'can_edit': true,
      'can_submit': false,
      'identity_manual': true,
    };
    await pump(
      t,
      const Scaffold(body: VerificationScreen()),
      FakeAdapter({'/auth/me': (_) => (200, meJson, {}), '/me/verification': (_) => (200, state, {})}),
    );
    expect(find.textContaining('Nothing to do here'), findsNothing);
    expect(find.text('Choose which ID it is first.'), findsOneWidget);
    expect(find.text('Upload photo or PDF'), findsNothing);
    await tapText(t, 'Choose…');
    await t.pumpAndSettle();
    await tapText(t, 'PAN card');
    await t.pumpAndSettle();
    expect(find.text('Upload photo or PDF'), findsOneWidget);
    expect(t.widget<UploadSlot>(find.byType(UploadSlot)).idType, 'pan');
  });

  testWidgets('Keep my account cancels the deletion and re-reads the account', (t) async {
    var kept = false;
    final api = await pump(
      t,
      const KeepAccountScreen(),
      FakeAdapter({
        '/auth/me': (_) => (200, {...meJson, 'deletion_scheduled_for': kept ? null : '2027-01-24T10:00:00Z'}, {}),
        '/me/deletion': (_) {
          kept = true;
          return (204, null, {});
        },
      }),
    );
    expect(find.textContaining('24 Jan 2027'), findsOneWidget);
    await tapText(t, 'Keep my account');
    await t.pumpAndSettle();
    expect(api.calls, containsAllInOrder(['DELETE /me/deletion', 'GET /auth/me']));
    expect(find.textContaining('24 Jan 2027'), findsNothing);
  });

  // Config.demo is a build define: run with --dart-define=FMD_DATA=api to include this one.
  testWidgets("a dentist's Clinic tab shows the listed clinic, its address and split hours", skip: Config.demo, (
    t,
  ) async {
    await pump(
      t,
      const PublicProfileScreen('FMD-D-12345678'),
      FakeAdapter({
        '/providers/FMD-D-12345678': (_) => (
          200,
          {
            'public_id': 'FMD-D-12345678',
            'name': 'Asha Test',
            'clinics': [
              {'id': 'c1', 'name': 'Smile Test', 'locality': 'Indiranagar', 'city': 'Bengaluru'},
            ],
          },
          {},
        ),
        '/public/clinics/c1': (_) => (
          200,
          {
            'name': 'Smile Test',
            'address_line1': '12 Main Road',
            'locality': 'Indiranagar',
            'city': 'Bengaluru',
            'postal_code': '560038',
            'hours': [
              {'weekday': 0, 'opens': '09:00:00', 'closes': '13:00:00'},
              {'weekday': 0, 'opens': '17:00:00', 'closes': '20:30:00'},
            ],
          },
          {},
        ),
      }),
    );
    await tapText(t, 'Clinic');
    await t.pumpAndSettle();
    expect(find.text('12 Main Road, Indiranagar, Bengaluru 560038'), findsOneWidget);
    expect(find.text('9:00 AM – 1:00 PM, 5:00 PM – 8:30 PM'), findsOneWidget);
    expect(find.text('Closed'), findsNWidgets(6));
  });

  group('Log in (A2)', () {
    testWidgets('empty and invalid identifiers are caught before any call', (t) async {
      final api = await pump(t, const LoginScreen(), FakeAdapter({}));
      await tapText(t, 'Send OTP');
      await t.pumpAndSettle();
      expect(find.text('Please fill out this field: Mobile Number / Email ID.'), findsOneWidget);
      await typeInto(t, 'Mobile Number / Email ID', '12345');
      await tapText(t, 'Send OTP');
      await t.pumpAndSettle();
      expect(
        find.text('Enter a valid mobile number or email. Outside India? Start with + and your country code.'),
        findsOneWidget,
      );
      await typeInto(t, 'Mobile Number / Email ID', 'a@b');
      await tapText(t, 'Send OTP');
      await t.pumpAndSettle();
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(api.calls.where((c) => c.contains('/auth/otp')), isEmpty);
    });

    testWidgets('shows the busy label, then the API message', (t) async {
      final api = await pump(
        t,
        const LoginScreen(),
        FakeAdapter({'/auth/otp': (o) => (404, recorded('login_unknown_phone'), {})}),
      );
      await typeInto(t, 'Mobile Number / Email ID', '98765 43210');
      await t.tap(find.text('Send OTP'));
      await t.pump();
      expect(find.text('Sending OTP…'), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.text(recorded('login_unknown_phone')['error']['message'] as String), findsOneWidget);
      expect(api.calls.where((c) => c == 'POST /auth/otp').length, 1);
    });

    testWidgets('a wrong password shows the message and is never retried', (t) async {
      final api = await pump(
        t,
        const LoginScreen(),
        FakeAdapter({'/auth/login/password': (o) => (401, recorded('bad_login'), {})}),
      );
      await tapText(t, 'Login with password');
      await t.pumpAndSettle();
      await typeInto(t, 'Mobile Number / Email ID', '9876543210');
      await typeInto(t, 'Password', 'nope');
      await tapText(t, 'Login');
      await t.pumpAndSettle();
      expect(find.text('Incorrect mobile number, email or password'), findsOneWidget);
      expect(api.calls.where((c) => c.contains('/auth/login/password')).length, 1);
      expect(api.calls.where((c) => c.contains('/auth/refresh')), isEmpty);
    });
  });

  group('Register (A3)', () {
    Future<void> fill(WidgetTester t, {String pw = 'Smile#2026', String pw2 = 'Smile#2026'}) async {
      await typeInto(t, 'Full Name', 'Asha Rao');
      await typeInto(t, 'Mobile Number', '98765 43210');
      await typeInto(t, 'Create Password', pw);
      await typeInto(t, 'Confirm Password', pw2);
    }

    testWidgets('needs both boxes, a strong password and a match', (t) async {
      await pump(t, const RegisterScreen(), FakeAdapter({}));
      await fill(t);
      await tapText(t, 'Send OTP');
      await t.pumpAndSettle();
      expect(find.text('Please tick both boxes to confirm your age and accept the terms.'), findsOneWidget);
      await tapText(t, 'I confirm I am 18 years or older');
      await tapText(t, 'By signing up, I agree to the terms of use and privacy policy');
      await fill(t, pw: 'smile', pw2: 'smile');
      await tapText(t, 'Send OTP');
      await t.pumpAndSettle();
      expect(
        find.text('Password needs 8+ characters, an uppercase letter, a number, a special character.'),
        findsOneWidget,
      );
      await fill(t, pw2: 'Smile#2027');
      await tapText(t, 'Send OTP');
      await t.pumpAndSettle();
      expect(find.text("Passwords don't match"), findsOneWidget);
    });

    testWidgets('a taken number shows the server message', (t) async {
      await pump(
        t,
        const RegisterScreen(),
        FakeAdapter({'/auth/otp': (o) => (409, recorded('signup_phone_taken'), {})}),
      );
      await fill(t);
      await tapText(t, 'I confirm I am 18 years or older');
      await tapText(t, 'By signing up, I agree to the terms of use and privacy policy');
      await tapText(t, 'Send OTP');
      await t.pumpAndSettle();
      expect(find.text('An account with this mobile number already exists. Sign in instead.'), findsOneWidget);
    });

    testWidgets('a number from another country: pick it, and the server gets E.164', (t) async {
      String? sent;
      await pump(
        t,
        const RegisterScreen(),
        FakeAdapter({
          '/auth/otp': (o) {
            sent = (o.data as Map)['identifier'] as String;
            return (204, null, {});
          },
        }),
      );
      await typeInto(t, 'Full Name', 'Asha Rao');
      await typeInto(t, 'Create Password', 'Smile#2026');
      await typeInto(t, 'Confirm Password', 'Smile#2026');
      await t.tap(find.text('IN +91'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'kingdom');
      await t.pumpAndSettle();
      await t.tap(find.text('United Kingdom'));
      await t.pumpAndSettle();
      expect(find.text('GB +44'), findsOneWidget);
      await typeInto(t, 'Mobile Number', '7400 123456');
      await tapText(t, 'I confirm I am 18 years or older');
      await tapText(t, 'By signing up, I agree to the terms of use and privacy policy');
      await tapText(t, 'Send OTP');
      await t.pumpAndSettle();
      expect(sent, '+447400123456');
    });

    testWidgets('a number that is wrong for the picked country is caught before any call', (t) async {
      final api = await pump(t, const RegisterScreen(), FakeAdapter({}));
      await typeInto(t, 'Full Name', 'Asha Rao');
      await typeInto(t, 'Mobile Number', '55512 34567');
      await typeInto(t, 'Create Password', 'Smile#2026');
      await typeInto(t, 'Confirm Password', 'Smile#2026');
      await tapText(t, 'I confirm I am 18 years or older');
      await tapText(t, 'By signing up, I agree to the terms of use and privacy policy');
      await tapText(t, 'Send OTP');
      await t.pumpAndSettle();
      expect(
        find.text('Enter a valid 10-digit mobile number, e.g. 98765 43210, or pick your country.'),
        findsOneWidget,
      );
      expect(api.calls.where((c) => c.contains('/auth/otp')), isEmpty);
    });

    testWidgets('the live checklist ticks as you type', (t) async {
      final semantics = t.ensureSemantics();
      await pump(t, const RegisterScreen(), FakeAdapter({}));
      await typeInto(t, 'Create Password', 'abc');
      await t.pump();
      expect(find.bySemanticsLabel('a lowercase letter, done'), findsOneWidget);
      expect(find.bySemanticsLabel('a number, not yet'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('Change password', () {
    testWidgets('the server ends every session, this one too: back to Log in with a message', (t) async {
      final api = await pump(
        t,
        const ChangePasswordScreen(),
        FakeAdapter({'/me/password': (o) => (204, null, {})}),
        signedIn: true,
      );
      await typeInto(t, 'Current password', 'Smile#2026');
      await typeInto(t, 'New password', 'Smile#2027');
      await typeInto(t, 'Confirm new password', 'Smile#2027');
      await tapText(t, 'Save password');
      await t.pumpAndSettle();
      final container = ProviderScope.containerOf(t.element(find.byType(ChangePasswordScreen)));
      expect(api.calls, contains('POST /me/password'));
      expect(api.calls.where((c) => c.contains('/auth/logout')), isEmpty); // already ended: no call
      expect(container.read(sessionProvider).value, isNull);
      expect(container.read(sessionProvider.notifier).notice, 'Password changed. Log in with your new password.');
    });
  });

  group('Code screen (A5)', () {
    testWidgets('6 digits, the server message, and the resend timer', (t) async {
      await pump(
        t,
        Builder(
          builder: (c) {
            return CodeScreen(
              title: 'Enter OTP to log in',
              sentTo: '+919876543210',
              button: 'Login',
              onResend: () async {},
              onSubmit: (code) async => throw ApiError.fromResponse(400, recorded('wrong_otp')),
            );
          },
        ),
        FakeAdapter({}),
      );
      expect(find.text('Resend OTP in 30s'), findsOneWidget);
      await tapText(t, 'Login');
      await t.pumpAndSettle();
      expect(find.text('Enter the 6-digit OTP.'), findsOneWidget);
      await t.enterText(find.byType(TextField), '123456');
      await tapText(t, 'Login');
      await t.pumpAndSettle();
      expect(find.text('That OTP is wrong or has expired. Request a new one.'), findsOneWidget);
      await t.pump(const Duration(seconds: 31));
      expect(find.text('Resend OTP'), findsOneWidget);
    });
  });

  group('Registration form (B8)', () {
    testWidgets('council first, then the year rules, then the server', (t) async {
      final api = FakeAdapter({
        '/reference/dental-councils': (o) => (
          200,
          [
            {'code': 'KA', 'name': 'Karnataka State Dental Council'},
          ],
          {},
        ),
        '/me/dentist-profile': (o) => (422, recorded('registration_future_year'), {}),
      });
      await pump(
        t,
        Scaffold(
          body: ListView(children: [RegistrationForm(dp: null, onSaved: () {})]),
        ),
        api,
        signedIn: true,
      );
      await tapText(t, 'Save and continue');
      await t.pumpAndSettle();
      expect(find.text('Please select an item in the list: State Dental Council.'), findsOneWidget);
      await t.tap(find.text("Choose the council you're registered with"));
      await t.pumpAndSettle();
      await t.tap(find.text('Karnataka State Dental Council').last);
      await t.pumpAndSettle();
      await typeInto(t, 'Registration number', 'A-12345');
      await typeInto(t, 'Year of registration', '${DateTime.now().year + 1}');
      await tapText(t, 'Save and continue');
      await t.pumpAndSettle();
      expect(find.text("Registration year can't be in the future"), findsOneWidget);
      expect(api.calls.where((c) => c.contains('PUT')), isEmpty);
    });
  });

  group('Personal details (B6)', () {
    testWidgets('an incomplete address and a half emergency contact are caught', (t) async {
      final api = await pump(
        t,
        const EditDetailsScreen(),
        FakeAdapter({
          '/reference/indian-states': (o) => (
            200,
            [
              {'code': 'KA', 'name': 'Karnataka'},
            ],
            {},
          ),
          '/reference/countries': (o) => (200, ['IN'], {}),
        }),
        signedIn: true,
      );
      await typeInto(t, 'Town / city', 'Bengaluru');
      await tapText(t, 'Save changes');
      await t.pumpAndSettle();
      expect(find.text('Add the flat / house, state, PIN code to complete your address, or clear it.'), findsOneWidget);
      await typeInto(t, 'Town / city', '');
      await typeInto(t, 'Name (optional)', 'Ravi');
      await tapText(t, 'Save changes');
      await t.pumpAndSettle();
      expect(
        find.text('Add both a name and a mobile number for your emergency contact, or leave both empty.'),
        findsOneWidget,
      );
      expect(api.calls.where((c) => c.startsWith('PATCH')), isEmpty);
    });
  });

  testWidgets("a busy button can't be pressed twice", (t) async {
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Btn(
            'Save',
            busyLabel: 'Saving…',
            onPressed: () async {
              calls++;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            },
          ),
        ),
      ),
    );
    await t.tap(find.text('Save'));
    await t.pump();
    expect(find.text('Saving…'), findsOneWidget);
    await t.tap(find.text('Saving…'));
    await t.pump(const Duration(milliseconds: 200));
    expect(calls, 1);
    expect(find.text('Save'), findsOneWidget);
  });

  test('the recorded MeRead parses', () {
    final me = Me.fromJson(meJson);
    expect(me.phone, startsWith('+91'));
  });
}
