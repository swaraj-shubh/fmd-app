import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/widgets/ui.dart';
import '../../core/widgets/motion.dart';
import 'job_widgets.dart';
import 'jobs_repository.dart';

/// /jobs/dentists and /jobs/team, as on the website: one space's listings with its own role chips and filters. The
/// filter bar slides away while you scroll down through results and comes back on any scroll up.
class JobsBoard extends ConsumerStatefulWidget {
  const JobsBoard(this.space, {super.key});
  final String space;
  @override
  ConsumerState<JobsBoard> createState() => _JobsBoardState();
}

class _JobsBoardState extends ConsumerState<JobsBoard> {
  late JobFilters _f = JobFilters(space: widget.space);
  final _q = TextEditingController();
  bool _hidden = false, _typing = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _set(JobFilters f) => setState(() => _f = f);

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollUpdateNotification && n.metrics.axis == Axis.vertical && n.depth == 0) {
      final d = n.scrollDelta ?? 0;
      if (d.abs() < 2) return false;
      final hide = d > 0 && n.metrics.pixels > 280;
      if (hide != _hidden) setState(() => _hidden = hide);
    }
    return false;
  }

  Widget _select(String label, String title, Map<String, String> options, String value, ValueChanged<String> on) {
    final shown = value.isEmpty ? label : options[value] ?? value;
    return PressScale(
      child: GestureDetector(
        onTap: () async {
          final v = await pickOption(context, title, {'': label, ...options}, value);
          if (v != null) on(v);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: fmdEase,
          height: 40,
          padding: const EdgeInsets.only(left: 16, right: 12),
          decoration: BoxDecoration(
            color: value.isEmpty ? T.surface : T.soft,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: value.isEmpty ? T.border : T.accent),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                shown,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: value.isEmpty ? const Color(0xFFC9D0DF) : T.accent,
                ),
              ),
              const SizedBox(width: 4),
              FmdIcon('chevdown', size: 16, color: value.isEmpty ? T.muted : T.accent),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (title, line) = jobSpaces[widget.space]!;
    final roles = widget.space == 'dentist' ? dentistRoles : teamRoles;
    final list = ref.watch(jobsListProvider(_f));
    final hidden = _hidden && !_typing;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
              child: Row(
                children: [
                  RoundIconButton(
                    'back',
                    label: 'Back',
                    onTap: () => context.canPop() ? context.pop() : context.go('/jobs'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(header: true, child: Text('FMD Jobs', style: T.h3.copyWith(fontSize: 17))),
                  ),
                ],
              ),
            ),
            ClipRect(
              child: AnimatedAlign(
                alignment: Alignment.topCenter,
                heightFactor: hidden ? 0 : 1,
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 260),
                curve: fmdEase,
                child: Focus(
                  onFocusChange: (v) => setState(() => _typing = v),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(T.pad, 6, T.pad, 10),
                    child: Column(
                      children: [
                        Container(
                          height: 48,
                          padding: const EdgeInsets.only(left: 16, right: 5),
                          decoration: BoxDecoration(
                            color: T.surface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: T.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _q,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: (v) => _set(_f.copy(q: v.trim())),
                                  style: T.body.copyWith(fontSize: 14.5),
                                  decoration: InputDecoration(
                                    filled: false,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    isDense: true,
                                    hintText: 'Search by role, clinic or area',
                                    hintStyle: T.body.copyWith(fontSize: 14.5, color: T.muted),
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: () {
                                  FocusScope.of(context).unfocus();
                                  _set(_f.copy(q: _q.text.trim()));
                                },
                                child: Container(
                                  height: 38,
                                  padding: const EdgeInsets.symmetric(horizontal: 18),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: T.primary, borderRadius: BorderRadius.circular(999)),
                                  child: const Text(
                                    'Search',
                                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: T.onPrimary),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Gap(10),
                        SizedBox(
                          height: 40,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            clipBehavior: Clip.none,
                            children: [
                              JobChip(
                                'All roles',
                                on: _f.role.isEmpty,
                                onTap: () => _set(_f.copy(role: '')),
                              ),
                              for (final e in roles.entries) ...[
                                const SizedBox(width: 8),
                                JobChip(
                                  e.value,
                                  on: _f.role == e.key,
                                  onTap: () => _set(_f.copy(role: _f.role == e.key ? '' : e.key)),
                                ),
                              ],
                              const SizedBox(width: 12),
                              _select(
                                'Any city',
                                'City',
                                {for (final c in jobCities) c: c},
                                _f.city,
                                (v) => _set(_f.copy(city: v)),
                              ),
                              const SizedBox(width: 8),
                              _select('Any type', 'Type', jobTypes, _f.type, (v) => _set(_f.copy(type: v))),
                              const SizedBox(width: 8),
                              _select(
                                'Any experience',
                                'Experience',
                                jobExperience,
                                _f.exp,
                                (v) => _set(_f.copy(exp: v)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: RefreshIndicator(
                  onRefresh: () async => ref.invalidate(jobsListProvider(_f)),
                  color: T.accent,
                  backgroundColor: T.surface,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(T.pad, 6, T.pad, 28),
                    children: [
                      Reveal(child: Text(title, style: T.title.copyWith(fontSize: 30))),
                      const Gap(8),
                      Text(line, style: T.bodyMuted.copyWith(fontSize: 14.5)),
                      if (widget.space == 'dentist') ...[
                        const Gap(12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0x1AFFFFFF),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Only dentists verified by FMD can apply to these roles',
                              style: T.label.copyWith(fontSize: 12.5),
                            ),
                          ),
                        ),
                      ],
                      const Gap(18),
                      Swap(
                        ms: 320,
                        alignment: Alignment.topCenter,
                        child: Column(
                          key: ValueKey(list.isLoading ? 'loading' : _f.query.toString()),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: list.when(
                            skipLoadingOnReload: true,
                            loading: () => [const SkeletonList(count: 3, height: 168)],
                            error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(jobsListProvider(_f)))],
                            data: (items) => items.isEmpty
                                ? [
                                    Reveal(
                                      child: CardBox(
                                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
                                        child: Column(
                                          children: [
                                            Container(
                                              width: 56,
                                              height: 56,
                                              decoration: const BoxDecoration(
                                                color: T.surface2,
                                                shape: BoxShape.circle,
                                              ),
                                              alignment: Alignment.center,
                                              child: const FmdIcon('search', size: 26, color: T.muted),
                                            ),
                                            const Gap(14),
                                            Text(
                                              'No roles match these filters',
                                              textAlign: TextAlign.center,
                                              style: T.h3.copyWith(fontSize: 16),
                                            ),
                                            const Gap(10),
                                            GestureDetector(
                                              onTap: () {
                                                _q.clear();
                                                _set(JobFilters(space: widget.space));
                                              },
                                              child: Padding(
                                                padding: const EdgeInsets.all(8),
                                                child: Text(
                                                  'Clear filters',
                                                  style: T.label.copyWith(color: T.accent, fontSize: 14),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ]
                                : [
                                    Text('${items.length} open role${items.length > 1 ? 's' : ''}', style: T.bodyMuted),
                                    const Gap(12),
                                    for (final (i, j) in items.indexed) ...[
                                      Reveal(index: i, child: JobCard(j)),
                                      const Gap(14),
                                    ],
                                  ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
