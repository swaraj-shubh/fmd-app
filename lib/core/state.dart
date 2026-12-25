import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api/api_client.dart';
import 'api/api_error.dart';
import 'models/json.dart';
import 'models/me.dart';

/// Overridden in main() with the real client (cookie jar in secure storage).
final apiProvider = Provider<ApiClient>((ref) => throw UnimplementedError('apiProvider'));

/// The signed-in user (GET /auth/me), or null when signed out. Restored on launch.
final sessionProvider = AsyncNotifierProvider<Session, Me?>(Session.new);

/// Home's rising-mascot opening plays once per cold start and once per sign-in, nothing else: true at launch, cleared
/// when Home plays it, and set again whenever the session ends (sign-out or the server ending it).
bool homeIntroDue = true;

class Session extends AsyncNotifier<Me?> {
  /// Set when the server ended the session (refresh refused), so Log in can say why.
  bool expired = false;

  /// A plain message for Log in after we ended the session ourselves (password changed).
  String? notice;

  @override
  Future<Me?> build() async {
    final api = ref.watch(apiProvider);
    api.onSessionEnded = () {
      expired = true;
      homeIntroDue = true;
      state = const AsyncData(null);
    };
    return _load();
  }

  Future<Me?> _load() async {
    try {
      return Me.fromJson(await ref.read(apiProvider).get<J>('/auth/me'));
    } on ApiError catch (e) {
      if (e.status == 401) return null;
      rethrow;
    }
  }

  /// After sign-in or any change the server reports: re-read /auth/me.
  Future<void> reload() async {
    final me = await _load();
    expired = false;
    notice = null;
    state = AsyncData(me);
  }

  /// Use a MeRead the server just returned (PATCH /me, photo).
  void set(J me) => state = AsyncData(Me.fromJson(me));

  /// The server already ended this session (a password change signs out every device, this one
  /// included): drop the cookies and go to Log in with [message], without calling /auth/logout.
  Future<void> endedByServer(String message) async {
    await ref.read(apiProvider).clearSession();
    ref.invalidate(pendingInviteProvider);
    expired = false;
    notice = message;
    homeIntroDue = true;
    state = const AsyncData(null);
  }

  Future<void> signOut({bool everywhere = false}) async {
    final api = ref.read(apiProvider);
    try {
      await api.post<void>(everywhere ? '/auth/logout-all' : '/auth/logout');
    } on ApiError catch (e) {
      // This phone signs out either way, but "all devices" must not look done when the server never did it
      // (401: this session was already over).
      if (everywhere && e.status != 401) rethrow;
    }
    await api.clearSession();
    ref.invalidate(pendingInviteProvider);
    expired = false;
    notice = null;
    homeIntroDue = true;
    state = const AsyncData(null);
  }
}

/// An invite opened while signed out: accepted after sign-in.
final pendingInviteProvider = NotifierProvider<PendingInvite, String?>(PendingInvite.new);

class PendingInvite extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? token) => state = token;
}
