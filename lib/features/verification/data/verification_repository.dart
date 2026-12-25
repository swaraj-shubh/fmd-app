import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/json.dart';
import '../../../core/models/verification.dart';
import '../../../core/state.dart';

/// `/me/verification`: every call answers with the whole state, which replaces ours.
final verificationProvider = AsyncNotifierProvider<VerificationNotifier, VerificationState>(VerificationNotifier.new);

class VerificationNotifier extends AsyncNotifier<VerificationState> {
  @override
  Future<VerificationState> build() async {
    // Re-read when the account changes (sign-in, registration saved).
    ref.watch(sessionProvider.select((s) => s.value?.id));
    return VerificationState.fromJson(await ref.read(apiProvider).get<J>('/me/verification'));
  }

  Future<VerificationState> _set(Future<J> call) async {
    final s = VerificationState.fromJson(await call);
    state = AsyncData(s);
    return s;
  }

  /// Start, or open a new application after a decision.
  Future<void> start() => _set(ref.read(apiProvider).post<J>('/me/verification'));

  Future<void> updateCase(J body) => _set(ref.read(apiProvider).patch<J>('/me/verification', body));

  Future<void> addQualification(J body) => _set(ref.read(apiProvider).post<J>('/me/verification/qualifications', body));

  Future<void> updateQualification(String id, J body) =>
      _set(ref.read(apiProvider).patch<J>('/me/verification/qualifications/$id', body));

  Future<void> removeQualification(String id) =>
      _set(ref.read(apiProvider).delete<J>('/me/verification/qualifications/$id'));

  Future<void> upload({
    required String kind,
    required String path,
    required String filename,
    String? qualificationId,
    String? idType,
  }) => _set(
    ref
        .read(apiProvider)
        .post<J>(
          '/me/verification/documents',
          FormData.fromMap({
            'kind': kind,
            'qualification_id': ?qualificationId,
            'id_type': ?idType,
            'file': MultipartFile.fromFileSync(path, filename: filename),
          }),
        ),
  );

  Future<void> removeDocument(String id) => _set(ref.read(apiProvider).delete<J>('/me/verification/documents/$id'));

  /// Only when an automatic identity provider is on (never in production: KYC_PROVIDER=manual).
  Future<String> startIdentity() async =>
      (await ref.read(apiProvider).post<J>('/me/verification/identity'))['url'] as String;
  Future<void> refreshIdentity() => _set(ref.read(apiProvider).post<J>('/me/verification/identity/refresh'));

  Future<void> submit() => _set(ref.read(apiProvider).post<J>('/me/verification/submit', {'consent': true}));
}
