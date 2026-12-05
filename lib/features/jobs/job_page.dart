import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json.dart';
import '../../core/state.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import '../../core/widgets/motion.dart';
import 'job_widgets.dart';
import 'jobs_repository.dart';

/// /jobs/:id, as on the website's phone view: photos, who and where, the facts, what you do, need and get, and the
/// apply card. A bar at the bottom keeps "Apply" in reach while you read.
class JobScreen extends ConsumerWidget {
  const JobScreen(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(jobProvider(id));
    return r.when(
      skipLoadingOnReload: true,
      loading: () => const PushedPage(title: 'Job', children: [SkeletonList(count: 3, height: 140)]),
      error: (e, _) => PushedPage(
        title: 'Job',
        children: [
          StateView(
            icon: 'brief',
            title: "This job isn't listed any more",
            action: Btn.small('Browse jobs', onPressed: () => context.go('/jobs')),
          ),
        ],
      ),
      data: (j) => _Job(j),
    );
  }
}

class _Job extends ConsumerWidget {
  const _Job(this.j);
  final J j;

  bool get _dentistOnly => j['space'] == 'dentist';

  Future<void> _message(BuildContext context, WidgetRef ref) async {
    final e = j['employer'] as J;
    try {
      final chat = await ref.read(jobsRepoProvider).message('${e['id']}', '${e['name']}');
      if (context.mounted) context.push('/chat/$chat');
    } catch (x) {
      if (context.mounted) toast(context, ApiError.from(x).message);
    }
  }

  void _apply(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ApplySheet(j),
  );

  void _report(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ReportSheet('${j['id']}'),
  );

  Future<void> _keep(WidgetRef ref) async {
    HapticFeedback.mediumImpact();
    await ref.read(jobsRepoProvider).toggleSaved('${j['id']}');
  }

  /// Apply, or what stands in its place: your application's status, or the verification note.
  Widget _primary(BuildContext context, WidgetRef ref) {
    final app = j['application'] as J?;
    final active = j['state'] == 'active';
    if (app != null) {
      final c = applicationColor('${app['status']}');
      return Container(
        key: ValueKey('app-${app['status']}'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: T.tint(c), borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            FmdIcon('check', size: 20, color: c),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('You applied · ${applicationLabels[app['status']]}', style: T.h3.copyWith(fontSize: 14.5)),
                  const SizedBox(height: 3),
                  GestureDetector(
                    onTap: () => context.push('/jobs/applications'),
                    child: Text('See your applications', style: T.label.copyWith(color: c, fontSize: 13.5)),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    if (_dentistOnly && j['can_apply'] != true) {
      final me = ref.read(sessionProvider).value;
      return Container(
        key: const ValueKey('verified-only'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: T.surface2, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const FmdIcon('shield', size: 18, color: T.warning),
                const SizedBox(width: 8),
                Text('For verified dentists only', style: T.h3.copyWith(fontSize: 14.5)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Dentist roles open once FMD has checked your registration.',
              style: T.bodyMuted.copyWith(fontSize: 13),
            ),
            if (me?.isDentist ?? false) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => context.go('/verify'),
                child: Text('Get verified', style: T.label.copyWith(color: T.accent, fontSize: 13.5)),
              ),
            ],
          ],
        ),
      );
    }
    return Btn(
      key: const ValueKey('apply'),
      'Apply with your FMD profile',
      onPressed: active ? () => _apply(context) : null,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = j['employer'] as J;
    final photos = strs(e['photos']);
    final saved = j['saved'] == true;
    final state = '${j['state']}';
    final app = j['application'] as J?;
    final chips = [
      allRoles[j['role']] ?? '${j['role']}',
      jobTypes[j['type']] ?? '${j['type']}',
      '${j['specialization'] ?? jobQualifications[j['qualification']]}',
      experienceLabel(j),
      'Posted ${postedAgo(j['posted_at'] as String).toLowerCase()}',
    ];
    final day = strs(j['day_to_day']).where((x) => x != '-').toList();
    final bottom = MediaQuery.paddingOf(context).bottom;
    var n = 0;
    Widget r(Widget w, {double dy = 22}) => Reveal(index: n++, dy: dy, child: w);
    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              _Header(j: j, photos: photos, saved: saved, onKeep: () => _keep(ref)),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(T.pad, 18, T.pad, 130 + bottom),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    r(
                      GestureDetector(
                        onTap: () => context.push('/jobs/employers/${e['id']}'),
                        behavior: HitTestBehavior.opaque,
                        child: Row(
                          children: [
                            EmployerLogo(e, size: 56, dark: _dentistOnly, hero: 'job-logo-${j['id']}'),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    spacing: 6,
                                    children: [
                                      Text('${e['name']}', style: T.h3.copyWith(fontSize: 15)),
                                      if (e['verified'] == true)
                                        const VerifiedMark(size: 16)
                                      else
                                        Text('(not yet checked by FMD)', style: T.small.copyWith(fontSize: 12.5)),
                                    ],
                                  ),
                                  Text(
                                    '${j['area']}, ${j['city']}${e['size'] != null ? ' · ${e['size']}' : ''}',
                                    style: T.bodyMuted,
                                  ),
                                ],
                              ),
                            ),
                            const FmdIcon('chev', size: 18, color: T.muted),
                          ],
                        ),
                      ),
                    ),
                    const Gap(14),
                    r(Text('${j['title']}', style: T.title.copyWith(fontSize: 28, height: 1.12, letterSpacing: -0.8))),
                    const Gap(14),
                    r(
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final c in chips)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                              decoration: BoxDecoration(
                                color: T.surface,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: T.border),
                              ),
                              child: Text(c, style: T.label.copyWith(color: const Color(0xFFC9D0DF), fontSize: 12.5)),
                            ),
                        ],
                      ),
                    ),
                    if (state != 'active') ...[
                      const Gap(14),
                      r(
                        Notice(
                          "This listing is ${state == 'closed' ? 'closed' : 'no longer open'}. It stays here so saved links still work.",
                        ),
                      ),
                    ],
                    const Gap(18),
                    r(_PayCard(j)),
                    const Gap(22),
                    r(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('About the role', style: T.cardTitle.copyWith(fontSize: 18)),
                          const Gap(8),
                          Text(
                            '${j['description']}',
                            style: T.body.copyWith(fontSize: 15, height: 1.6, color: const Color(0xFFC9D0DF)),
                          ),
                        ],
                      ),
                    ),
                    r(_Bullets('Day to day', day)),
                    r(_Bullets("What you'll need", strs(j['requirements']))),
                    r(_Bullets('What you get', strs(j['benefits']))),
                    if ('${e['about']}'.isNotEmpty) ...[
                      const Gap(22),
                      r(
                        CardBox(
                          onTap: () => context.push('/jobs/employers/${e['id']}'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('About ${e['name']}', style: T.cardTitle.copyWith(fontSize: 18)),
                              const Gap(8),
                              Text(
                                '${e['about']}',
                                style: T.body.copyWith(height: 1.55, color: const Color(0xFFC9D0DF)),
                              ),
                              const Gap(10),
                              Text(
                                'See every role at ${e['name']} →',
                                style: T.label.copyWith(color: T.accent, fontSize: 13.5),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const Gap(18),
                    r(
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'You apply inside FMD. A real employer never asks you to pay to apply.',
                              style: T.small,
                            ),
                          ),
                          GestureDetector(
                            onTap: () => _report(context),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text('Report this job', style: T.label.copyWith(color: T.muted, fontSize: 12.5)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Gap(14),
                    r(
                      CardBox(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(payLine(j), style: T.title.copyWith(fontSize: 22)),
                            const Gap(14),
                            Swap(alignment: Alignment.topCenter, child: _primary(context, ref)),
                            const Gap(10),
                            Btn.secondary(
                              'Message ${e['kind'] == 'dentist' ? '${e['name']}'.split(' ').take(2).join(' ') : 'the clinic'}',
                              icon: 'chat',
                              onPressed: () => _message(context, ref),
                            ),
                            const Gap(4),
                            Center(
                              child: TextButton.icon(
                                onPressed: () => _keep(ref),
                                icon: KeepIcon(on: saved, size: 18),
                                label: AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 220),
                                  style: TextStyle(
                                    color: saved ? T.accent : T.muted,
                                    fontWeight: FontWeight.w700,
                                    fontFamily: T.font,
                                  ),
                                  child: Text(saved ? 'Kept' : 'Keep for later'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ),
          // The bar that keeps "Apply" in reach: it slides up when the page opens.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _ApplyBar(
              j: j,
              onApply: state == 'active' ? () => _apply(context) : null,
              applied: app,
              locked: _dentistOnly && j['can_apply'] != true,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pay, at a glance, in a soft blue card.
class _PayCard extends StatelessWidget {
  const _PayCard(this.j);
  final J j;
  @override
  Widget build(BuildContext context) {
    final (amount, per) = payParts(j);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x335B8CFF), Color(0x0F5B8CFF)],
        ),
        border: Border.all(color: const Color(0x335B8CFF)),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: T.soft, borderRadius: BorderRadius.circular(14)),
            alignment: Alignment.center,
            child: const FmdIcon('rupee', size: 22, color: T.accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PAY', style: T.eyebrow.copyWith(color: T.accent)),
                const SizedBox(height: 2),
                Text(amount, style: T.title.copyWith(fontSize: 21, letterSpacing: -0.4)),
                if (per.isNotEmpty) Text(per, style: T.bodyMuted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ApplyBar extends StatelessWidget {
  const _ApplyBar({required this.j, required this.onApply, required this.applied, required this.locked});
  final J j;
  final VoidCallback? onApply;
  final J? applied;
  final bool locked;
  @override
  Widget build(BuildContext context) {
    final (amount, per) = payParts(j);
    final Widget button = applied != null
        ? Btn.secondary(
            key: ValueKey('applied-${applied!['status']}'),
            'Applied · ${applicationLabels[applied!['status']]}',
            icon: 'check',
            onPressed: null,
          )
        : locked
        ? Btn.secondary(key: const ValueKey('locked'), 'Verified only', icon: 'shield', onPressed: null)
        : Btn(key: const ValueKey('go'), 'Apply', onPressed: onApply);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 520),
      curve: fmdEase,
      builder: (_, v, child) => Transform.translate(offset: Offset(0, v * 120), child: child),
      child: Container(
        padding: EdgeInsets.fromLTRB(T.pad, 12, T.pad, 12 + MediaQuery.paddingOf(context).bottom),
        decoration: const BoxDecoration(
          color: T.bg,
          border: Border(top: BorderSide(color: T.border)),
          boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, -8))],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(amount, style: T.h3.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(per.isEmpty ? 'Free to apply' : '$per · free to apply', style: T.small),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(width: 176, child: Swap(child: button)),
          ],
        ),
      ),
    );
  }
}

/// A round button over a photo.
class _Glass extends StatelessWidget {
  const _Glass({required this.label, required this.onTap, required this.child});
  final String label;
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => PressScale(
    child: Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0x8C05070D),
            border: Border.all(color: const Color(0x2EFFFFFF)),
          ),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    ),
  );
}

/// The photo header: swipe through the workplace photos; it shrinks into a bar with the job's title as you scroll.
class _Header extends StatefulWidget {
  const _Header({required this.j, required this.photos, required this.saved, required this.onKeep});
  final J j;
  final List<String> photos;
  final bool saved;
  final VoidCallback onKeep;
  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  final _page = PageController();
  int _i = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _open(int i) => showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: const Color(0xF0000000),
    pageBuilder: (c, _, _) => _Viewer(widget.photos, i),
  );

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final has = widget.photos.isNotEmpty;
    final expanded = has ? 330.0 : 150.0;
    const bar = 64.0;
    return SliverAppBar(
      pinned: true,
      automaticallyImplyLeading: false,
      backgroundColor: T.bg,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: bar,
      expandedHeight: expanded,
      flexibleSpace: LayoutBuilder(
        builder: (context, c) {
          final t = ((expanded + top - c.maxHeight) / (expanded - bar)).clamp(0.0, 1.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              if (has)
                Transform.translate(
                  offset: Offset(0, t * 40),
                  child: PageView(
                    controller: _page,
                    onPageChanged: (i) {
                      HapticFeedback.selectionClick();
                      setState(() => _i = i);
                    },
                    children: [
                      for (final (i, p) in widget.photos.indexed)
                        GestureDetector(onTap: () => _open(i), child: JobPhoto(p)),
                    ],
                  ),
                )
              else
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF111A33), T.bg],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                ),
              // Darken under the buttons and into the page below.
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: const [Color(0x99000000), Color(0x00000000), Color(0x00000000), T.bg],
                      stops: const [0, .28, .62, 1],
                    ),
                  ),
                ),
              ),
              IgnorePointer(
                child: ColoredBox(color: T.bg.withValues(alpha: t)),
              ),
              if (has && widget.photos.length > 1)
                Positioned(
                  left: T.pad,
                  bottom: 16,
                  child: Opacity(
                    opacity: 1 - t,
                    child: Row(
                      children: [
                        for (var i = 0; i < widget.photos.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 280),
                            curve: fmdEase,
                            margin: const EdgeInsets.only(right: 6),
                            width: i == _i ? 22 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: i == _i ? Colors.white : Colors.white38,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (has)
                Positioned(
                  right: T.pad,
                  bottom: 12,
                  child: Opacity(
                    opacity: 1 - t,
                    child: GestureDetector(
                      onTap: () => _open(_i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0x99000000),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${_i + 1} / ${widget.photos.length}',
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                top: top,
                height: bar,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      _Glass(
                        label: 'Back',
                        onTap: () => context.canPop() ? context.pop() : context.go('/jobs'),
                        child: const FmdIcon('back', size: 22, color: Colors.white),
                      ),
                      Expanded(
                        child: Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, (1 - t) * 8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Text(
                                '${widget.j['title']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.h3.copyWith(fontSize: 16),
                              ),
                            ),
                          ),
                        ),
                      ),
                      _Glass(
                        label: widget.saved ? 'Kept' : 'Keep for later',
                        onTap: widget.onKeep,
                        child: KeepIcon(on: widget.saved, off: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Bullets extends StatelessWidget {
  const _Bullets(this.title, this.items);
  final String title;
  final List<String> items;
  @override
  Widget build(BuildContext context) => items.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: T.cardTitle.copyWith(fontSize: 18)),
              const Gap(10),
              for (final x in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 8, right: 12),
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(color: T.accent, shape: BoxShape.circle),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          x,
                          style: T.body.copyWith(fontSize: 14.5, height: 1.5, color: const Color(0xFFC9D0DF)),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
}

class _Viewer extends StatefulWidget {
  const _Viewer(this.photos, this.start);
  final List<String> photos;
  final int start;
  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  late final _c = PageController(initialPage: widget.start);
  late int _i = widget.start;
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: SafeArea(
      child: Stack(
        children: [
          PageView(
            controller: _c,
            onPageChanged: (i) => setState(() => _i = i),
            children: [for (final p in widget.photos) InteractiveViewer(child: JobPhoto(p, fit: BoxFit.contain))],
          ),
          Positioned(
            top: 6,
            left: 10,
            child: RoundIconButton('x', label: 'Close', onTap: () => Navigator.pop(context)),
          ),
          Positioned(
            bottom: 18,
            left: 0,
            right: 0,
            child: Text(
              'Photo ${_i + 1} of ${widget.photos.length}',
              textAlign: TextAlign.center,
              style: T.label.copyWith(color: Colors.white70),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Apply: the career profile as it'll be sent, what's missing, and an optional note.
class _ApplySheet extends ConsumerStatefulWidget {
  const _ApplySheet(this.j);
  final J j;
  @override
  ConsumerState<_ApplySheet> createState() => _ApplySheetState();
}

class _ApplySheetState extends ConsumerState<_ApplySheet> {
  bool _sent = false;
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final career = ref.watch(careerProvider);
    final j = widget.j;
    if (_sent) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(T.pad, 12, T.pad, 36),
          child: Reveal(
            dy: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const DoneBadge(),
                const Gap(18),
                Text('Application sent', style: T.cardTitle),
                const Gap(6),
                Text(
                  "Your FMD profile went with it. We'll show the status in My applications.",
                  textAlign: TextAlign.center,
                  style: T.bodyMuted,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Apply: ${j['title']}', style: T.cardTitle),
            const Gap(14),
            ...career.when(
              skipLoadingOnReload: true,
              loading: () => [const Skeleton(height: 120)],
              error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(careerProvider))],
              data: (d) {
                final p = d['profile'] as J;
                final gaps = strs((d['gaps'] as J)[j['space']]);
                final cv = (p['cv'] as J?)?['name'];
                return [
                  if (gaps.isNotEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: T.soft, borderRadius: BorderRadius.circular(18)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Your career profile needs: ${gaps.join(', ')}.', style: T.body.copyWith(fontSize: 14)),
                          const Gap(10),
                          Btn.small(
                            'Finish your profile',
                            kind: BtnKind.primary,
                            onPressed: () {
                              Navigator.pop(context);
                              context.push('/jobs/career');
                            },
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: T.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${p['name']}', style: T.h3),
                          if ('${p['headline']}'.isNotEmpty) Text('${p['headline']}', style: T.bodyMuted),
                          Text('${p['qualifications']} · ${p['city']} · CV: $cv', style: T.small),
                          if ('${p['registration_no']}'.isNotEmpty)
                            Text('${p['council']}, reg. ${p['registration_no']}', style: T.small),
                          const Gap(6),
                          GestureDetector(
                            onTap: () {
                              Navigator.pop(context);
                              context.push('/jobs/career');
                            },
                            child: Text('Edit profile', style: T.label.copyWith(color: T.accent, fontSize: 13)),
                          ),
                        ],
                      ),
                    ),
                  const Gap(14),
                  Field(
                    label: 'A note to the employer',
                    optional: true,
                    controller: _note,
                    maxLength: 1000,
                    maxLines: 3,
                    hint: 'Why this role, and when you could start.',
                  ),
                  ErrorBox(_error),
                  Btn(
                    'Send application',
                    busyLabel: 'Sending…',
                    onPressed: gaps.isNotEmpty
                        ? null
                        : () async {
                            setState(() => _error = null);
                            try {
                              await ref.read(jobsRepoProvider).apply('${j['id']}', _note.text.trim());
                              if (!mounted) return;
                              setState(() => _sent = true);
                              await Future<void>.delayed(const Duration(milliseconds: 1500));
                              if (context.mounted) Navigator.pop(context);
                            } catch (e) {
                              if (mounted) setState(() => _error = ApiError.from(e).message);
                            }
                          },
                  ),
                  const Gap(10),
                  Text(
                    'The employer sees this profile as it is now. A real employer never asks you to pay to apply.',
                    style: T.small,
                  ),
                ];
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet(this.id);
  final String id;
  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  final _note = TextEditingController();
  String _reason = '';
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Report this job', style: T.cardTitle),
          const Gap(4),
          Text("What's wrong with it?", style: T.bodyMuted),
          const Gap(8),
          for (final e in jobReports.entries)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _reason = e.key),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                child: Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: _reason == e.key ? T.accent : T.muted, width: 1.6),
                      ),
                      alignment: Alignment.center,
                      child: _reason == e.key
                          ? Container(
                              width: 10,
                              height: 10,
                              decoration: const BoxDecoration(color: T.accent, shape: BoxShape.circle),
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(e.value, style: T.body.copyWith(fontSize: 14.5))),
                  ],
                ),
              ),
            ),
          const Gap(8),
          Field(
            label: _reason == 'other' ? "Tell us what's wrong" : 'Anything to add?',
            optional: _reason != 'other',
            controller: _note,
            maxLength: 500,
            maxLines: 3,
          ),
          ErrorBox(_error),
          Btn(
            'Send report',
            busyLabel: 'Sending…',
            onPressed: () async {
              setState(() => _error = null);
              try {
                await ref.read(jobsRepoProvider).report(widget.id, _reason, _note.text.trim());
                if (context.mounted) {
                  Navigator.pop(context);
                  toast(context, "Thanks, FMD's team will review this job.");
                }
              } catch (e) {
                if (mounted) setState(() => _error = ApiError.from(e).message);
              }
            },
          ),
        ],
      ),
    ),
  );
}
