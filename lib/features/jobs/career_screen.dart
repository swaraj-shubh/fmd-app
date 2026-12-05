import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json.dart';
import '../../core/state.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import 'jobs_repository.dart';

/// /jobs/career: filled once, sent with every application. Employers see it as it is when you apply.
class CareerScreen extends ConsumerWidget {
  const CareerScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(careerProvider);
    return PushedPage(
      title: 'Career profile',
      children: r.when(
        skipLoadingOnReload: true,
        loading: () => [const SkeletonList(count: 3, height: 60)],
        error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(careerProvider))],
        data: (d) => [_Form(d['profile'] as J)],
      ),
    );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form(this.p);
  final J p;
  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final _c = {
    for (final k in ['name', 'headline', 'phone', 'email', 'city', 'qualifications', 'council', 'registration_no'])
      k: TextEditingController(text: '${widget.p[k] ?? ''}'),
  };
  late String? _cv = (widget.p['cv'] as J?)?['name'] as String?;
  String? _error;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dentist = ref.watch(sessionProvider).value?.isDentist ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Employers see this when you apply, as it is at that moment. A real employer never asks you to pay.',
          style: T.bodyMuted,
        ),
        const Gap(16),
        Field(label: 'Full name', controller: _c['name'], maxLength: 80),
        Field(
          label: 'Headline',
          optional: true,
          controller: _c['headline'],
          maxLength: 80,
          hint: 'e.g. General dentist, 3 years',
        ),
        Field(label: 'Phone', controller: _c['phone'], keyboard: TextInputType.phone, maxLength: 20),
        Field(label: 'Email', controller: _c['email'], keyboard: TextInputType.emailAddress, maxLength: 120),
        Field(label: 'City', controller: _c['city'], maxLength: 60),
        Field(label: 'Qualifications', controller: _c['qualifications'], maxLength: 120, hint: 'e.g. BDS, MDS'),
        if (dentist) ...[
          Field(
            label: 'Dental council',
            controller: _c['council'],
            maxLength: 80,
            hint: 'e.g. Karnataka State Dental Council',
          ),
          Field(label: 'Registration number', controller: _c['registration_no'], maxLength: 40),
        ],
        const FieldLabel('CV'),
        CardBox(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const FmdIcon('file', size: 20, color: T.muted),
              const SizedBox(width: 10),
              Expanded(child: Text(_cv ?? 'No CV yet', style: T.body)),
              Btn.small(
                _cv == null ? 'Attach' : 'Remove',
                onPressed: () => setState(() => _cv = _cv == null ? 'my-cv.pdf' : null),
              ),
            ],
          ),
        ),
        const Gap(6),
        Text('Demo: no file is uploaded; this only marks a CV as attached.', style: T.small),
        const Gap(16),
        ErrorBox(_error),
        Btn(
          'Save profile',
          busyLabel: 'Saving…',
          onPressed: () async {
            setState(() => _error = null);
            try {
              await ref.read(jobsRepoProvider).saveCareer({
                for (final e in _c.entries) e.key: e.value.text.trim(),
                'cv': _cv == null ? null : {'name': _cv, 'size': 140000},
              });
              if (context.mounted) {
                toast(context, 'Career profile saved.');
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
