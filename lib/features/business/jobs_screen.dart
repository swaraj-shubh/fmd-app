import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/models/json.dart';
import '../../core/state.dart';
import '../../shells/gates.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import 'business_repository.dart';

/// FMD Jobs, as on the website: listings, apply, and your own listings with applicants.
class JobsScreen extends ConsumerStatefulWidget {
  const JobsScreen({super.key});
  @override
  ConsumerState<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends ConsumerState<JobsScreen> {
  int _tab = 0;
  String _kind = 'all';

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(jobsProvider);
    return TabPage(
      onRefresh: () async => ref.invalidate(jobsProvider),
      children: [
        Eyebrow('FMD Jobs', color: T.accent),
        const Gap(8),
        Text('Careers in dentistry, from trusted clinics.', style: T.title),
        const Gap(8),
        Text(
          'Apply with one profile. Talk to the clinic before you decide. Every listing is free.',
          style: T.bodyMuted,
        ),
        const Gap(16),
        ...r.when(
          skipLoadingOnReload: true,
          loading: () => [const SkeletonList(count: 3, height: 120)],
          error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(jobsProvider))],
          data: (d) {
            final me = ref.watch(sessionProvider).value;
            final canPost = d['can_post'] == true;
            final jobs = objs(d['jobs']).where((j) => _kind == 'all' || j['kind'] == _kind).toList();
            return [
              if (canPost) ...[
                Segmented(
                  tabs: const ['Find work', 'Your listings'],
                  index: _tab,
                  onChanged: (i) => setState(() => _tab = i),
                ),
                const Gap(14),
              ],
              if (!canPost && (me?.isDentist ?? false)) ...[
                Btn.secondary(
                  'Post a job',
                  icon: 'plus',
                  onPressed: () {
                    if (requireVerified(context, me, 'post jobs')) _post(context);
                  },
                ),
                const Gap(14),
              ],
              if (_tab == 1 && canPost) ...[
                Btn('Post a job', icon: 'plus', onPressed: () => _post(context)),
                const Gap(14),
                if (objs(d['listings']).isEmpty) const StateView(icon: 'brief', title: 'No listings yet'),
                for (final j in objs(d['listings'])) _Listing(j),
              ] else ...[
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (k, label) in [('all', 'All'), ('dentist', 'Dentist roles'), ('team', 'Clinic team')])
                      ChoiceChip(
                        label: Text(label, style: const TextStyle(color: T.fg, fontSize: 12.5)),
                        selected: _kind == k,
                        showCheckmark: false,
                        selectedColor: T.soft,
                        backgroundColor: T.surface,
                        side: BorderSide(color: _kind == k ? T.accent : T.border),
                        shape: const StadiumBorder(),
                        onSelected: (_) => setState(() => _kind = k),
                      ),
                  ],
                ),
                const Gap(12),
                for (final j in jobs) _JobCard(j),
              ],
            ];
          },
        ),
      ],
    );
  }

  Future<void> _post(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _PostJob(),
  );
}

class _JobCard extends ConsumerWidget {
  const _JobCard(this.j);
  final J j;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: CardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(j['title'] as String, style: T.h3.copyWith(fontSize: 16))),
              Pill(
                j['kind'] == 'dentist' ? 'Dentist role' : 'Clinic team',
                color: j['kind'] == 'dentist' ? T.accent : T.info,
              ),
            ],
          ),
          const Gap(4),
          Text('${j['by_name']} · ${j['city']}', style: T.bodyMuted),
          Text('${j['type']}${j['pay'] != null ? ' · ${j['pay']}' : ''}', style: T.small),
          const Gap(8),
          Text(j['about'] as String, style: T.body),
          const Gap(10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Posted ${fmtAgo(DateTime.parse(j['posted_at'] as String))} · ${j['applicant_count']} applied',
                  style: T.small,
                ),
              ),
              if (j['applied'] == true)
                const Pill('Applied', color: T.ok, icon: 'check')
              else if (j['can_apply'] == true)
                Btn.small('Apply', kind: BtnKind.primary, onPressed: () => _apply(context, ref))
              else
                Text('For verified dentists', style: T.small),
            ],
          ),
        ],
      ),
    ),
  );

  Future<void> _apply(BuildContext context, WidgetRef ref) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Apply: ${j['title']}', style: T.h3),
        content: TextField(
          controller: note,
          maxLength: 300,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'A short note for the clinic'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Send application')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(businessRepoProvider).apply(j['id'] as String, note.text.trim());
      if (context.mounted) toast(context, 'Application sent. Your FMD profile goes with it.');
    } catch (e) {
      if (context.mounted) toast(context, ApiError.from(e).message);
    }
  }
}

class _Listing extends StatelessWidget {
  const _Listing(this.j);
  final J j;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: CardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(j['title'] as String, style: T.h3)),
              Pill('${j['applicant_count']} applicant${j['applicant_count'] == 1 ? '' : 's'}'),
            ],
          ),
          Text('${j['by_name']} · posted ${fmtAgo(DateTime.parse(j['posted_at'] as String))}', style: T.small),
          for (final a in objs(j['applicants']))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Avatar(name: a['name'] as String, size: 38),
              title: Text(a['name'] as String, style: T.body),
              subtitle: (a['note'] as String).isEmpty ? null : Text(a['note'] as String, style: T.small),
            ),
        ],
      ),
    ),
  );
}

class _PostJob extends ConsumerStatefulWidget {
  const _PostJob();
  @override
  ConsumerState<_PostJob> createState() => _PostJobState();
}

class _PostJobState extends ConsumerState<_PostJob> {
  final _title = TextEditingController(), _city = TextEditingController(text: 'Bengaluru');
  final _pay = TextEditingController(), _about = TextEditingController();
  String _kind = 'dentist', _type = 'Full time';
  String? _error;

  @override
  void dispose() {
    for (final c in [_title, _city, _pay, _about]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Post a job', style: T.cardTitle),
          const Gap(4),
          Text('Free. No listing is ever promoted above another.', style: T.small),
          const Gap(14),
          Field(label: 'Job title', controller: _title, maxLength: 100, hint: 'e.g. Associate dentist'),
          SelectField<String>(
            label: 'For',
            items: const {'dentist': 'Dentists (verified)', 'team': 'Clinic team'},
            value: _kind,
            onChanged: (v) => setState(() => _kind = v ?? 'dentist'),
          ),
          SelectField<String>(
            label: 'Type',
            items: const {
              'Full time': 'Full time',
              'Part time': 'Part time',
              'Visiting': 'Visiting',
              'Internship': 'Internship',
            },
            value: _type,
            onChanged: (v) => setState(() => _type = v ?? 'Full time'),
          ),
          Field(label: 'Where', controller: _city, maxLength: 80),
          Field(label: 'Pay', optional: true, controller: _pay, maxLength: 60, hint: 'e.g. ₹60,000 a month'),
          Field(label: 'About the role', controller: _about, maxLength: 600, maxLines: 4),
          ErrorBox(_error),
          Btn(
            'Post job',
            busyLabel: 'Posting…',
            onPressed: () async {
              setState(() => _error = null);
              try {
                await ref.read(businessRepoProvider).postJob({
                  'title': _title.text,
                  'kind': _kind,
                  'type': _type,
                  'city': _city.text,
                  'pay': _pay.text,
                  'about': _about.text,
                });
                if (context.mounted) Navigator.pop(context);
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
