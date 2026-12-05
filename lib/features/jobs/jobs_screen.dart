import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/models/json.dart';
import '../../core/state.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import '../../shells/gates.dart';
import 'job_widgets.dart';
import 'jobs_repository.dart';

/// /jobs, as on the website: a headline, two doors (dentist roles, clinic team) and the featured employers.
class JobsScreen extends ConsumerWidget {
  const JobsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(jobsHomeProvider);
    final me = ref.watch(sessionProvider).value;
    final counts = home.value?['counts'] as J?;
    return TabPage(
      onRefresh: () async => ref.invalidate(jobsHomeProvider),
      children: [
        Eyebrow('FMD Jobs', color: T.accent),
        const Gap(8),
        Text("Careers in dentistry, from India's most trusted clinics.", style: T.title.copyWith(fontSize: 28, height: 1.15)),
        const Gap(10),
        Text(
          'Apply with one profile. Talk to the clinic before you decide. Every listing is free to apply to, always.',
          style: T.bodyMuted.copyWith(fontSize: 14.5),
        ),
        const Gap(16),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            children: [
              JobChip('My applications', onTap: () => context.push('/jobs/applications')),
              const SizedBox(width: 8),
              JobChip('Career profile', onTap: () => context.push('/jobs/career')),
              if (home.value?['can_post'] == true) ...[
                const SizedBox(width: 8),
                JobChip('Your listings', onTap: () => context.push('/jobs/mine')),
              ],
              if (me?.isDentist ?? false) ...[
                const SizedBox(width: 8),
                JobChip(
                  'Post a job',
                  on: true,
                  onTap: () {
                    if (requireVerified(context, me, 'post jobs')) context.push('/jobs/new');
                  },
                ),
              ],
            ],
          ),
        ),
        const Gap(22),
        _Door(
          photo: 'implant-surgery',
          kicker: 'For verified dentists',
          title: jobSpaces['dentist']!.$1,
          line: jobSpaces['dentist']!.$2,
          cta: counts == null ? 'Open roles' : '${counts['dentist']} open roles',
          onTap: () => context.push('/jobs/dentists'),
        ),
        const Gap(16),
        _Door(
          photo: 'kid-checkup',
          kicker: 'For the whole clinic',
          title: jobSpaces['team']!.$1,
          line: jobSpaces['team']!.$2,
          cta: counts == null ? 'Open roles' : '${counts['team']} open roles',
          onTap: () => context.push('/jobs/team'),
        ),
        const Gap(26),
        Text('Featured employers', style: T.cardTitle),
        const Gap(14),
        ...home.when(
          skipLoadingOnReload: true,
          loading: () => [const SkeletonList(count: 2, height: 110)],
          error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(jobsHomeProvider))],
          data: (d) => [
            LayoutBuilder(
              builder: (context, c) {
                final w = (c.maxWidth - 12) / 2;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final e in objs(d['featured']))
                      SizedBox(
                        width: w,
                        child: CardBox(
                          onTap: () => context.push('/jobs/employers/${e['id']}'),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
                          child: Column(
                            children: [
                              EmployerLogo(e, size: 56),
                              const Gap(10),
                              Text(
                                '${e['name']}',
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: T.h3.copyWith(fontSize: 13.5),
                              ),
                              const SizedBox(height: 3),
                              Text('${e['city']}', style: T.small),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// One of the two big doors: a photo with the title over it, and how many roles are open.
class _Door extends StatelessWidget {
  const _Door({
    required this.photo,
    required this.kicker,
    required this.title,
    required this.line,
    required this.cta,
    required this.onTap,
  });
  final String photo, kicker, title, line, cta;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => PressScale(
    child: Semantics(
      button: true,
      label: '$title. $cta',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: SizedBox(
            height: 300,
            child: Stack(
              fit: StackFit.expand,
              children: [
                JobPhoto(photo),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x26080A12), Color(0xE0080A12)],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        kicker.toUpperCase(),
                        style: T.eyebrow.copyWith(color: Colors.white70, letterSpacing: 1.6),
                      ),
                      const SizedBox(height: 8),
                      Text(title, style: T.title.copyWith(fontSize: 30, height: 1.05, color: Colors.white)),
                      const SizedBox(height: 8),
                      Text(line, style: T.body.copyWith(fontSize: 14, color: Colors.white.withValues(alpha: .85))),
                      const SizedBox(height: 16),
                      Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          '$cta →',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1D1D1F)),
                        ),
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
  );
}
