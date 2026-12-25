part of 'demo_backend.dart';

// Phase 5 (no backend yet, docs/apis-phase5.md): the in-app notification inbox and its preferences.
// Notifications never carry health details: no record titles, no visit reasons, no notes.

/// Categories a person can turn off. `security` is always on.
const _noteKinds = ['appointments', 'records', 'verification', 'clinic', 'security'];

extension DemoNotifications on DemoBackend {
  List<dynamic> get _notes => (_s['notifications'] ??= <dynamic>[]) as List<dynamic>;

  J _prefs(String userId) {
    final all = (_s['preferences'] ??= <String, dynamic>{}) as J;
    return all.putIfAbsent(userId, () => <String, dynamic>{for (final k in _noteKinds) k: true}) as J;
  }

  void _notify(Object? userId, String kind, String title, String body, [String? link]) {
    if (userId is! String || (kind != 'security' && _prefs(userId)[kind] == false)) return;
    _notes.add(<String, dynamic>{
      'id': _id('n'),
      'user_id': userId,
      'kind': kind,
      'title': title,
      'body': body,
      'link': link,
      'at': _now(),
      'read': false,
    });
    final mine = objs(_notes).where((n) => n['user_id'] == userId).toList();
    if (mine.length > 50) _notes.remove(mine.first); // ponytail: keep the newest 50 per person
  }

  /// Active members of [clinic] with one of [roles].
  void _notifyClinic(
    J clinic,
    String kind,
    String title,
    String body,
    String link, {
    List<String> roles = const ['owner', 'receptionist'],
  }) {
    for (final m in objs(clinic['members']).where((m) => m['status'] == 'active' && roles.contains(m['role']))) {
      _notify(m['user_id'], kind, title, '$body · ${clinic['name']}', link);
    }
  }

  /// The demo clinic of an FMD booking hears about the patient's changes.
  void _notifyBooking(J appointment, String title, String body) {
    final clinic = _clinicOfDentist(appointment['public_id'] as String);
    if (clinic != null) _notifyClinic(clinic, 'appointments', title, body, '/clinic/calendar');
  }

  _Res _notificationRoutes(String m, List<String> seg, J b, J me) {
    final mine = objs(_notes).where((n) => n['user_id'] == me['id']).toList();
    if (m == 'GET' && seg.isEmpty) {
      // The real server's shape (schemas/notifications.py).
      return _Res(200, {
        'items': [
          for (final n in mine.reversed)
            {
              for (final k in const ['id', 'kind', 'title', 'body', 'link']) k: n[k],
              'created_at': n['at'],
              'read_at': n['read'] == true ? n['at'] : null,
            },
        ],
        'unread': mine.where((n) => n['read'] != true).length,
      });
    }
    if (m == 'POST' && seg.length == 1 && seg[0] == 'read') {
      final ids = b['ids'] as List?;
      for (final n in mine.where((n) => ids == null || ids.contains(n['id']))) {
        n['read'] = true;
      }
      return _Res(200, mine.where((n) => n['read'] != true).length);
    }
    if (seg.length == 1 && seg[0] == 'preferences') {
      final prefs = _prefs(me['id'] as String);
      if (m == 'PUT') {
        for (final k in _noteKinds.where((k) => k != 'security')) {
          if (b[k] is bool) prefs[k] = b[k];
        }
      }
      return _Res(200, prefs);
    }
    _notFound('Not Found');
  }
}
