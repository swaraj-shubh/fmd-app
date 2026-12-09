import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/config.dart';
import '../../app/theme/tokens.dart';
import '../../core/format.dart';
import '../../core/models/me.dart';
import '../../core/state.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import '../../shells/gates.dart';
import '../booking/data/booking_repository.dart';
import '../booking/ui/status_colors.dart';
import '../explore/data/explore_repository.dart';
import 'habits.dart';
import 'home_hero.dart';
import '../notifications/ui/notifications_screen.dart';
import '../verification/data/verification_repository.dart';
import '../verification/ui/verification_banner.dart';

const _statusHint = {
  'unverified': 'Submit your registration to get verified.',
  'pending': 'We are checking your documents. This usually takes 2 working days.',
  'verified': 'Your registration is verified.',
  'rejected': "We couldn't confirm your details. See why and resubmit.",
};

/// Home: a greeting, one card for what matters most to you, then big, plain shortcuts. Clinic OS and Scholar have no
/// content here: they open "get the app". Posting and listing jobs are for verified dentists (a lock says so).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).value;
    if (me == null) return const SizedBox.shrink();
    final dp = me.dentistProfile;
    final patient = !me.isDentist && !me.hasClinic && !me.isStudent && !me.isCompany;
    final tiles = _tiles(context, me);
    return TabPage(
      onRefresh: () async {
        await ref.read(sessionProvider.notifier).reload();
        if (dp != null) ref.invalidate(verificationProvider);
        ref.invalidate(appointmentsProvider);
      },
      children: [
        if (Config.demo)
          const Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [_ChatButton(), SizedBox(width: 8), NotificationBell()],
          ),
        if (Config.demo) ...[
          Semantics(
            header: true,
            label: '${greetingFor(DateTime.now())}, ${me.firstName}',
            child: MascotHero(name: me.firstName),
          ),
          const Gap(8),
          Reveal(index: 2, child: _AskChips(ref)),
          const Gap(18),
        ] else ...[
          const Gap(8),
          Semantics(header: true, child: Text('Hello, ${me.firstName} 👋', style: T.title)),
          const Gap(6),
          Text(_subtitle(me, patient), style: T.bodyMuted.copyWith(fontSize: 15)),
          const Gap(18),
        ],
        const VerificationBanner(),
        Reveal(
          index: 3,
          child: patient
              ? _NextVisit(onFind: () => context.go('/find'))
              : (_mainCard(context, me) ?? const SizedBox.shrink()),
        ),
        if (Config.demo) ...[const Gap(14), const Reveal(index: 4, child: HabitsCard())],
        const Gap(22),
        Text('What would you like to do?', style: T.cardTitle.copyWith(fontSize: 16)),
        const Gap(12),
        LayoutBuilder(
          builder: (context, c) {
            final w = (c.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final (i, t) in tiles.indexed)
                  SizedBox(
                    width: w,
                    child: Reveal(index: i % 6, scale: 0.94, child: t),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  String _subtitle(Me me, bool patient) {
    if (patient) return 'Find a dentist, book a visit, ask a question.';
    if (me.isCompany) return 'Your company page, jobs and quotes.';
    if (me.isStudent) return 'Learn, find work and ask FMD AI.';
    if (me.isDentist) return 'Your profile, posts and jobs in one place.';
    return 'Your clinic desk is in the FMD Clinic OS app.';
  }

  /// The one card for your role: your dentist profile, your clinic desk, your study app or your company page.
  Widget? _mainCard(BuildContext context, Me me) {
    final dp = me.dentistProfile;
    if (dp != null) {
      return _Main(
        icon: 'smile',
        title: 'Your dentist profile',
        badge: statusBadge(dp.verificationStatus),
        body: dp.verified
            ? '${dp.percent}% complete. ${dp.percent >= 100 ? 'Looking good.' : 'A fuller profile gets more visits.'}'
            : _statusHint[dp.verificationStatus] ?? '',
        action: dp.verified ? 'My profile' : (dp.verificationStatus == 'pending' ? 'View verification' : 'Verify now'),
        onTap: () => context.go(dp.verified ? '/profile' : '/verify'),
      );
    }
    if (me.isStudent) {
      return _Main(
        icon: 'graduation',
        title: 'FMD Scholar',
        body: 'Notes, flashcards and quizzes, in their own app.',
        action: 'Get FMD Scholar',
        onTap: () => showGetApp(context, SisterApp.scholar),
      );
    }
    if (me.isCompany && Config.demo) {
      final name = (me.raw['company'] as Map?)?['name'] as String? ?? 'Your company';
      return _Main(
        icon: 'brief',
        title: name,
        body: 'Your products, quote requests and company page.',
        action: 'Open company page',
        onTap: () => context.push('/company'),
      );
    }
    if (me.hasClinic) {
      return _Main(
        icon: 'building',
        title: 'FMD Clinic OS',
        body: 'Your calendar, patients and tasks are in their own app.',
        action: 'Get FMD Clinic OS',
        onTap: () => showGetApp(context, SisterApp.clinicOs),
      );
    }
    return null;
  }

  List<Widget> _tiles(BuildContext context, Me me) {
    final dentist = me.isDentist;
    final patient = !dentist && !me.hasClinic && !me.isStudent && !me.isCompany;
    Widget t(String icon, String label, VoidCallback onTap, {bool locked = false}) =>
        _Tile(icon: icon, label: label, onTap: onTap, locked: locked);
    final find = t('search', 'Find a dentist', () => context.go('/find'));
    if (!Config.demo) return [find]; // the live backend has no more yet
    final ai = t('spark', 'Ask FMD AI', () => context.go('/assistant'));
    final explore = t('compass', 'Explore', () => context.go('/explore'));
    final jobs = t('brief', 'Jobs', () => context.go('/jobs'));
    final membership = t('wallet', 'Membership', () => context.push('/membership'));
    final clinicOs = t('building', 'FMD Clinic OS', () => showGetApp(context, SisterApp.clinicOs));
    final visits = t('cal', 'Appointments', () => context.go('/appointments'));
    final edge = t('users', 'FMD Edge', () => context.push('/edge'));
    if (patient) return [find, ai, t('folder', 'My records', () => context.go('/records')), visits, edge, explore];
    if (dentist) {
      final ok = me.canManage;
      return [
        visits,
        t('edit', 'Share a post', () {
          if (requireVerified(context, me, 'post on Explore')) context.go('/explore');
        }, locked: !ok),
        t('plus', 'Post a job', () {
          if (requireVerified(context, me, 'post jobs')) context.push('/jobs/new');
        }, locked: !ok),
        find,
        ai,
        jobs,
        clinicOs,
        membership,
      ];
    }
    if (me.isStudent) return [find, ai, edge, jobs, explore, membership];
    if (me.isCompany) return [jobs, explore, ai, find, membership];
    return [find, ai, explore, jobs, clinicOs]; // clinic staff
  }
}

/// The patient's top card: the next visit, or a nudge to book one.
class _NextVisit extends ConsumerWidget {
  const _NextVisit({required this.onFind});
  final VoidCallback onFind;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!Config.demo) {
      return _Main(
        icon: 'search',
        title: 'Find trusted dentists near you',
        body: 'Search by name, area or treatment.',
        action: 'Find a dentist',
        onTap: onFind,
      );
    }
    final next = ref.watch(appointmentsProvider).value?.where((a) => a.upcoming).firstOrNull;
    if (next == null) {
      return _Main(
        icon: 'cal',
        title: 'No visit booked',
        body: 'Find a verified dentist and book a time that suits you.',
        action: 'Find a dentist',
        onTap: onFind,
      );
    }
    return _Main(
      icon: 'cal',
      title: 'Your next visit',
      badge: Pill(next.statusLabel, color: statusColor(next.status)),
      body: '${next.dentistName}\n${fmtDate(next.startsAt)} at ${next.time}',
      action: 'See my visits',
      onTap: () => context.go('/appointments'),
    );
  }
}

class _Main extends StatelessWidget {
  const _Main({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    required this.onTap,
    this.badge,
  });
  final String icon, title, body, action;
  final Widget? badge;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => CardBox(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: T.soft, borderRadius: BorderRadius.circular(T.radiusSm)),
              alignment: Alignment.center,
              child: FmdIcon(icon, size: 22, color: T.accent),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: T.h3.copyWith(fontSize: 17))),
            ?badge,
          ],
        ),
        const Gap(10),
        Text(body, style: T.bodyMuted),
        const Gap(14),
        Btn(action, onPressed: onTap),
      ],
    ),
  );
}

const _tileColors = {
  'search': Color(0xFF5B8CFF),
  'spark': Color(0xFFB06CFF),
  'folder': Color(0xFFFFB066),
  'cal': Color(0xFF34D399),
  'compass': Color(0xFF2DD4BF),
  'brief': Color(0xFFFF8A5B),
  'wallet': Color(0xFFFF7AB6),
  'building': Color(0xFF7C8CFF),
  'edit': Color(0xFF5B8CFF),
  'plus': Color(0xFF34D399),
  'users': Color(0xFFE9C46A), // FMD Edge
};

/// A big, plain shortcut: a coloured icon and a name. A lock means "verified dentists only".
class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap, this.locked = false});
  final String icon, label;
  final VoidCallback onTap;
  final bool locked;
  @override
  Widget build(BuildContext context) {
    final c = locked ? T.muted : (_tileColors[icon] ?? T.accent);
    return PressScale(
      child: Semantics(
        button: true,
        label: locked ? '$label, needs verification' : label,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 104,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [c.withValues(alpha: .16), T.surface],
              ),
              border: Border.all(color: c.withValues(alpha: .22)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: c.withValues(alpha: .18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: FmdIcon(icon, size: 21, color: c),
                    ),
                    if (locked) const FmdIcon('shield', size: 15, color: T.muted),
                  ],
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.body.copyWith(fontSize: 14.5, fontWeight: FontWeight.w700, color: locked ? T.muted : T.fg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Questions to try: a tap carries it into FMD AI.
class _AskChips extends StatelessWidget {
  const _AskChips(this.ref);
  final WidgetRef ref;
  static const _asks = [
    ('Tooth sensitivity', 'My tooth hurts when I drink something cold'),
    ('Braces or aligners', "Braces or clear aligners: what's the difference?"),
    ('First visit', 'How do I prepare for my first dental visit?'),
    ('Cleaning', 'How often should I get a cleaning?'),
  ];

  /// The chip's own jump: colour grows from the chip you tapped, the mascot rises with your question, then FMD AI opens
  /// with it ready to send.
  void _ask(BuildContext chip, String q) {
    HapticFeedback.mediumImpact();
    final box = chip.findRenderObject() as RenderBox?;
    final origin = box == null ? const Offset(200, 600) : box.localToGlobal(box.size.center(Offset.zero));
    final router = GoRouter.of(chip);
    playPortal(
      chip,
      origin: origin,
      from: const Size(70, 94),
      subtitle: '“$q”',
      go: () {
        ref.read(aiDraftProvider.notifier).set(q);
        router.go('/assistant');
      },
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: ListView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      children: [
        for (final (label, q) in _asks)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: PressScale(
              child: Builder(
                builder: (chip) => GestureDetector(
                  onTap: () => _ask(chip, q),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: T.soft,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0x335B8CFF)),
                    ),
                    child: Row(
                      children: [
                        const FmdIcon('spark', size: 14, color: T.accent),
                        const SizedBox(width: 6),
                        Text(label, style: T.label.copyWith(color: T.accent, fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _ChatButton extends StatelessWidget {
  const _ChatButton();
  @override
  Widget build(BuildContext context) => RoundIconButton('chat', label: 'Chats', onTap: () => context.push('/chats'));
}
