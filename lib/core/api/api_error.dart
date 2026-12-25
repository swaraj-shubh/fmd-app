import 'dart:io' show IOException;

import 'package:dio/dio.dart';

/// The one error type the UI sees. [message] is shown to the user as-is (docs/02-backend.md "Errors").
class ApiError implements Exception {
  const ApiError(this.message, {this.status, this.code});

  final String message;
  final int? status;

  /// The API's `error.code` (`bad_request`, `unauthorized`, `forbidden`, `not_found`, `conflict`,
  /// `too_many_requests`), `validation` for a 422, or `offline` / `server` from the client.
  final String? code;

  bool get offline => code == 'offline';
  bool get notFound => status == 404;
  bool get sessionEnded => code == 'session_ended';

  static const offlineMessage = "You're offline. Check your connection and try again.";
  static const serverMessage = 'Something went wrong on our side. Please try again in a moment.';
  static const sessionEndedMessage = 'Your session has ended. Log in again.';

  static ApiError from(Object e) {
    if (e is ApiError) return e;
    if (e is DioException) {
      if (e.error is ApiError) return e.error! as ApiError;
      final r = e.response;
      if (r == null) {
        // `unknown` without an IO error is an answer we couldn't read (wrong shape, not JSON), not a lost connection.
        return e.type == DioExceptionType.unknown && e.error is! IOException
            ? const ApiError(serverMessage, code: 'server')
            : const ApiError(offlineMessage, code: 'offline');
      }
      return fromResponse(r.statusCode ?? 0, r.data);
    }
    return const ApiError(serverMessage, code: 'server');
  }

  static ApiError fromResponse(int status, Object? data) {
    if (data is Map) {
      final error = data['error'];
      if (error is Map && error['message'] is String) {
        return ApiError(error['message'] as String, status: status, code: error['code'] as String?);
      }
      final detail = data['detail'];
      if (detail is List && detail.isNotEmpty && detail.first is Map) {
        final msg = '${(detail.first as Map)['msg'] ?? ''}';
        return ApiError(msg.replaceFirst('Value error, ', ''), status: status, code: 'validation');
      }
      if (detail is String) return ApiError(detail, status: status);
    }
    if (status >= 500 || status == 0) return ApiError(serverMessage, status: status, code: 'server');
    return ApiError(serverMessage, status: status);
  }

  @override
  String toString() => 'ApiError($status, $code)'; // never the message: it may echo user input
}

/// How failed loads are tried again (ProviderScope.retry). Riverpod's default is ten tries for any error: 40 seconds of
/// "Loading" before "You're offline", and a 404 asked for ten times. A lost connection gets two quick tries; an answer
/// from the server is final.
Duration? retryLoad(int count, Object error) =>
    count < 2 && error is ApiError && error.offline ? Duration(milliseconds: 400 * (count + 1)) : null;
