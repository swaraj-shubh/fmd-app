import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:fmd_app/core/api/api_client.dart';
import 'package:fmd_app/core/api/api_error.dart';
import 'package:fmd_app/core/reference.dart';
import 'package:fmd_app/core/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_api.dart';

void main() {
  late CookieJar jar;
  setUp(() => jar = CookieJar());

  ApiClient client(FakeAdapter a) =>
      ApiClient(baseUrl: 'http://api.test/api/v1', jar: jar, userAgent: 'FMD/test', adapter: a);

  group('error mapping', () {
    test('app error shows the message as-is', () {
      final e = ApiError.fromResponse(409, err('conflict', 'This GSTIN is already registered'));
      expect((e.message, e.status, e.code), ('This GSTIN is already registered', 409, 'conflict'));
    });
    test('422 shows detail[0].msg without "Value error, "', () {
      final e = ApiError.fromResponse(422, {
        'detail': [
          {
            'loc': ['body'],
            'msg': "Value error, Registration year can't be in the future",
          },
        ],
      });
      expect(e.message, "Registration year can't be in the future");
      expect(e.code, 'validation');
    });
    test('no response = offline', () async {
      final c = client(FakeAdapter({}));
      await expectLater(c.get<void>('/nowhere'), throwsA(isA<ApiError>().having((e) => e.offline, 'offline', isTrue)));
    });
    test('a failed load: two quick tries when offline, none after an answer', () {
      const offline = ApiError(ApiError.offlineMessage, code: 'offline');
      expect([for (var i = 0; i < 4; i++) retryLoad(i, offline)?.inMilliseconds], [400, 800, null, null]);
      expect(retryLoad(0, const ApiError('Not found', status: 404, code: 'not_found')), isNull);
      expect(retryLoad(0, const ApiError(ApiError.serverMessage, status: 500, code: 'server')), isNull);
    });
    test('an answer of the wrong shape is not "offline"', () async {
      final c = client(
        FakeAdapter({
          '/x': (_) => (200, {'items': <Object>[]}, {}),
        }),
      );
      await expectLater(
        c.get<List<dynamic>>('/x'),
        throwsA(isA<ApiError>().having((e) => (e.offline, e.message), 'error', (false, ApiError.serverMessage))),
      );
    });
    test('toString never carries the message', () {
      expect(const ApiError('secret 123456').toString(), isNot(contains('123456')));
    });
  });

  group('refresh', () {
    test('two expired calls share one refresh, then each retries once', () async {
      var refreshed = false;
      final a = FakeAdapter({
        '/auth/me': (o) =>
            refreshed ? (200, {'ok': o.headers['cookie']}, {}) : (401, err('unauthorized', 'Not authenticated'), {}),
        '/auth/refresh': (o) {
          refreshed = true;
          return (
            204,
            null,
            {
              'set-cookie': ['fmd_access=new; Path=/; HttpOnly'],
            },
          );
        },
      });
      final c = client(a);
      await jar.saveFromResponse(Uri.parse('http://api.test/api/v1'), [
        Cookie('fmd_access', 'old')..path = '/',
        Cookie('fmd_refresh', 'r')..path = '/',
      ]);
      final results = await Future.wait([
        c.get<Map<String, dynamic>>('/auth/me'),
        c.get<Map<String, dynamic>>('/auth/me'),
      ]);
      expect(a.calls.where((x) => x == 'POST /auth/refresh').length, 1);
      expect(a.calls.where((x) => x == 'GET /auth/me').length, 4);
      for (final r in results) {
        expect(r['ok'], 'fmd_access=new; fmd_refresh=r'); // the stale access cookie is dropped
      }
    });

    test('any other 401 is never retried and never refreshes', () async {
      final a = FakeAdapter({
        '/auth/login/otp': (o) =>
            (401, err('unauthorized', 'That OTP is wrong or has expired. Request a new one.'), {}),
      });
      await expectLater(
        client(a).post<void>('/auth/login/otp', {'identifier': 'x', 'code': '000000'}),
        throwsA(isA<ApiError>().having((e) => e.message, 'message', contains('OTP is wrong'))),
      );
      expect(a.calls, ['POST /auth/login/otp']);
    });

    test('a failed refresh clears the session once and ends it', () async {
      var ended = 0;
      final a = FakeAdapter({
        '/auth/me': (o) => (401, err('unauthorized', 'Not authenticated'), {}),
        '/auth/refresh': (o) => (401, err('unauthorized', 'Your session has ended. Log in again.'), {}),
      });
      final c = client(a)..onSessionEnded = () => ended++;
      await jar.saveFromResponse(Uri.parse('http://api.test/api/v1'), [Cookie('fmd_refresh', 'r')..path = '/']);
      final f1 = c.get<void>('/auth/me');
      final f2 = c.get<void>('/auth/me');
      for (final f in [f1, f2]) {
        await expectLater(f, throwsA(isA<ApiError>().having((e) => e.sessionEnded, 'ended', isTrue)));
      }
      expect(ended, 1);
      expect(a.calls.where((x) => x == 'POST /auth/refresh').length, 1);
      expect(await jar.loadForRequest(Uri.parse('http://api.test/api/v1')), isEmpty);
    });

    test('signed out (no refresh cookie): no refresh, the 401 comes straight back', () async {
      var ended = 0;
      final a = FakeAdapter({'/auth/me': (o) => (401, err('unauthorized', 'Not authenticated'), {})});
      final c = client(a)..onSessionEnded = () => ended++;
      await expectLater(c.get<void>('/auth/me'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 401)));
      expect(a.calls, ['GET /auth/me']);
      expect(ended, 0);
    });

    test('the retried call is not refreshed again if it 401s a second time', () async {
      final a = FakeAdapter({
        '/auth/me': (o) => (401, err('unauthorized', 'Not authenticated'), {}),
        '/auth/refresh': (o) => (204, null, {}),
      });
      await jar.saveFromResponse(Uri.parse('http://api.test/api/v1'), [Cookie('fmd_refresh', 'r')..path = '/']);
      await expectLater(client(a).get<void>('/auth/me'), throwsA(isA<ApiError>()));
      expect(a.calls, ['GET /auth/me', 'POST /auth/refresh', 'GET /auth/me']);
    });

    test('sends no Origin header and the app User-Agent', () async {
      late RequestOptions seen;
      final a = FakeAdapter({
        '/clinics': (o) {
          seen = o;
          return (201, {}, {});
        },
      });
      await client(a).post<void>('/clinics', {'name': 'x'});
      expect(seen.headers.keys.map((k) => k.toLowerCase()), isNot(contains('origin')));
      expect(seen.headers['user-agent'], 'FMD/test');
    });
  });

  test('college search asks once when typing pauses, not for every letter', () async {
    final a = FakeAdapter({
      '/reference/colleges': (_) => (
        200,
        [
          {'name': 'Government Dental College', 'state': 'Kerala'},
        ],
        {},
      ),
    });
    final app = ProviderContainer(overrides: [apiProvider.overrideWithValue(client(a))]);
    addTearDown(app.dispose);
    for (final typed in ['go', 'gov', 'gove']) {
      final letter = app.listen(collegeSearchProvider(typed), (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 40));
      letter.close();
    }
    app.listen(collegeSearchProvider('gover'), (_, _) {});
    expect(await app.read(collegeSearchProvider('gover').future), ['Government Dental College']);
    expect(a.calls, ['GET /reference/colleges']);
  });
}
