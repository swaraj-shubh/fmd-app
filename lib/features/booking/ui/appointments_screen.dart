import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../payments/ui/payments_screen.dart' show statusOf;
import '../data/booking_repository.dart';

/// My appointments (the website's /appointments): Upcoming | Past, with cancel.
class AppointmentsScreen extends ConsumerStatefulWidget {
  const AppointmentsScreen({super.key});
  @override
  ConsumerState<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends ConsumerState<AppointmentsScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(appointmentsProvider);
    return TabPage(
      onRefresh: () async => ref.invalidate(appointmentsProvider),
      children: [
        const Heading('My appointments', sub: 'Tap a visit to manage it, pay or see its history. Demo data only.'),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn.small('Payments and receipts', icon: 'wallet', kind: BtnKind.secondary, onPressed: () => context.push('/payments')),
        ),
        const Gap(12),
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
                    onTap: () => context.push('/appointments/${a.id}'),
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
                        Row(
                          children: [
                            if (a.payment != null && a.payment!.status != 'free')
                              Pill(statusOf(a.payment!.status).$1, color: statusOf(a.payment!.status).$2),
                            const Spacer(),
                            Text('Manage', style: T.label.copyWith(color: T.accent)),
                            const FmdIcon('chev', size: 14, color: T.accent),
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
