import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import '../../core/widgets/motion.dart';
import 'job_widgets.dart';
import 'jobs_repository.dart';

const _stateColor = {'active': T.ok, 'closed': T.muted, 'expired': T.warning};

/// /jobs/mine: the listings you post, with applicants, edit, renew and close.
class MyListingsScreen extends ConsumerWidget {
  const MyListingsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(myListingsProvider);
    return PushedPage(
      title: 'Your listings',
      children: [
        Btn('Post a job', icon: 'plus', onPressed: () => context.push('/jobs/new')),
        const Gap(16),
        ...r.when(
          skipLoadingOnReload: true,
          loading: () => [const SkeletonList(count: 2, height: 130)],
          error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(myListingsProvider))],
          data: (d) {
            final items = objs(d['items']);
            if (items.isEmpty) {
              return [
                const StateView(
                  icon: 'brief',
                  title: 'No listings yet',
                  body: 'Every listing is free and runs 30 days.',
                ),
              ];
            }
            return [
              for (final (i, j) in items.indexed) ...[Reveal(index: i, child: _Listing(j)), const Gap(12)],
            ];
          },
        ),
      ],
    );
  }
}

class _Listing extends ConsumerWidget {
  const _Listing(this.j);
  final J j;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = '${j['state']}';
    final n = j['applicant_count'] as int? ?? 0, fresh = j['new_count'] as int? ?? 0;
    final repo = ref.read(jobsRepoProvider);
    return CardBox(
      onTap: () => context.push('/jobs/mine/${j['id']}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('${j['title']}', style: T.h3.copyWith(fontSize: 16))),
              Pill(state[0].toUpperCase() + state.substring(1), color: _stateColor[state] ?? T.muted),
            ],
          ),
          const Gap(4),
          Text(
            '${(j['employer'] as J)['name']} · ${jobTypes[j['type']]} · posted ${postedAgo(j['posted_at'] as String).toLowerCase()}',
            style: T.bodyMuted.copyWith(fontSize: 13),
          ),
          const Gap(10),
          Row(
            children: [
              const FmdIcon('users', size: 16, color: T.accent),
              const SizedBox(width: 6),
              Text('$n applicant${n == 1 ? '' : 's'}', style: T.body.copyWith(fontWeight: FontWeight.w600)),
              if (fresh > 0) ...[const SizedBox(width: 8), Pill('$fresh new', color: T.accent)],
            ],
          ),
          const Gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn.small('Applicants', kind: BtnKind.primary, onPressed: () => context.push('/jobs/mine/${j['id']}')),
              Btn.small('Edit', onPressed: () => context.push('/jobs/new?edit=${j['id']}')),
              if (state == 'active')
                Btn.small(
                  'Close',
                  onPressed: () async {
                    if (await confirm(
                      context,
                      title: 'Close this listing?',
                      body: 'It leaves search. People who saved it can still open it.',
                      ok: 'Close listing',
                    )) {
                      await repo.close('${j['id']}');
                    }
                  },
                )
              else
                Btn.small('Renew 30 days', onPressed: () => repo.renew('${j['id']}')),
            ],
          ),
        ],
      ),
    );
  }
}

/// /jobs/mine/:id: who applied, the profile they sent, and where each stands.
class ApplicantsScreen extends ConsumerWidget {
  const ApplicantsScreen(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final job = ref.watch(jobProvider(id)).value;
    final r = ref.watch(applicantsProvider(id));
    return PushedPage(
      title: job == null ? 'Applicants' : '${job['title']}',
      children: [
        ...r.when(
          skipLoadingOnReload: true,
          loading: () => [const SkeletonList(count: 3, height: 120)],
          error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(applicantsProvider(id)))],
          data: (items) => items.isEmpty
              ? [const StateView(icon: 'users', title: 'No applicants yet')]
              : [
                  for (final (i, a) in items.indexed) ...[Reveal(index: i, child: _Applicant(id, a)), const Gap(12)],
                ],
        ),
      ],
    );
  }
}

class _Applicant extends ConsumerWidget {
  const _Applicant(this.job, this.a);
  final String job;
  final J a;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = a['snapshot'] as J;
    final status = '${a['status']}';
    final repo = ref.read(jobsRepoProvider);
    Future<void> set(String s) async {
      try {
        await repo.setStatus(job, '${a['id']}', s);
      } catch (e) {
        if (context.mounted) toast(context, ApiError.from(e).message);
      }
    }

    return CardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Avatar(name: '${a['name']}', size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${a['name']}', style: T.h3),
                    if ('${p['headline']}'.isNotEmpty)
                      Text('${p['headline']}', style: T.bodyMuted.copyWith(fontSize: 13)),
                  ],
                ),
              ),
              Pill(applicationLabels[status] ?? status, color: applicationColor(status)),
            ],
          ),
          const Gap(10),
          Text('${strs(p['qualifications']).join(', ')} · ${p['city']} · CV: ${p['cv'] ?? 'none'}', style: T.small),
          if (p['registration_no'] != null) Text('${p['council']}, reg. ${p['registration_no']}', style: T.small),
          if ('${a['note']}'.isNotEmpty) ...[
            const Gap(8),
            Text('"${a['note']}"', style: T.body.copyWith(fontSize: 13.5, fontStyle: FontStyle.italic)),
          ],
          const Gap(6),
          Text('Applied ${postedAgo(a['at'] as String).toLowerCase()}', style: T.small),
          const Gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn.small(
                'Shortlist',
                kind: status == 'shortlisted' ? BtnKind.primary : BtnKind.secondary,
                onPressed: status == 'shortlisted' ? null : () => set('shortlisted'),
              ),
              Btn.small(
                'Not this time',
                kind: status == 'declined' ? BtnKind.danger : BtnKind.secondary,
                onPressed: status == 'declined' ? null : () => set('declined'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// /jobs/new and /jobs/new?edit=id: the posting form. Free; runs 30 days.
class PostJobScreen extends ConsumerWidget {
  const PostJobScreen({this.editId, super.key});
  final String? editId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (editId == null) return const _PostForm(null);
    final r = ref.watch(jobProvider(editId!));
    return r.when(
      skipLoadingOnReload: true,
      loading: () => const PushedPage(title: 'Edit job', children: [SkeletonList(count: 3, height: 60)]),
      error: (e, _) => PushedPage(title: 'Edit job', children: [ErrorView(e)]),
      data: (j) => _PostForm(j),
    );
  }
}

class _PostForm extends ConsumerStatefulWidget {
  const _PostForm(this.job);
  final J? job;
  @override
  ConsumerState<_PostForm> createState() => _PostFormState();
}

class _PostFormState extends ConsumerState<_PostForm> {
  late final J? _j = widget.job;
  String _lines(String k) => strs(_j?[k]).join('\n');
  late final _c = {
    'title': TextEditingController(text: '${_j?['title'] ?? ''}'),
    'area': TextEditingController(text: '${_j?['area'] ?? ''}'),
    'specialization': TextEditingController(text: '${_j?['specialization'] ?? ''}'),
    'salary_min': TextEditingController(text: '${(_j?['salary'] as J?)?['min'] ?? ''}'),
    'salary_max': TextEditingController(text: '${(_j?['salary'] as J?)?['max'] ?? ''}'),
    'description': TextEditingController(text: '${_j?['description'] ?? ''}'),
    'day_to_day': TextEditingController(text: _lines('day_to_day')),
    'requirements': TextEditingController(text: _lines('requirements')),
    'benefits': TextEditingController(text: _lines('benefits')),
  };
  late String _role = '${_j?['role'] ?? 'associate'}', _type = '${_j?['type'] ?? 'full_time'}';
  late String _city = '${_j?['city'] ?? 'Bengaluru'}', _qual = '${_j?['qualification'] ?? 'BDS'}';
  late String _years = '${_j?['min_years'] ?? 0}';
  String? _by, _error;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final posters = ref.watch(myListingsProvider).value?['posters'] as List?;
    final names = {for (final p in objs(posters)) '${p['id']}': '${p['name']}'};
    return PushedPage(
      title: _j == null ? 'Post a job' : 'Edit job',
      children: [
        Text('Free. Runs 30 days and can be renewed. No listing is ever promoted above another.', style: T.bodyMuted),
        const Gap(16),
        if (_j == null && names.length > 1)
          SelectField<String>(
            label: 'Post for',
            items: names,
            value: _by ?? names.keys.first,
            onChanged: (v) => setState(() => _by = v),
          ),
        SelectField<String>(
          label: 'Role',
          items: allRoles,
          value: _role,
          onChanged: (v) => setState(() => _role = v ?? _role),
        ),
        Field(label: 'Job title', controller: _c['title'], maxLength: 100, hint: 'e.g. Associate dentist'),
        SelectField<String>(
          label: 'Type',
          items: jobTypes,
          value: _type,
          onChanged: (v) => setState(() => _type = v ?? _type),
        ),
        SelectField<String>(
          label: 'City',
          items: {for (final c in jobCities) c: c},
          value: _city,
          onChanged: (v) => setState(() => _city = v ?? _city),
        ),
        Field(label: 'Area', controller: _c['area'], maxLength: 60, hint: 'e.g. Indiranagar'),
        SelectField<String>(
          label: 'Qualification',
          items: jobQualifications,
          value: _qual,
          onChanged: (v) => setState(() => _qual = v ?? _qual),
        ),
        Field(label: 'Specialization', optional: true, controller: _c['specialization'], maxLength: 80),
        SelectField<String>(
          label: 'Experience',
          items: const {'0': 'Freshers welcome', '1': '1+ year', '2': '2+ years', '3': '3+ years', '5': '5+ years'},
          value: _years,
          onChanged: (v) => setState(() => _years = v ?? _years),
        ),
        Row(
          children: [
            Expanded(
              child: Field(
                label: 'Pay from (₹)',
                optional: true,
                controller: _c['salary_min'],
                keyboard: TextInputType.number,
                maxLength: 7,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Field(
                label: 'Pay to (₹)',
                optional: true,
                controller: _c['salary_max'],
                keyboard: TextInputType.number,
                maxLength: 7,
              ),
            ),
          ],
        ),
        Text(
          _role == 'locum'
              ? 'Locum pay is per day; other roles per month.'
              : 'Pay is per month. Leave empty to say "Pay at interview".',
          style: T.small,
        ),
        const Gap(14),
        Field(label: 'About the role', controller: _c['description'], maxLength: 1000, maxLines: 4),
        Field(
          label: 'Day to day',
          optional: true,
          controller: _c['day_to_day'],
          maxLines: 3,
          help: 'One point per line.',
        ),
        Field(
          label: 'What you need',
          optional: true,
          controller: _c['requirements'],
          maxLines: 3,
          help: 'One point per line.',
        ),
        Field(
          label: 'What you get',
          optional: true,
          controller: _c['benefits'],
          maxLines: 3,
          help: 'One point per line.',
        ),
        ErrorBox(_error),
        Btn(
          _j == null ? 'Post job' : 'Save changes',
          busyLabel: _j == null ? 'Posting…' : 'Saving…',
          onPressed: () async {
            setState(() => _error = null);
            try {
              await ref.read(jobsRepoProvider).post({
                'id': ?_j?['id'],
                'by': ?(_by ?? (_j == null && names.isNotEmpty ? names.keys.first : null)),
                for (final e in _c.entries) e.key: e.value.text.trim(),
                'role': _role,
                'type': _type,
                'city': _city,
                'qualification': _qual,
                'min_years': int.parse(_years),
              });
              if (context.mounted) {
                toast(context, _j == null ? 'Job posted. It runs for 30 days.' : 'Changes saved.');
                context.canPop() ? context.pop() : context.go('/jobs');
              }
            } catch (e) {
              if (mounted) setState(() => _error = ApiError.from(e).message);
            }
          },
        ),
      ],
    );
  }
}
