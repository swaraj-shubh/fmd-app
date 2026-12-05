import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/app/router.dart';

String? go(
  String path, {
  bool restored = true,
  bool signedIn = false,
  bool dentist = false,
  String? invite,
  String? clinic,
}) => redirectFor(
  Uri.parse(path),
  restored: restored,
  signedIn: signedIn,
  isDentist: dentist,
  pendingInvite: invite,
  clinic: clinic,
);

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
    for (final p in ['/home', '/account', '/verify', '/clinic', '/clinic/home']) {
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

  test('Clinic OS tabs need a chosen workspace', () {
    expect(go('/clinic/home', signedIn: true), '/clinic');
    expect(go('/clinic/staff', signedIn: true, clinic: 'c1'), isNull);
    expect(go('/clinic/register', signedIn: true), isNull);
  });
}
