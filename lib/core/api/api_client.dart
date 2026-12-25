import 'dart:async';
import 'dart:convert';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import 'api_error.dart';

/// The one HTTP client. Cookies (`fmd_access`, `fmd_refresh`) live in [jar]; an `Origin` header is sent
/// only when [origin] is set (Config.origin, test builds against a backend that allows it). Request and response bodies are never logged.
class ApiClient {
  ApiClient({
    required String baseUrl,
    required this.jar,
    required String userAgent,
    String? gateUser,
    String? gatePassword,
    String? origin,
    HttpClientAdapter? adapter,
  }) : dio = Dio(
         BaseOptions(
           baseUrl: baseUrl,
           connectTimeout: const Duration(seconds: 15),
           receiveTimeout: const Duration(seconds: 30),
           headers: {
             'user-agent': userAgent,
             'accept': 'application/json',
             if (origin != null && origin.isNotEmpty) 'origin': origin,
             if (gateUser != null && gateUser.isNotEmpty)
               'authorization': 'Basic ${base64Encode(utf8.encode('$gateUser:$gatePassword'))}',
           },
         ),
       ) {
    if (adapter != null) dio.httpClientAdapter = adapter;
    dio.interceptors
      ..add(CookieManager(jar))
      ..add(_AuthInterceptor(this));
  }

  final Dio dio;
  final CookieJar jar;

  /// Called once when a refresh fails: the session is gone (cookies already cleared).
  void Function()? onSessionEnded;

  Future<void>? _refreshing;

  /// One refresh at a time: a second refresh with an old token after 30 s is treated as theft and
  /// kills the session (docs/02-backend.md Blocker 3), so every caller awaits the same future.
  Future<void> refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<void> _doRefresh() async {
    try {
      await dio.post<void>('/auth/refresh', options: Options(extra: {_noRefresh: true}));
    } on DioException catch (e) {
      // Only a 401 means the session is over. Offline or a 5xx keeps the cookies for next time.
      if (e.response?.statusCode == 401) {
        await jar.deleteAll();
        onSessionEnded?.call();
        throw const ApiError(ApiError.sessionEndedMessage, status: 401, code: 'session_ended');
      }
      throw ApiError.from(e);
    }
  }

  Future<void> clearSession() => jar.deleteAll();

  Future<bool> _hasRefresh() async =>
      (await jar.loadForRequest(Uri.parse(dio.options.baseUrl))).any((c) => c.name == 'fmd_refresh');

  Future<T> get<T>(String path, {Map<String, dynamic>? query}) =>
      _wrap(() => dio.get<T>(path, queryParameters: _clean(query)));
  Future<T> post<T>(String path, [Object? body]) => _wrap(() => dio.post<T>(path, data: body));
  Future<T> put<T>(String path, [Object? body]) => _wrap(() => dio.put<T>(path, data: body));
  Future<T> patch<T>(String path, [Object? body]) => _wrap(() => dio.patch<T>(path, data: body));
  Future<T> delete<T>(String path, [Object? body]) => _wrap(() => dio.delete<T>(path, data: body));

  static Map<String, dynamic>? _clean(Map<String, dynamic>? q) =>
      q == null ? null : (Map.of(q)..removeWhere((_, v) => v == null || v == ''));

  Future<T> _wrap<T>(Future<Response<T>> Function() call) async {
    try {
      return (await call()).data as T;
    } catch (e) {
      throw ApiError.from(e);
    }
  }
}

const _noRefresh = 'fmd_no_refresh';
const _retried = 'fmd_retried';

class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this.client);
  final ApiClient client;

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final o = err.requestOptions;
    final r = err.response;
    // Only "Not authenticated" means an expired access token. Any other 401 (wrong code, wrong
    // password) is a real answer: retrying would burn the user's code attempts.
    final expired = r?.statusCode == 401 && _message(r!.data) == 'Not authenticated';
    if (!expired || o.extra[_noRefresh] == true || o.extra[_retried] == true || !await client._hasRefresh()) {
      return handler.next(err); // signed out, not expired: nothing to refresh
    }
    try {
      await client.refresh();
    } catch (e) {
      return handler.next(DioException(requestOptions: o, response: r, error: ApiError.from(e)));
    }
    try {
      final retry = o.copyWith(
        data: o.data is FormData ? (o.data as FormData).clone() : o.data,
        extra: {...o.extra, _retried: true},
        headers: {...o.headers}..remove('cookie'), // CookieManager adds the fresh ones
      );
      handler.resolve(await client.dio.fetch(retry));
    } on DioException catch (e) {
      handler.next(e);
    }
  }

  static String? _message(Object? data) =>
      data is Map && data['error'] is Map ? (data['error'] as Map)['message'] as String? : null;
}
