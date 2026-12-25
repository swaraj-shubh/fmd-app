import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_error.dart';
import '../../../core/models/clinic.dart';
import '../../../core/models/json.dart';
import '../../../core/state.dart';

final accountRepoProvider = Provider((ref) => AccountRepository(ref.watch(apiProvider)));

/// `/me/*`: personal details, photo, address lookups, email, password, two-step, devices.
class AccountRepository {
  AccountRepository(this._api);
  final ApiClient _api;

  /// PATCH /me replaces every personal field: send them all. Returns MeRead.
  Future<J> updateDetails(J details) => _api.patch<J>('/me', details);

  Future<J> uploadPhoto(Uint8List bytes, String filename) =>
      _api.put<J>('/me/photo', FormData.fromMap({'file': MultipartFile.fromBytes(bytes, filename: filename)}));
  Future<J> removePhoto() => _api.delete<J>('/me/photo');

  Future<J> pincode(String pin) => _api.get<J>('/me/address/pincode/$pin');
  Future<J> reverse(double lat, double lng) => _api.get<J>('/me/address/reverse', query: {'lat': lat, 'lng': lng});

  Future<void> changePassword(String current, String next) =>
      _api.post<void>('/me/password', {'current_password': current, 'new_password': next});

  /// Sends a code to [email]. [stepUpCode]: the phone code needed to replace a verified email.
  Future<void> addEmail(String email, {String? stepUpCode}) =>
      _api.post<void>('/me/email', {'email': email, 'otp_code': ?stepUpCode});
  Future<void> verifyEmail(String code) => _api.post<void>('/me/email/verify', {'code': code});
  Future<void> startEmailChange() => _api.post<void>('/me/email/change-start');
  Future<void> startEmailRemoval() => _api.post<void>('/me/email/remove');
  Future<void> removeEmail(String code) => _api.delete<void>('/me/email', {'otp_code': code});

  Future<void> startMfa() => _api.post<void>('/me/mfa/start');
  Future<void> enableMfa(String code) => _api.post<void>('/me/mfa', {'code': code});
  Future<void> disableMfa(String password) => _api.delete<void>('/me/mfa', {'password': password});

  /// "Keep my account": cancels a scheduled deletion.
  Future<void> keepAccount() => _api.delete<void>('/me/deletion');

  Future<List<SessionInfo>> sessions() async =>
      (await _api.get<List<dynamic>>('/me/sessions')).cast<J>().map(SessionInfo.fromJson).toList();
  Future<void> revokeSession(String id) => _api.delete<void>('/me/sessions/$id');
}

final sessionsProvider = FutureProvider.autoDispose<List<SessionInfo>>(
  (ref) => ref.read(accountRepoProvider).sessions(),
);

/// The signed-in user's own photo: served only with the session, so it's fetched through the client.
final ownPhotoProvider = FutureProvider.family<Uint8List?, String>((ref, url) async {
  try {
    final r = await ref
        .read(apiProvider)
        .dio
        .get<List<int>>(url.replaceFirst('/api/v1', ''), options: Options(responseType: ResponseType.bytes));
    return Uint8List.fromList(r.data!);
  } on DioException catch (e) {
    if (e.response?.statusCode == 404) return null;
    throw ApiError.from(e);
  }
});
