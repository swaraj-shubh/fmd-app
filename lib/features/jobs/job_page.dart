import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json.dart';
import '../../core/state.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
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

  /// Apply, or what stands in its place: your application's status, or the verification note.
  Widget _primary(BuildContext context, WidgetRef ref, {bool compact = false}) {
    final app = j['application'] as J?;
    final active = j['state'] == 'active';
    if (app != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: T.soft, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('You applied · ${applicationLabels[app['status']]}', style: T.h3.copyWith(fontSize: 14.5)),
            if (!compact) ...[
              const SizedBox(height: 4),
              GestureDetector(
                onTap: () => context.push('/jobs/applications'),
                child: Text('See your applications', style: T.label.copyWith(color: T.accent, fontSize: 13.5)),
              ),
            ],
          ],
        ),
      );
    }
    if (_dentistOnly && j['can_apply'] != true) {
      final me = ref.read(sessionProvider).value;
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: T.surface2, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('For verified dentists only', style: T.h3.copyWith(fontSize: 14.5)),
            const SizedBox(height: 4),
            Text('Dentist roles open once FMD has checked your registration.', style: T.bodyMuted.copyWith(fontSize: 13)),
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
    return Btn('Apply with your FMD profile', onPressed: active ? () => _apply(context) : null);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = j['employer'] as J;
    final photos = strs(e['photos']);
    final saved = j['saved'] == true;
    final state = '${j['state']}';
    final chips = [
      allRoles[j['role']] ?? '${j['role']}',
      jobTypes[j['type']] ?? '${j['type']}',
      '${j['specialization'] ?? jobQualifications[j['qualification']]}',
      experienceLabel(j),
      'Posted ${postedAgo(j['posted_at'] as String).toLowerCase()}',
    ];
    final day = strs(j['day_to_day']).where((x) => x != '-').toList();
    return PushedPage(
      title: jobSpaces[j['space']]!.$1,
      bottom: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(payParts(j).$1, style: T.h3.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(payParts(j).$2.isEmpty ? 'Free to apply' : '${payParts(j).$2} · free to apply', style: T.small),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 168,
            child: j['application'] != null
                ? Btn.secondary('Applied · ${applicationLabels[(j['application'] as J)['status']]}', onPressed: null)
                : _dentistOnly && j['can_apply'] != true
                ? Btn.secondary('Verified only', onPressed: null)
                : Btn('Apply', onPressed: state == 'active' ? () => _apply(context) : null),
          ),
        ],
      ),
      children: [
        if (photos.isNotEmpty) ...[_Gallery(photos), const Gap(18)],
        GestureDetector(
          onTap: () => context.push('/jobs/employers/${e['id']}'),
          behavior: HitTestBehavior.opaque,
          child: Row(
            children: [
              EmployerLogo(e, size: 56, dark: _dentistOnly),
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
            ],
          ),
        ),
        const Gap(14),
        Text('${j['title']}', style: T.title.copyWith(fontSize: 28, height: 1.12, letterSpacing: -0.8)),
        const Gap(14),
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
        if (state != 'active') ...[
          const Gap(14),
          Notice(
            "This listing is ${state == 'closed' ? 'closed' : 'no longer open'}. It stays here so saved links still work.",
          ),
        ],
        const Gap(22),
        Text('About the role', style: T.cardTitle.copyWith(fontSize: 18)),
        const Gap(8),
        Text('${j['description']}', style: T.body.copyWith(fontSize: 15, height: 1.6, color: const Color(0xFFC9D0DF))),
        _Bullets('Day to day', day),
        _Bullets("What you'll need", strs(j['requirements'])),
        _Bullets('What you get', strs(j['benefits'])),
        if ('${e['about']}'.isNotEmpty) ...[
          const Gap(22),
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('About ${e['name']}', style: T.cardTitle.copyWith(fontSize: 18)),
                const Gap(8),
                Text('${e['about']}', style: T.body.copyWith(height: 1.55, color: const Color(0xFFC9D0DF))),
                const Gap(10),
                GestureDetector(
                  onTap: () => context.push('/jobs/employers/${e['id']}'),
                  child: Text('See every role at ${e['name']} →', style: T.label.copyWith(color: T.accent, fontSize: 13.5)),
                ),
              ],
            ),
          ),
        ],
        const Gap(18),
        Row(
          children: [
            Expanded(
              child: Text('You apply inside FMD. A real employer never asks you to pay to apply.', style: T.small),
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
        const Gap(14),
        CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(payLine(j), style: T.title.copyWith(fontSize: 22)),
              const Gap(14),
              _primary(context, ref),
              const Gap(10),
              Btn.secondary(
                'Message ${e['kind'] == 'dentist' ? '${e['name']}'.split(' ').take(2).join(' ') : 'the clinic'}',
                onPressed: () => _message(context, ref),
              ),
              const Gap(4),
              Center(
                child: TextButton.icon(
                  onPressed: () async {
                    await ref.read(jobsRepoProvider).toggleSaved('${j['id']}');
                  },
                  icon: FmdIcon(saved ? 'bookmarked' : 'bookmark', size: 18, color: saved ? T.accent : T.muted),
                  label: Text(
                    saved ? 'Kept' : 'Keep for later',
                    style: TextStyle(color: saved ? T.accent : T.muted, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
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
                        child: Text(x, style: T.body.copyWith(fontSize: 14.5, height: 1.5, color: const Color(0xFFC9D0DF))),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
}

/// The workplace photos: the first one big (tap to open them all, swipe between).
class _Gallery extends StatelessWidget {
  const _Gallery(this.photos);
  final List<String> photos;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => _open(context, 0),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        height: 230,
        child: Stack(
          fit: StackFit.expand,
          children: [
            JobPhoto(photos.first),
            if (photos.length > 1)
              Positioned(
                right: 12,
                bottom: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    '${photos.length} photos',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  void _open(BuildContext context, int i) => showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: const Color(0xF0000000),
    pageBuilder: (c, _, _) => _Viewer(photos, i),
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
            children: [
              for (final p in widget.photos)
                InteractiveViewer(child: JobPhoto(p, fit: BoxFit.contain)),
            ],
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
                              if (context.mounted) {
                                Navigator.pop(context);
                                toast(context, 'Application sent. Your FMD profile goes with it.');
                              }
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
