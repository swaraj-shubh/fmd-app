// Widget tests: each form's validation, server error and busy states. Server answers are the real
// bodies recorded from the API (test/fixtures/api-recorded-session.json).
import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart' show FormData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/app/config.dart';
import 'package:fmd_app/app/router.dart';
import 'package:fmd_app/app/theme/tokens.dart';
import 'package:fmd_app/core/api/api_client.dart';
import 'package:fmd_app/core/api/api_error.dart';
import 'package:fmd_app/core/models/me.dart';
import 'package:fmd_app/core/models/providers.dart';
import 'package:fmd_app/core/state.dart';
import 'package:fmd_app/core/widgets/ui.dart';
import 'package:fmd_app/features/account/ui/edit_details_screen.dart';
import 'package:fmd_app/features/account/ui/keep_account_screen.dart';
import 'package:fmd_app/features/account/ui/security_widgets.dart';
import 'package:fmd_app/features/auth/ui/auth_screens.dart';
import 'package:fmd_app/features/auth/ui/code_screen.dart';
import 'package:fmd_app/features/booking/ui/book_screen.dart';
import 'package:fmd_app/features/booking/ui/visit_request_form.dart';
import 'package:fmd_app/features/dentist_profile/ui/my_profile_screen.dart';
import 'package:fmd_app/features/dentist_profile/ui/registration_form.dart';
import 'package:fmd_app/features/explore/ui/explore_widgets.dart';
import 'package:fmd_app/features/explore/ui/together.dart';
import 'package:fmd_app/features/find/ui/dentist_sheet.dart';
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

  /// A signed-in dentist: the recorded account with [profile] on top of a bare verified one.
  Map<String, dynamic> dentist([Map<String, dynamic> profile = const {}]) => {
    ...meJson,
    'dentist_profile': {
      'public_id': 'FMD-D-12345678',
      'council': 'KA',
      'council_name': 'Karnataka State Dental Council',
      'registration_no': 'A-100',
      'registration_year': 2015,
      'verification_status': 'verified',
      ...profile,
    },
  };

  Future<void> myProfile(WidgetTester t, Map<String, dynamic> p) =>
      pump(t, const Scaffold(body: MyProfileScreen()), FakeAdapter({'/auth/me': (_) => (200, dentist(p), {})}));

  testWidgets('My profile: a renewal that is due names the last day, and patients still see the profile', (t) async {
    await myProfile(t, {'renewal_due_by': '2026-12-31'});
    expect(find.textContaining('renewal receipt by 31 Dec 2026'), findsOneWidget);
    expect(find.text('View your public profile →'), findsOneWidget);
  });

  testWidgets('My profile: a lapsed registration says so and hides the public link; a new number waits', (t) async {
    await myProfile(t, {
      'hidden_for_renewal': true,
      'renewal_due_by': '2026-12-01',
      'pending_registration': {'council': 'MH', 'registration_no': 'B-200', 'registration_year': 2016},
    });
    expect(find.textContaining("patients can't see your profile"), findsOneWidget);
    expect(find.text('View your public profile →'), findsNothing);
    expect(find.textContaining('B-200: patients see the number above'), findsOneWidget);
    expect(find.text('Add a degree'), findsOneWidget);
  });

  testWidgets('a verified dentist edits the registration that is waiting for FMD', (t) async {
    final me = Me.fromJson(
      dentist({
        'pending_registration': {'council': 'MH', 'registration_no': 'B-200', 'registration_year': 2016},
      }),
    );
    await pump(
      t,
      Scaffold(
        body: SingleChildScrollView(
          child: RegistrationForm(dp: me.dentistProfile, onSaved: () {}),
        ),
      ),
      FakeAdapter({
        '/reference/dental-councils': (_) => (
          200,
          [
            {'code': 'KA', 'name': 'Karnataka'},
            {'code': 'MH', 'name': 'Maharashtra'},
          ],
          {},
        ),
      }),
    );
    expect(find.textContaining('Patients still see A-100'), findsOneWidget);
    expect(find.text('B-200'), findsOneWidget);
    expect(find.text('2016'), findsOneWidget);
    expect(find.text('Maharashtra'), findsOneWidget);
    expect(find.textContaining('Your profile stays verified'), findsOneWidget);
    expect(find.textContaining('resets verification'), findsNothing);
  });

  testWidgets("verified with no application kept: You're verified, not a blank start", (t) async {
    await pump(
      t,
      const Scaffold(body: VerificationScreen()),
      FakeAdapter({
        '/auth/me': (_) => (200, dentist(), {}),
        '/me/verification': (_) => (200, {'case': null, 'requirements': <Object>[]}, {}),
      }),
    );
    expect(find.text("You're verified"), findsOneWidget);
    expect(find.text('Add a specialty or update documents'), findsOneWidget);
    expect(find.text('Start verification'), findsNothing);
  });

  testWidgets('the simulated identity check passes in the app, without opening a page', (t) async {
    Map<String, dynamic> state(bool done) => {
      'case': {'id': 'c', 'status': 'draft', 'qualifications': <Object>[], 'documents': <Object>[]},
      'requirements': [
        {'key': 'identity', 'label': 'Identity and selfie check', 'done': done},
      ],
      'can_edit': true,
      'identity_test_mode': true,
      'identity_attempts_left': 3,
    };
    final api = await pump(
      t,
      const Scaffold(body: VerificationScreen()),
      FakeAdapter({
        '/auth/me': (_) => (200, dentist({'verification_status': 'unverified'}), {}),
        '/me/verification': (_) => (200, state(false), {}),
        '/me/verification/identity': (_) => (200, {'url': 'http://localhost:3000/dentist-profile/verify?kyc=done'}, {}),
        '/me/verification/identity/refresh': (_) => (200, state(true), {}),
      }),
    );
    await tapText(t, 'Start identity check');
    await t.pumpAndSettle();
    expect(api.calls.last, 'POST /me/verification/identity/refresh');
    expect(find.text('Review and submit'), findsOneWidget); // the step is done, so the last one opens
  });

  test('"Sign out of all devices" that never reached the server is an error, not a sign-out', () async {
    var up = false;
    final api = FakeAdapter({
      '/auth/me': (_) => (200, meJson, {}),
      '/auth/logout-all': (_) => up ? (204, null, {}) : (503, null, {}),
    });
    final c = ProviderContainer(
      overrides: [
        apiProvider.overrideWithValue(
          ApiClient(baseUrl: 'http://api.test/api/v1', jar: CookieJar(), userAgent: 'FMD/test', adapter: api),
        ),
      ],
    );
    addTearDown(c.dispose);
    await c.read(sessionProvider.future);
    await expectLater(c.read(sessionProvider.notifier).signOut(everywhere: true), throwsA(isA<ApiError>()));
    expect(c.read(sessionProvider).value, isNotNull);
    up = true;
    await c.read(sessionProvider.notifier).signOut(everywhere: true);
    expect(c.read(sessionProvider).value, isNull);
  });

  test("search cards show the clinic's fee and whether it is open", () {
    String? line(Map<String, dynamic> clinic) => ProviderCard.fromJson({
      'public_id': 'x',
      'name': 'A',
      'clinic': {'name': 'C', 'city': 'B', ...clinic},
    }).clinicNow;
    expect(line({'open_now': true, 'fee_min': 500, 'fee_max': 1200}), 'Open now · Consultation ₹500 – ₹1,200');
    expect(line({'open_now': false, 'fee_min': 500, 'fee_max': 500}), 'Consultation ₹500');
    expect(line({'open_now': false, 'fee_min': null, 'fee_max': null}), isNull);
  });

  testWidgets('a dentist with no clinic is asked for a rough time, and the request can be withdrawn', (t) async {
    final sent = <Map<String, Object?>>[];
    Map<String, Object?> request(String status) => {
      'id': 'r1',
      'dentist': {'public_id': 'FMD-D-12345678', 'name': 'Asha Test'},
      'status': status,
      'when_label': 'this week',
      'reply': null,
    };
    final api = await pump(
      t,
      const Scaffold(body: SingleChildScrollView(child: VisitRequestForm('FMD-D-12345678'))),
      FakeAdapter({
        '/me/visit-requests': (_) => (200, sent, {}),
        '/providers/FMD-D-12345678/visit-requests': (_) {
          sent.add(request('requested'));
          return (201, sent.single, {});
        },
        '/me/visit-requests/r1/withdraw': (_) {
          sent[0] = request('withdrawn');
          return (200, sent.single, {});
        },
      }),
    );
    await t.pumpAndSettle();
    await tapText(t, 'Send request');
    await t.pumpAndSettle();
    expect(find.text('You asked for a visit this week.'), findsOneWidget);
    await tapText(t, 'Withdraw request');
    await t.pumpAndSettle();
    expect(find.text('Send request'), findsOneWidget);
    expect(api.calls.where((c) => c.startsWith('POST')), hasLength(2));
  });

  testWidgets('with no times to pick, the booking page has no Continue bar', (t) async {
    await pump(
      t,
      const BookScreen('FMD-D-12345678'),
      FakeAdapter({
        '/providers/FMD-D-12345678': (_) => (200, {'public_id': 'FMD-D-12345678', 'name': 'Asha Test'}, {}),
        '/providers/FMD-D-12345678/slots': (_) => (200, {'days': <Object>[]}, {}),
        '/providers/FMD-D-12345678/venues': (_) => (200, <Object>[], {}),
        '/me/visit-requests': (_) => (200, <Object>[], {}),
      }),
    );
    expect(find.text('Book an appointment'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
  });

  // A production build hides what the backend doesn't serve yet. Run with --dart-define-from-file=env/production.json
  // to include this one and the next.
  group('a post', () {
    Map<String, dynamic> post({bool mine = false, String? closed}) => {
      'id': 'p1',
      'creator': {'id': 'c', 'handle': 'asha', 'name': 'Dr Asha', 'line': 'BDS', 'book': null, 'following': false},
      'images': ['asset:data/explore/toothbrush.webp'],
      'label': null,
      'caption': 'Brush twice',
      'tags': <String>[],
      'at': '2026-12-25T10:00:00Z',
      'likes': 0,
      'comment_count': 1,
      'mine': mine,
      if (mine) ...{'status': 'published', 'text': 'Brush twice #care', 'author': 'actor'},
      'photos': [
        {'id': 'm1', 'alt': 'A brush'},
      ],
      'comment_block': closed,
      'reposted_by': 'Smile Clinic',
    };
    Widget card(Map<String, dynamic> p) => Scaffold(body: SingleChildScrollView(child: PostCard(p)));
    FakeAdapter server(List<Object?> sent, {bool mine = false}) {
      var said = [
        {'id': 'k1', 'name': 'Rahul', 'text': 'Thank you', 'mine': true, 'moderate': mine, 'likes': 3},
      ];
      return FakeAdapter({
        '/explore/posts/p1/comments': (o) {
          if (o.method == 'POST') sent.add(o.data);
          return (200, o.method == 'POST' ? null : said, {});
        },
        '/explore/comments/k1/pinned': (o) {
          sent.add(o.data);
          return (204, null, {});
        },
        '/explore/check': (_) => (
          200,
          [
            {'level': 'warn', 'match': 'best', 'message': 'Say what you do, not that you are the best.'},
          ],
          {},
        ),
        '/explore/posts/p1': (o) {
          final form = o.data as FormData;
          sent.add({for (final f in form.fields) f.key: f.value});
          return (200, {'status': 'in_review'}, {});
        },
        '/explore/comments/k1': (_) {
          said = [];
          return (204, null, {});
        },
        '/explore/report-reasons': (_) => (
          200,
          [
            {'code': 'spam', 'label': 'Spam', 'hint': 'Fake content.'},
          ],
          {},
        ),
        '/explore/reports': (o) {
          sent.add(o.data);
          return (204, null, {});
        },
      });
    }

    testWidgets('by someone else can be reported, with a reason', (t) async {
      final sent = <Object?>[];
      await pump(t, card(post()), server(sent), signedIn: true);
      expect(find.text('Reposted by Smile Clinic'), findsOneWidget);
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      expect(find.text('Delete post'), findsNothing);
      await t.tap(find.text('Report'));
      await t.pumpAndSettle();
      await tapText(t, 'Send report');
      await t.pumpAndSettle();
      expect(find.text("Choose what's wrong."), findsOneWidget);
      await tapText(t, 'Spam');
      await tapText(t, 'Send report');
      await t.pumpAndSettle();
      expect(sent, [
        {'post_id': 'p1', 'reason': 'spam', 'message': ''},
      ]);
      expect(find.text('Thanks for telling us'), findsOneWidget);
    });

    testWidgets('of your own can be deleted, not reported', (t) async {
      await pump(t, card(post(mine: true)), server([]), signedIn: true);
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      expect((find.text('Delete post').evaluate().length, find.text('Report').evaluate().length), (1, 0));
    });

    testWidgets('your comment can be deleted, and the count follows', (t) async {
      await pump(t, card(post()), server([]), signedIn: true);
      await tapText(t, 'View 1 comment');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('More about this comment'));
      await t.pumpAndSettle();
      await tapText(t, 'Delete');
      await t.pumpAndSettle();
      await tapText(t, 'Delete');
      await t.pumpAndSettle();
      expect(find.text('No comments yet.'), findsOneWidget);
      expect(find.text('View 1 comment'), findsNothing);
    });

    testWidgets('of your own: comments are answered as its author, and pinned', (t) async {
      final sent = <Object?>[];
      await pump(t, card(post(mine: true)), server(sent, mine: true), signedIn: true);
      await tapText(t, 'View 1 comment');
      await t.pumpAndSettle();
      await tapText(t, 'Reply');
      await t.pump();
      expect(find.text('Replying to Rahul'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'You are welcome');
      await t.tap(find.byTooltip('Post comment'));
      await t.pumpAndSettle();
      expect(find.text('Replying to Rahul'), findsNothing);
      await t.tap(find.byTooltip('More about this comment'));
      await t.pumpAndSettle();
      await tapText(t, 'Pin to the top');
      await t.pumpAndSettle();
      expect(sent, [
        {'text': 'You are welcome', 'parent': 'k1', 'as': 'actor'},
        {'on': true},
      ]);
    });

    testWidgets('of your own can be edited: the words, the descriptions, and a hint while typing', (t) async {
      final sent = <Object?>[];
      await pump(t, card(post(mine: true)), server(sent), signedIn: true);
      expect(find.bySemanticsLabel('A brush'), findsOneWidget);
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      await tapText(t, 'Edit post');
      await t.pumpAndSettle();
      expect(find.byTooltip('Remove photo 1'), findsNothing); // the server keeps a live post's photos
      await t.enterText(find.widgetWithText(TextField, 'Brush twice #care'), 'The best brush');
      await t.pump(const Duration(milliseconds: 600));
      await t.pumpAndSettle();
      expect(find.textContaining('FMD will check this first: "best"'), findsOneWidget);
      await tapText(t, 'Save');
      await t.pumpAndSettle();
      expect(sent, [
        {'caption': 'The best brush', 'photos': '[{"id":"m1","alt":"A brush"}]'},
      ]);
      expect(find.text('Edit post'), findsNothing);
    });

    testWidgets('FMD refused: the tile says so, the note shows, and it is sent again with the tick', (t) async {
      final refused = {...post(mine: true), 'status': 'rejected', 'label': 'Not published', 'reason': 'Say why.'};
      final sent = <Object?>[];
      final other = {...post(mine: true), 'id': 'other', 'status': 'pending', 'label': 'Being checked'};
      await pump(t, Scaffold(body: PostTiles([refused, other])), server(sent), signedIn: true);
      expect(find.text('Not published'), findsOneWidget);
      await t.tap(find.text('Not published'));
      await t.pumpAndSettle();
      expect(find.text("FMD's note: Say why."), findsOneWidget);
      expect(find.byTooltip('Appreciate'), findsNothing); // nobody can see it yet
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      await tapText(t, 'Edit and send again');
      await t.pumpAndSettle();
      await tapText(t, 'Publish');
      await t.pumpAndSettle();
      expect(find.text('Confirm that no patient can be identified.'), findsOneWidget);
      await t.tap(find.byType(Checkbox));
      await tapText(t, 'Publish');
      await t.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(find.byType(BottomSheet), findsNothing); // both sheets close
      await t.tap(find.text('Being checked'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget); // and the next post opens at the first tap
    });

    testWidgets('reposted with a note, as the one you choose; the server\'s refusal shows', (t) async {
      final sent = <Object?>[];
      final api = server(sent);
      api.routes['/explore/posts/p1/repost'] = (o) {
        sent.add(o.data);
        return sent.length == 1 ? (422, err('content_blocked', 'No prices.'), {}) : (204, null, {});
      };
      final shared = {
        ...post(),
        'with': ['Dr Ravi'],
        'reposts': 2,
        'repost_as': [
          {'id': 'me', 'name': 'Dr Priya', 'on': true},
          {'id': 'clinic', 'name': 'Smile Clinic', 'on': false},
        ],
      };
      await pump(t, card(shared), api, signedIn: true);
      expect(find.text('With Dr Ravi'), findsOneWidget);
      expect(find.text('0 appreciations · 2 reposts'), findsOneWidget);
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      await tapText(t, 'Repost');
      await t.pumpAndSettle();
      expect(find.text('Undo repost as Dr Priya'), findsOneWidget);
      await t.enterText(find.byType(TextField), ' Worth a read ');
      await tapText(t, 'Repost as Smile Clinic');
      await t.pumpAndSettle();
      expect(find.text('No prices.'), findsOneWidget);
      await tapText(t, 'Repost as Smile Clinic');
      await t.pumpAndSettle();
      expect(sent.last, {'as': 'clinic', 'on': true, 'note': 'Worth a read'});
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('an invite is read, then accepted; the card goes away', (t) async {
      final sent = <Object?>[];
      final api = server(sent);
      api.routes['/explore/invites'] = (_) => (
        200,
        [
          if (sent.isEmpty)
            {
              'post': post(),
              'as': {'id': 'me', 'name': 'Dr Priya'},
              'by': 'Karthik Iyer',
            },
        ],
        {},
      );
      api.routes['/explore/posts/p1/collab'] = (o) {
        sent.add(o.data);
        return (204, null, {});
      };
      await pump(t, const Scaffold(body: InvitesCard()), api, signedIn: true);
      await tapText(t, '1 invite to a post');
      await t.pumpAndSettle();
      expect(find.text('Karthik Iyer invited Dr Priya'), findsOneWidget);
      expect(find.byType(PostCard), findsOneWidget);
      await tapText(t, 'Accept');
      await t.pumpAndSettle();
      expect(sent, [
        {'as': 'me', 'answer': 'accept'},
      ]);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('1 invite to a post'), findsNothing);
    });

    testWidgets('with comments closed says why, with no box to type in', (t) async {
      await pump(t, card(post(closed: 'Comments are off for this post.')), server([]), signedIn: true);
      await tapText(t, 'View 1 comment');
      await t.pumpAndSettle();
      expect(find.text('Comments are off for this post.'), findsOneWidget);
      expect(t.getSize(find.byType(BottomSheet)).width, t.view.physicalSize.width / t.view.devicePixelRatio);
      expect(find.byType(TextField), findsNothing);
    });
  });

  testWidgets('the dentist preview offers no Book button in production', skip: Config.full, (t) async {
    final card = ProviderCard.fromJson({'public_id': 'FMD-D-12345678', 'name': 'Asha Test'});
    await pump(
      t,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDentistSheet(context, card, profilePath: '/dentists/FMD-D-12345678'),
            child: const Text('open'),
          ),
        ),
      ),
      FakeAdapter({
        '/providers/FMD-D-12345678': (_) => (200, {'public_id': 'FMD-D-12345678', 'name': 'Asha Test'}, {}),
      }),
    );
    await tapText(t, 'open');
    await t.pumpAndSettle();
    expect(find.text('Full profile'), findsOneWidget);
    expect(find.text('Book'), findsNothing);
    expect(find.text('Clinic will confirm a time'), findsNothing);
  });

  testWidgets("a dentist's Clinic tab shows the listed clinic, its address and split hours", skip: Config.full, (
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

  group("with the app's own router", () {
    /// The signed-in app, opened on [path].
    Future<(ProviderContainer, FakeAdapter)> open(WidgetTester t, String path) async {
      t.view.physicalSize = const Size(1080, 6000);
      t.view.devicePixelRatio = 2.6;
      addTearDown(t.view.reset);
      final api = FakeAdapter({
        '/auth/me': (_) => (200, meJson, {}),
        '/me': (_) => (200, {...meJson, 'city': 'Indore'}, {}),
        '/reference/indian-states': (_) => (200, <Object>[], {}),
        '/reference/countries': (_) => (200, <Object>[], {}),
      });
      final client = ApiClient(
        baseUrl: 'http://api.test/api/v1',
        jar: CookieJar(),
        userAgent: 'FMD/test',
        adapter: api,
      );
      final container = ProviderContainer(overrides: [apiProvider.overrideWithValue(client)]);
      addTearDown(container.dispose);
      await t.runAsync(() => container.read(sessionProvider.future));
      final router = container.read(routerProvider)..go('/how');
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(theme: buildTheme(), routerConfig: router),
        ),
      );
      await t.pumpAndSettle();
      router.push(path);
      await t.pumpAndSettle();
      return (container, api);
    }

    testWidgets('saving personal details closes the form (a router refresh must not put it back)', (t) async {
      final (_, api) = await open(t, '/account/edit');
      await tapText(t, 'Save changes');
      await t.pumpAndSettle();
      expect(api.calls, contains('PATCH /me'));
      expect(find.byType(EditDetailsScreen), findsNothing);
    });

    testWidgets('after a password change, Log in opens and says why', (t) async {
      final (container, _) = await open(t, '/account/edit');
      container.read(routerProvider).go('/account/edit'); // not on top of a public page, which would stay
      await t.pumpAndSettle();
      await t.runAsync(() => container.read(sessionProvider.notifier).endedByServer('Password changed.'));
      await t.pumpAndSettle();
      expect(find.text('Password changed.'), findsOneWidget);
    });
  });

  testWidgets('the mobile field leaves room for the number beside the country code', (t) async {
    t.view.physicalSize = const Size(393, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final number = TextEditingController();
    addTearDown(number.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: PhoneField(controller: number, country: 'IN', onCountry: (_) {}),
        ),
      ),
    );
    expect(t.getSize(find.byType(EditableText)).width, greaterThan(180));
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
