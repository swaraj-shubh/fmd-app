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

const _kinds = {'clinic': 'Dental clinic', 'dentist': "Dentist's practice", 'company': 'Dental company'};

/// /jobs/employers/:id: who they are, what the place looks like, and every role they have open.
class EmployerScreen extends ConsumerWidget {
  const EmployerScreen(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(employerProvider(id));
    return r.when(
      skipLoadingOnReload: true,
      loading: () => const PushedPage(title: 'Employer', children: [SkeletonList(count: 3, height: 140)]),
      error: (e, _) => PushedPage(
        title: 'Employer',
        children: [
          StateView(
            icon: 'building',
            title: "This employer isn't on FMD",
            action: Btn.small('FMD Jobs', onPressed: () => context.go('/jobs')),
          ),
        ],
      ),
      data: (d) {
        final e = d['employer'] as J;
        final photos = strs(e['photos']);
        final jobs = objs(d['jobs']);
        return PushedPage(
          title: '${e['name']}',
          children: [
            CardBox(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (photos.isNotEmpty) SizedBox(height: 170, child: JobPhoto(photos.first)),
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        EmployerLogo(e, size: 64),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 6,
                                children: [
                                  Text('${e['name']}', style: T.cardTitle.copyWith(fontSize: 20)),
                                  if (e['verified'] == true) const VerifiedMark(size: 18),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                [_kinds[e['kind']], e['city'], e['size']].whereType<Object>().join(' · '),
                                style: T.bodyMuted,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Gap(16),
            CardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('About', style: T.cardTitle),
                  const Gap(8),
                  Text(
                    '${e['about']}',
                    style: T.body.copyWith(fontSize: 15, height: 1.55, color: const Color(0xFFC9D0DF)),
                  ),
                  if (photos.length > 1) ...[
                    const Gap(14),
                    LayoutBuilder(
                      builder: (context, c) {
                        final w = (c.maxWidth - 10) / 2;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final p in photos.skip(1))
                              ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: SizedBox(width: w, height: w * 0.75, child: JobPhoto(p)),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
            const Gap(22),
            Text('Open roles', style: T.cardTitle),
            const Gap(12),
            if (jobs.isEmpty)
              CardBox(child: Text('No open roles right now.', style: T.bodyMuted))
            else
              for (final (i, j) in jobs.indexed) ...[Reveal(index: i, child: JobCard(j)), const Gap(14)],
          ],
        );
      },
    );
  }
}
