import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../data/booking_repository.dart';

/// My appointments (the website's /appointments): Upcoming | Past, with cancel.
class AppointmentsScreen extends ConsumerStatefulWidget {
  const AppointmentsScreen({super.key});
  @override
  ConsumerState<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends ConsumerState<AppointmentsScreen> {
  int _tab = 0;

  Future<void> _cancel(Appointment a) async {
    final ok = await confirm(
      context,
      title: 'Cancel appointment',
      body: '${rules.drName(a.dentistName)}, ${fmtDay(a.date)} at ${fmtTime(a.time)}?',
      ok: 'Cancel it',
      danger: true,
    );
    if (!ok) return;
    try {
      await ref.read(bookingRepoProvider).cancel(a.id);
    } catch (e) {
      if (mounted) toast(context, ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(appointmentsProvider);
    return TabPage(
      onRefresh: () async => ref.invalidate(appointmentsProvider),
      children: [
        const Heading('My appointments', sub: 'Your visits and their status. Demo data only.'),
        ...r.when(
          loading: () => [const SkeletonList(count: 2, height: 110)],
          error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(appointmentsProvider))],
          data: (all) {
            final upcoming = all.where((a) => a.upcoming).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
            final past = all.where((a) => !a.upcoming).toList();
            final list = _tab == 0 ? upcoming : past;
            return [
              Segmented(
                tabs: ['Upcoming (${upcoming.length})', 'Past (${past.length})'],
                index: _tab,
                onChanged: (i) => setState(() => _tab = i),
              ),
              const Gap(14),
              if (list.isEmpty)
                StateView(
                  icon: 'cal',
                  title: _tab == 0 ? 'No upcoming appointments' : 'Nothing here yet',
                  action: _tab == 0
                      ? Btn.small('Find a dentist', kind: BtnKind.primary, onPressed: () => context.go('/find'))
                      : null,
                ),
              for (final a in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: CardBox(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text('${fmtDay(a.date)} · ${fmtTime(a.time)}', style: T.h3)),
                            Pill(
                              a.statusLabel,
                              color: switch (a.status) {
                                'confirmed' => T.ok,
                                'requested' => T.info,
                                _ => T.muted,
                              },
                            ),
                          ],
                        ),
                        const Gap(6),
                        Text(
                          '${visitTypes[a.reason]?.$1 ?? a.reason} with ${rules.drName(a.dentistName)}',
                          style: T.bodyMuted,
                        ),
                        if (a.clinicName != null) ...[
                          const Gap(6),
                          Row(
                            children: [
                              const FmdIcon('pin', size: 13, color: T.muted),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  [a.clinicName, a.clinicArea].where((e) => e != null && e.isNotEmpty).join(', '),
                                  style: T.small.copyWith(fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (a.note != null) Text(a.note!, style: T.small),
                        const Gap(10),
                        Wrap(
                          spacing: 8,
                          children: [
                            Btn.small('View dentist', onPressed: () => context.push('/dentists/${a.publicId}')),
                            if (a.upcoming)
                              Btn.small(
                                'Reschedule',
                                onPressed: () => context.push('/book/${a.publicId}?appt=${a.id}'),
                              ),
                            if (a.upcoming) Btn.small('Cancel', kind: BtnKind.danger, onPressed: () => _cancel(a)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ];
          },
        ),
      ],
    );
  }
}
