// Real phone notifications (the pop-up that floats over any app). There is no push service yet, so this turns each NEW
// item the 20 s poll finds in /me/notifications into a heads-up system notification; tapping it opens its screen.
// ponytail: local only, works while the app process is alive; closed-app delivery needs FCM and a backend that sends it.
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/config.dart';
import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/state.dart';
import 'notifications_repository.dart';

class AlertsHost extends ConsumerStatefulWidget {
  const AlertsHost({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<AlertsHost> createState() => _AlertsHostState();
}

class _AlertsHostState extends ConsumerState<AlertsHost> {
  static final _channel = AndroidNotificationDetails(
    'fmd_alerts',
    'FMD alerts',
    channelDescription: 'Appointments, payments and replies from FMD',
    importance: Importance.max, // max importance + high priority = the floating heads-up banner
    priority: Priority.high,
    icon: 'ic_stat_fmd', // white mascot silhouette in the status bar
    largeIcon: const DrawableResourceAndroidBitmap('ic_notif_large'), // the FMD mascot picture
    color: T.accent,
  );
  final _plugin = FlutterLocalNotificationsPlugin();
  final _seen = <String>{};
  String? _user;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _plugin
        .initialize(
          settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_fmd')),
          onDidReceiveNotificationResponse: (r) {
            final link = r.payload;
            // The links open booking, records and bills, which a production build doesn't have yet: show the list instead.
            if (!Config.full) {
              ref.read(routerProvider).push('/notifications');
            } else if (link != null && link.startsWith('/')) {
              ref.read(routerProvider).go(link);
            }
          },
        )
        .then((_) => _ready = true);
  }

  void _onList(List<AppNotification> list) {
    final user = ref.read(sessionProvider).value?.id;
    if (user != _user) {
      // first list for this sign-in: remember what is already there, ask once to be allowed to notify
      _user = user;
      _seen
        ..clear()
        ..addAll(list.map((n) => n.id));
      if (user != null) {
        _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
      return;
    }
    for (final n in list.reversed) {
      if (n.read || !_seen.add(n.id) || !_ready) continue;
      _plugin.show(
        id: n.id.hashCode & 0x7fffffff,
        title: n.title,
        body: n.body,
        notificationDetails: NotificationDetails(android: _channel),
        payload: n.link,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(notificationsProvider, (_, next) => next.whenData(_onList));
    return widget.child;
  }
}
