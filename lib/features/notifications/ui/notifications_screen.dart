import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/config.dart';
import '../../../app/theme/tokens.dart';
import '../../../shells/gates.dart';
import '../../../core/api/api_error.dart';
import '../../../core/format.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../explore/data/explore_repository.dart';
import '../data/notifications_repository.dart';

const _icons = {
  'appointments': 'cal',
  'records': 'folder',
  'verification': 'shield',
  'clinic': 'users',
  'security': 'lock',
};
const _colors = {
  'appointments': T.accent,
  'records': Color(0xFFE58BD0),
  'verification': T.ok,
  'clinic': T.info,
  'security': T.warning,
};

/// The bell with an unread count, for the top of Home and Clinic Home.
class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(notificationsProvider).value?.where((n) => !n.read).length ?? 0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        RoundIconButton(
          'bell',
          label: unread == 0 ? 'Notifications' : 'Notifications, $unread unread',
          onTap: () => context.push('/notifications'),
        ),
        if (unread > 0)
          Positioned(
            right: -2,
            top: -2,
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minWidth: 18),
                height: 18,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: T.error, borderRadius: BorderRadius.circular(9)),
                alignment: Alignment.center,
                child: Text(
                  unread > 9 ? '9+' : '$unread',
                  style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, AppNotification n) async {
    if (!n.read) {
      try {
        await ref.read(notificationsRepoProvider).markRead(n.id);
      } catch (e) {
        if (context.mounted) toast(context, ApiError.from(e).message);
      }
    }
    // A production build has no booking, records or bill screens for these links yet.
    if (!context.mounted || n.link == null || !Config.full) return;
    // Clinic desk work is in the FMD Clinic OS app.
    if (n.link!.startsWith('/clinic')) return showGetApp(context, SisterApp.clinicOs);
    // The Me tab stays open in the background: an invite or FMD's answer is newer than what it shows.
    if (n.link == '/account') {
      ref
        ..invalidate(collabInvitesProvider)
        ..invalidate(myPostsProvider);
    }
    // Detail screens stack on top; tabs are switched to.
    if (n.link!.startsWith('/record/') || n.link!.startsWith('/edge/')) {
      context.push(n.link!);
    } else {
      context.go(n.link!);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(notificationsProvider);
    final unread = r.value?.any((n) => !n.read) ?? false;
    return PushedPage(
      title: 'Notifications',
      actions: [
        if (Config.full) RoundIconButton('gear', label: 'Notification settings', onTap: () => _settings(context)),
      ],
      children: r.when(
        skipLoadingOnReload: true,
        loading: () => [const SkeletonList(count: 4, height: 80)],
        error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(notificationsProvider))],
        data: (all) {
          Widget group(String title, List<AppNotification> items) => items.isEmpty
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(padding: const EdgeInsets.only(bottom: 8, top: 6), child: Eyebrow(title)),
                    for (final n in items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: CardBox(
                          color: n.read ? T.surface : T.surface2,
                          padding: const EdgeInsets.all(14),
                          onTap: () => _open(context, ref, n),
                          child: MergeSemantics(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: T.tint(_colors[n.kind] ?? T.accent),
                                    borderRadius: BorderRadius.circular(T.radiusSm),
                                  ),
                                  alignment: Alignment.center,
                                  child: FmdIcon(
                                    _icons[n.kind] ?? 'bell',
                                    size: 20,
                                    color: _colors[n.kind] ?? T.accent,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(n.title, style: T.h3),
                                      const Gap(3),
                                      Text(n.body, style: T.bodyMuted),
                                      const Gap(4),
                                      Text(fmtAgo(n.at), style: T.small),
                                    ],
                                  ),
                                ),
                                if (!n.read)
                                  Container(
                                    margin: const EdgeInsets.only(left: 8, top: 6),
                                    width: 9,
                                    height: 9,
                                    decoration: const BoxDecoration(color: T.accent, shape: BoxShape.circle),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );
          return [
            if (unread)
              Align(
                alignment: Alignment.centerRight,
                child: LinkText(
                  'Mark all read',
                  onTap: () async {
                    try {
                      await ref.read(notificationsRepoProvider).markRead();
                    } catch (e) {
                      if (context.mounted) toast(context, ApiError.from(e).message);
                    }
                  },
                ),
              ),
            if (all.isEmpty)
              StateView(
                icon: 'bell',
                title: "You're all caught up",
                body: 'Appointment updates and account alerts appear here.',
              ),
            group('New', all.where((n) => !n.read).toList()),
            group('Earlier', all.where((n) => n.read).toList()),
            const Gap(8),
            Text(
              '${Config.full ? 'Notifications never include health details. ' : ''}They appear here while you use the '
              'app; phone push is not available yet.',
              style: T.small,
            ),
          ];
        },
      ),
    );
  }

  Future<void> _settings(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _Settings(),
  );
}

class _Settings extends ConsumerWidget {
  const _Settings();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(notificationPrefsProvider).value;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('What to tell me about', style: T.cardTitle),
            const Gap(8),
            if (prefs == null)
              const SkeletonList(count: 3, height: 50)
            else ...[
              for (final MapEntry(key: category, value: label) in notificationCategories.entries)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: T.accent,
                  title: Text(label.$1, style: T.h3),
                  subtitle: Text(label.$2, style: T.small),
                  value: prefs[category] != false,
                  onChanged: (on) => ref.read(notificationsRepoProvider).setPreference(category, on),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Security alerts', style: T.h3),
                subtitle: Text('Sign-ins and password changes. Always on.', style: T.small),
                value: true,
                onChanged: null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
