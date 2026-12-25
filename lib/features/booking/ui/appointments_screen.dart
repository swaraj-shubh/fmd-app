import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/widgets/fx.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../payments/ui/payments_screen.dart' show statusOf;
import '../data/booking_repository.dart';
import 'status_colors.dart';

/// My appointments (the website's /appointments): Upcoming | Past, with cancel.
class AppointmentsScreen extends ConsumerStatefulWidget {
  const AppointmentsScreen({super.key});
  @override
  ConsumerState<AppointmentsScreen> createState() => _AppointmentsScreenState();
}

class _AppointmentsScreenState extends ConsumerState<AppointmentsScreen> {
  int _tab = 0;
  final _pages = PageController();

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// One page of the swipe: its own list, pulled down to refresh. Drag sideways and the next page follows your finger.
  Widget _page(List<Appointment> list, {required bool upcoming}) => RefreshIndicator(
    onRefresh: () async => ref.invalidate(appointmentsProvider),
    color: T.accent,
    backgroundColor: T.surface,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(T.pad, 14, T.pad, dockClearance),
      children: [
        if (list.isEmpty)
          StateView(
            icon: 'cal',
            title: upcoming ? 'No upcoming appointments' : 'Nothing here yet',
            action: upcoming
                ? Btn.small('Find a dentist', kind: BtnKind.primary, onPressed: () => context.go('/find'))
                : null,
          ),
        for (final (i, a) in list.indexed)
          RiseIn(
            delay: Duration(milliseconds: 40 * i),
            child: Padding(padding: const EdgeInsets.only(bottom: 12), child: _ApptCard(a)),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(appointmentsProvider);
    final all = r.value;
    final upcoming = (all ?? const <Appointment>[]).where((a) => a.upcoming).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final past = (all ?? const <Appointment>[]).where((a) => !a.upcoming).toList();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pad, 12, T.pad, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Heading(
                    'My appointments',
                    sub: 'Tap a visit to manage it, pay or see its history. Swipe to switch between Upcoming and Past.',
                  ),
                  Btn.small(
                    'Payments and receipts',
                    icon: 'wallet',
                    kind: BtnKind.secondary,
                    onPressed: () => context.push('/payments'),
                  ),
                  const Gap(12),
                  if (all != null)
                    Segmented(
                      tabs: ['Upcoming (${upcoming.length})', 'Past (${past.length})'],
                      index: _tab,
                      onChanged: (i) => _pages.animateToPage(
                        i,
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: all == null
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(T.pad, 14, T.pad, dockClearance),
                      children: [
                        if (r.hasError)
                          ErrorView(r.error!, onRetry: () => ref.invalidate(appointmentsProvider))
                        else
                          const SkeletonList(count: 2, height: 110),
                      ],
                    )
                  : PageView(
                      controller: _pages,
                      onPageChanged: (i) => setState(() => _tab = i),
                      children: [_page(upcoming, upcoming: true), _page(past, upcoming: false)],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ApptCard extends StatelessWidget {
  const _ApptCard(this.a);
  final Appointment a;
  @override
  Widget build(BuildContext context) {
    final color = statusColor(a.status);
    final d = DateTime.parse(a.date);
    final until = a.startsAt.difference(DateTime.now());
    final soon = a.open && !until.isNegative
        ? (until.inDays >= 1
              ? 'In ${until.inDays} day${until.inDays == 1 ? '' : 's'}'
              : until.inHours >= 1
              ? 'In ${until.inHours} hours'
              : 'In ${until.inMinutes} min')
        : null;
    final pay = a.payment;
    final awaiting = pay?.status == 'unpaid';
    final paid = pay?.paid == true;
    return Container(
      decoration: BoxDecoration(
        color: T.surface,
        borderRadius: BorderRadius.circular(T.radius),
        border: Border.all(color: awaiting ? T.warning.withValues(alpha: .55) : T.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => context.push('/appointments/${a.id}'),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: color),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 0, 14),
                  child: Container(
                    width: 58,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          ['', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'][d.weekday],
                          style: TextStyle(
                            color: color,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: .8,
                          ),
                        ),
                        Text('${d.day}', style: T.title.copyWith(fontSize: 26, height: 1.1)),
                        Text(
                          [
                            '',
                            'Jan',
                            'Feb',
                            'Mar',
                            'Apr',
                            'May',
                            'Jun',
                            'Jul',
                            'Aug',
                            'Sep',
                            'Oct',
                            'Nov',
                            'Dec',
                          ][d.month],
                          style: T.small.copyWith(fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(fmtTime(a.time), style: T.h3.copyWith(fontSize: 17))),
                            Pill(a.statusLabel, color: color),
                          ],
                        ),
                        const Gap(3),
                        Text(
                          '${visitTypes[a.reason]?.$1 ?? a.reason} · ${rules.drName(a.dentistName)}',
                          style: T.bodyMuted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (a.clinicName != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Row(
                              children: [
                                const FmdIcon('pin', size: 12, color: T.muted),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    [a.clinicName, a.clinicArea].where((e) => e != null && e.isNotEmpty).join(', '),
                                    style: T.small,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const Gap(10),
                        Row(
                          children: [
                            if (awaiting)
                              const Pill('Pay to confirm', color: T.warning, icon: 'clock')
                            else if (paid)
                              Pill(
                                pay!.status == 'paid' ? 'Paid online' : statusOf(pay.status).$1,
                                color: pay.status == 'paid' ? T.ok : T.info,
                                icon: 'check',
                              )
                            else if (pay != null && pay.status == 'pay_at_clinic')
                              Pill('Pay at clinic', color: T.muted),
                            if (soon != null && !awaiting) ...[
                              const SizedBox(width: 8),
                              Text(
                                soon,
                                style: T.small.copyWith(color: T.fg, fontWeight: FontWeight.w600),
                              ),
                            ],
                            const Spacer(),
                            const FmdIcon('chev', size: 15, color: T.accent),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
