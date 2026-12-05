import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/models/json.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import '../../core/widgets/motion.dart';
import 'job_widgets.dart';
import 'jobs_repository.dart';

/// /jobs/applications: every job you applied to and where it stands.
class ApplicationsScreen extends ConsumerWidget {
  const ApplicationsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(myApplicationsProvider);
    return PushedPage(
      title: 'Your applications',
      children: [
        ...r.when(
          skipLoadingOnReload: true,
          loading: () => [const SkeletonList(count: 3, height: 84)],
          error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(myApplicationsProvider))],
          data: (items) => items.isEmpty
              ? [
                  StateView(
                    icon: 'brief',
                    title: "You haven't applied anywhere yet",
                    action: Btn.small('Browse jobs', onPressed: () => context.go('/jobs')),
                  ),
                ]
              : [
                  for (final (i, a) in items.indexed) ...[Reveal(index: i, child: _Row(a)), const Gap(12)],
                ],
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.a);
  final J a;
  @override
  Widget build(BuildContext context) {
    final j = a['job'] as J;
    final e = j['employer'] as J;
    final status = '${a['status']}';
    return CardBox(
      onTap: () => context.push('/jobs/${j['id']}'),
      child: Row(
        children: [
          EmployerLogo(e, size: 48, dark: j['space'] == 'dentist'),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${j['title']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.h3.copyWith(fontSize: 15.5),
                ),
                Text(
                  '${e['name']} · applied ${postedAgo(a['at'] as String).toLowerCase()}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: T.bodyMuted.copyWith(fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Pill(applicationLabels[status] ?? status, color: applicationColor(status)),
        ],
      ),
    );
  }
}
