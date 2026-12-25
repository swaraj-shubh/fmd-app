// In-app notifications (server/app/schemas/notifications.py). There is no push, and the preferences exist only in the
// demo (docs/apis-phase5.md).
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/json.dart';
import '../../../core/state.dart';

class AppNotification {
  AppNotification.fromJson(J j)
    : id = j['id'] as String,
      kind = j['kind'] as String,
      title = j['title'] as String,
      body = j['body'] as String,
      link = appLink(j['link'] as String?),
      at = DateTime.parse(j['created_at'] as String),
      read = j['read_at'] != null;
  final String id, kind, title, body;
  final String? link;
  final DateTime at;
  final bool read;
}

/// The website's links as this app's pages: records, prescriptions and tests are under Records, a bill is on its visit,
/// comments on a post are in Explore, FMD's answer about your own post is on your profile.
String? appLink(String? link) => switch (link?.split('/').elementAtOrNull(1)) {
  'records' || 'rx' => '/records',
  'bill' => '/appointments',
  'p' => '/explore',
  'studio' => '/account',
  _ => link,
};

const notificationCategories = {
  'appointments': ('Appointments', 'Requests, confirmations and changes'),
  'records': ('Health records', 'When records are shared or opened'),
  'verification': ('Verification', 'Updates on your dentist verification'),
  'clinic': ('Clinic team', 'Invites and staff changes'),
};

/// Newest first. Checked again every 20 seconds while something shows it.
final notificationsProvider = FutureProvider.autoDispose<List<AppNotification>>((ref) async {
  // An account waiting to be deleted is refused everything but "Keep my account" (423), so don't ask for it.
  final (user, locked) = ref.watch(sessionProvider.select((s) => (s.value?.id, s.value?.deletionScheduledFor != null)));
  if (user == null || locked) return const [];
  // ponytail: polling, because there is no push yet; replace with FCM/APNs messages.
  final timer = Timer(const Duration(seconds: 20), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return objs((await ref.read(apiProvider).get<J>('/me/notifications'))['items'])
      .map(AppNotification.fromJson)
      .toList();
});

final notificationPrefsProvider = FutureProvider.autoDispose<J>(
  (ref) => ref.read(apiProvider).get<J>('/me/notifications/preferences'),
);

final notificationsRepoProvider = Provider((ref) => NotificationsRepository(ref));

class NotificationsRepository {
  NotificationsRepository(this._ref);
  final Ref _ref;

  /// One, or all when [id] is null.
  Future<void> markRead([String? id]) async {
    await _ref.read(apiProvider).post<void>('/me/notifications/read', {
      if (id != null) 'ids': [id],
    });
    _ref.invalidate(notificationsProvider);
  }

  Future<void> setPreference(String category, bool on) async {
    await _ref.read(apiProvider).put<J>('/me/notifications/preferences', {category: on});
    _ref.invalidate(notificationPrefsProvider);
  }
}
