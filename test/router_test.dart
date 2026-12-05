import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/app/router.dart';
import 'package:fmd_app/core/models/me.dart';
import 'package:fmd_app/shells/dock.dart';

String? go(String path, {bool restored = true, bool signedIn = false, bool dentist = false, String? invite}) =>
    redirectFor(Uri.parse(path), restored: restored, signedIn: signedIn, isDentist: dentist, pendingInvite: invite);

void main() {
  test('everything waits on the splash while the session restores, then continues', () {
    expect(go('/home', restored: false), '/splash?from=%2Fhome');
    expect(go('/splash', restored: false), isNull);
    expect(go('/splash?from=%2Finvite%2Fabc'), '/invite/abc'); // an app link opened cold
    expect(go('/splash'), '/welcome');
    expect(go('/splash', signedIn: true), '/home');
    expect(go('/splash?from=%2Fverify', signedIn: true), '/home'); // not a dentist
  });

  test('signed out: only public screens', () {
    for (final p in [
      '/welcome',
      '/login',
      '/join',
      '/register',
      '/register/dentist',
      '/forgot',
      '/browse',
      '/how',
      '/dentists/FMD-D-12345678',
      '/invite/t',
    ]) {
      expect(go(p), isNull, reason: p);
    }
    for (final p in ['/home', '/account', '/verify']) {
      expect(go(p), '/welcome', reason: p);
    }
    expect(
      redirectFor(Uri.parse('/account'), restored: true, signedIn: false, isDentist: false, expired: true),
      '/login',
    );
  });

  test('signed in: auth screens go home, or to a pending invite', () {
    expect(go('/login', signedIn: true), '/home');
    expect(go('/register', signedIn: true, invite: 'tok'), '/invite/tok');
    expect(go('/browse', signedIn: true), '/find');
    expect(go('/invite/tok', signedIn: true), isNull);
  });

  test('dentist tabs need a dentist profile', () {
    expect(go('/verify', signedIn: true), '/home');
    expect(go('/profile/about', signedIn: true), '/home');
    expect(go('/verify', signedIn: true, dentist: true), isNull);
  });

  group('bottom bar by role', () {
    Me who([Map<String, dynamic> extra = const {}]) =>
        Me.fromJson({'id': 'u', 'full_name': 'A B', 'phone': '1', 'created_at': '2026-01-01T00:00:00Z', ...extra});
    List<String> bar(Me? m, {bool demo = true}) => [for (final t in dockTabsFor(m, demo: demo)) t.label];
    final dentist = {
      'dentist_profile': {'public_id': 'FMD-D-1', 'verification_status': 'verified'},
    };

    test('patients get FMD AI; dentists, clinic staff and students get Jobs instead', () {
      expect(bar(who()), ['Home', 'Find', 'Explore', 'FMD AI', 'Me']);
      for (final extra in [
        dentist,
        {
          'workspaces': [
            {'clinic_id': 'c', 'clinic_name': 'C', 'role': 'owner'},
          ],
        },
        {'account_kind': 'student'},
      ]) {
        expect(bar(who(extra)), ['Home', 'Find', 'Explore', 'Jobs', 'Me']);
      }
    });

    test('companies get four tabs; the live build has no Explore, Jobs or FMD AI yet', () {
      expect(bar(who({'account_kind': 'company'})), ['Home', 'Explore', 'Jobs', 'Me']);
      expect(bar(who(), demo: false), ['Home', 'Find', 'Me']);
    });
  });
}
