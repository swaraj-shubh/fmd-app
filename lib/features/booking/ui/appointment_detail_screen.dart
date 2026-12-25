import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../app/config.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ticket.dart';
import '../../../core/widgets/ui.dart';
import '../../business/business_repository.dart' show rupees;
import '../../payments/data/payments_repository.dart';
import '../data/booking_repository.dart';
import 'status_colors.dart';

String _stamp(DateTime d) => DateFormat('d MMM, h:mm a').format(d.toLocal());

/// One appointment, everything on it: when and where, who, how it is paid, the bill, its history, and the things you can
/// do with it (pay, change the note, reschedule, cancel with the refund shown first, share, book again).
class AppointmentDetailScreen extends ConsumerWidget {
  const AppointmentDetailScreen(this.id, {super.key});
  final String id;

  Future<void> _run(BuildContext context, Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (context.mounted) toast(context, ApiError.from(e).message);
    }
  }

  Future<void> _payNow(BuildContext context, WidgetRef ref, String kind) async {
    try {
      final o = await ref.read(paymentsRepoProvider).createOrder(kind, id);
      if (context.mounted) await context.push('/pay/${o.orderId}');
      ref.invalidate(appointmentProvider(id));
    } catch (e) {
      if (context.mounted) toast(context, ApiError.from(e).message);
    }
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref, Appointment a) async {
    final paid = a.payment?.paid == true && a.payment?.status == 'paid';
    final ok = await confirm(
      context,
      title: 'Cancel this appointment?',
      body: paid
          ? '${a.policyText}.${a.refundAmount > 0 ? ' ${rupees(a.refundAmount)} goes back to ${a.payment!.method ?? 'your payment method'}.' : ' You will not get the ${rupees(a.fee)} back.'}'
          : '${rules.drName(a.dentistName)}, ${fmtDay(a.date)} at ${fmtTime(a.time)}. Nothing has been paid, so nothing is charged.',
      ok: 'Cancel it',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    await _run(context, () async {
      final r = await ref.read(bookingRepoProvider).cancel(a.id);
      if (context.mounted) {
        toast(
          context,
          r.payment?.refund != null
              ? 'Cancelled. ${rupees(r.payment!.refund!.amount)} refund started.'
              : 'Appointment cancelled',
        );
      }
    });
  }

  Future<void> _editNote(BuildContext context, WidgetRef ref, Appointment a) async {
    final c = TextEditingController(text: a.note ?? '');
    final reason = ValueNotifier<String>(a.reason);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: T.surface,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(T.pad, T.pad, T.pad, T.pad + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Visit details', style: T.h3),
            const Gap(12),
            ValueListenableBuilder(
              valueListenable: reason,
              builder: (_, v, _) => SelectField<String>(
                label: 'What is the visit for?',
                items: {for (final e in visitTypes.entries) e.key: e.value.$1},
                value: v,
                onChanged: (x) => reason.value = x ?? v,
              ),
            ),
            Field(
              label: 'Note for the dentist',
              controller: c,
              maxLines: 3,
              maxLength: 300,
              optional: true,
              hint: 'Symptoms, anything to know',
            ),
            Btn('Save', onPressed: () => Navigator.pop(ctx, true)),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(context, () => ref.read(bookingRepoProvider).update(a.id, note: c.text, reason: reason.value));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(appointmentProvider(id));
    return r.when(
      loading: () => const PushedPage(title: 'Appointment', children: [SkeletonList(count: 3, height: 120)]),
      error: (e, _) => PushedPage(
        title: 'Appointment',
        children: [ErrorView(e, onRetry: () => ref.invalidate(appointmentProvider(id)))],
      ),
      data: (a) => _body(context, ref, a),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, Appointment a) {
    final pay = a.payment;
    final dr = rules.drName(a.dentistName);
    final address = [a.clinicName, a.clinicAddress ?? a.clinicArea].where((e) => e != null && e.isNotEmpty).join(', ');
    final until = a.startsAt.difference(DateTime.now());
    final soon = a.open && !until.isNegative
        ? (until.inDays >= 1
              ? 'In ${until.inDays} day${until.inDays == 1 ? '' : 's'}'
              : until.inHours >= 1
              ? 'In ${until.inHours} hours'
              : 'In ${until.inMinutes} minutes')
        : null;
    return PushedPage(
      title: 'Appointment',
      bottom: _actions(context, ref, a),
      children: [
        _ApptHero(a, soon),
        const Gap(12),
        Row(
          children: [
            _Quick(
              'copy',
              'Copy address',
              a.clinicName == null
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: address));
                      if (context.mounted) toast(context, 'Address copied');
                    },
            ),
            _Quick('share', 'Share', () async {
              // the phone's own share sheet: WhatsApp, Messages, Mail, anything installed
              await SharePlus.instance.share(
                ShareParams(
                  subject: 'My dentist appointment ${a.bookingRef}',
                  text:
                      'My dentist appointment on FMD\n$dr · ${visitTypes[a.reason]?.$1 ?? a.reason}\n${fmtDay(a.date)}, ${fmtTime(a.time)}\n$address\nRef ${a.bookingRef}',
                ),
              );
            }),
            _Quick('edit', 'Edit note', a.open && a.canEdit ? () => _editNote(context, ref, a) : null),
            _Quick('user', 'Dentist', () => context.push('/dentists/${a.publicId}')),
          ],
        ),
        const Gap(8),
        const SectionTitle('Dentist'),
        CardBox(
          onTap: () => context.push('/dentists/${a.publicId}'),
          child: Row(
            children: [
              Avatar(name: a.dentistName, size: 44),
              const SizedBox(width: 12),
              Expanded(child: Text(dr, style: T.cardTitle)),
              const FmdIcon('chev', size: 16, color: T.muted),
            ],
          ),
        ),
        if (a.clinicName != null) ...[
          const SectionTitle('Clinic'),
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.clinicName!, style: T.cardTitle),
                if (a.clinicAddress != null || a.clinicArea != null)
                  Text(a.clinicAddress ?? a.clinicArea!, style: T.bodyMuted),
                const Gap(10),
                Btn.small(
                  'Copy address',
                  icon: 'copy',
                  kind: BtnKind.secondary,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: address));
                    if (context.mounted) toast(context, 'Address copied');
                  },
                ),
              ],
            ),
          ),
        ],
        SectionTitle(
          'Visit details',
          trailing: a.open && a.canEdit ? LinkText('Edit', onTap: () => _editNote(context, ref, a)) : null,
        ),
        CardBox(
          child: Column(
            children: [
              InfoRow('Visit type', visitTypes[a.reason]?.$1 ?? a.reason),
              InfoRow('Note', a.note ?? 'None'),
              if (a.createdAt != null) InfoRow('Booked on', _stamp(a.createdAt!)),
            ],
          ),
        ),
        if (pay != null && (a.fee > 0 || pay.paid)) ...[const SectionTitle('Payment'), _payCard(context, ref, a, pay)],
        if (a.bill != null) ..._bill(context, ref, a, a.bill!),
        if (a.events.isNotEmpty) ...[
          const SectionTitle('History'),
          CardBox(
            child: Column(
              children: [
                for (final (i, e) in a.events.reversed.toList().indexed)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 22,
                          child: Column(
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                margin: const EdgeInsets.only(top: 3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i == 0 ? T.accent : T.surface2,
                                  border: Border.all(color: i == 0 ? T.accent : T.muted, width: 1.5),
                                ),
                              ),
                              if (i < a.events.length - 1) Expanded(child: Container(width: 1.5, color: T.border)),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(_eventTitle(e.kind), style: T.label.copyWith(fontSize: 13.5)),
                                      if (e.note != null) Text(e.note!, style: T.small),
                                    ],
                                  ),
                                ),
                                Text(_stamp(e.at), style: T.small),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (Config.demo && a.open)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Btn.secondary(
              'Demo: mark visit completed',
              icon: 'check',
              onPressed: () => _run(context, () => ref.read(bookingRepoProvider).completeVisit(a.id)),
            ),
          ),
      ],
    );
  }

  Widget _payCard(BuildContext context, WidgetRef ref, Appointment a, ApptPayment pay) {
    if (pay.paid) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: T.ok.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(T.radius),
          border: Border.all(color: T.ok.withValues(alpha: .35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: T.ok.withValues(alpha: .18)),
                  child: const Center(child: FmdIcon('check', size: 19, color: T.ok)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(pay.refund != null ? 'Paid, then refunded' : 'Paid ${rupees(a.fee)}', style: T.cardTitle),
                      Text(pay.method ?? '', style: T.small),
                    ],
                  ),
                ),
                if (pay.paidAt != null) Text(_stamp(pay.paidAt!), style: T.small),
              ],
            ),
            if (pay.refund != null) ...[
              const Gap(12),
              Notice(
                '${rupees(pay.refund!.amount)} refunded (${pay.refund!.percent}%). ${pay.refund!.eta}',
                color: T.info,
                icon: 'refresh',
              ),
            ],
            const Gap(12),
            Btn.small(
              'View receipt',
              icon: 'file',
              kind: BtnKind.secondary,
              onPressed: () => context.push('/payments/${pay.orderId}'),
            ),
          ],
        ),
      );
    }
    if (pay.canPay) {
      return _PayPromo(
        title: pay.status == 'unpaid' ? 'Pay ${rupees(a.fee)} to confirm' : 'Skip the queue: pay ${rupees(a.fee)} now',
        points: const ['Confirmed the moment you pay', 'Refund if you cancel in time', 'Receipt saved in the app'],
        cta: 'Pay ${rupees(a.fee)} securely',
        urgent: pay.status == 'unpaid',
        onTap: () => _payNow(context, ref, 'consultation'),
      );
    }
    return CardBox(
      child: Row(
        children: [
          Expanded(
            child: Text(
              pay.status == 'pay_at_clinic' ? 'You will pay at the clinic.' : 'Nothing to pay.',
              style: T.bodyMuted,
            ),
          ),
          if (a.fee > 0) Text(rupees(a.fee), style: T.cardTitle),
        ],
      ),
    );
  }

  List<Widget> _bill(BuildContext context, WidgetRef ref, Appointment a, Bill b) => [
    const SectionTitle('Treatment bill'),
    CardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in b.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(child: Text(l.label, style: T.bodyMuted)),
                  Text(rupees(l.amount), style: T.body),
                ],
              ),
            ),
          if (b.credit > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Consultation fee already paid', style: TextStyle(color: T.ok)),
                  ),
                  Text('−${rupees(b.credit)}', style: const TextStyle(color: T.ok)),
                ],
              ),
            ),
          const Divider(height: 20, color: T.border),
          Row(
            children: [
              Expanded(
                child: Text(
                  b.paid ? 'Total' : 'To pay',
                  style: const TextStyle(color: T.fg, fontWeight: FontWeight.w700),
                ),
              ),
              Text(rupees(b.total), style: T.title.copyWith(fontSize: 22)),
            ],
          ),
          const Gap(6),
          Text(b.note, style: T.small),
          if (b.paid) ...[
            const Gap(12),
            Pill('Paid${b.method == null ? '' : ' · ${b.method}'}', color: T.ok, icon: 'check'),
            const Gap(10),
            Btn.small(
              'View receipt',
              icon: 'file',
              kind: BtnKind.secondary,
              onPressed: () => context.push('/payments/${b.orderId}'),
            ),
          ],
        ],
      ),
    ),
    if (!b.paid && !b.canPay)
      const Padding(
        padding: EdgeInsets.only(top: 10),
        child: Notice('Pay this at the clinic: it does not take payments in the app yet.'),
      ),
    if (!b.paid && b.canPay)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: _PayPromo(
          title: b.total >= 3000
              ? 'Pay in full or from ${rupees((b.total / 12).ceil())} a month'
              : 'Pay ${rupees(b.total)} now',
          points: [
            if (b.total >= 3000) 'No-cost EMI with SaveIN: 3 to 12 months, 0% interest',
            'Receipt saved in the app',
            'No cash to carry',
          ],
          cta: 'Pay ${rupees(b.total)}',
          urgent: false,
          onTap: () => _payNow(context, ref, 'treatment'),
        ),
      ),
  ];

  Widget? _actions(BuildContext context, WidgetRef ref, Appointment a) {
    if (a.open && !a.canCancel) return null; // booked at the desk: the clinic changes it
    if (a.open) {
      return Row(
        children: [
          Expanded(
            child: Btn(
              'Reschedule',
              kind: BtnKind.secondary,
              onPressed: () => context.push('/book/${a.publicId}?appt=${a.id}'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Btn('Cancel', kind: BtnKind.danger, onPressed: () => _cancel(context, ref, a)),
          ),
        ],
      );
    }
    return Btn('Book again', onPressed: () => context.push('/book/${a.publicId}'));
  }

  static String _eventTitle(String k) => switch (k) {
    'requested' => 'Appointment requested',
    'confirmed' => 'Confirmed',
    'paid' => 'Payment received',
    'rescheduled' => 'Rescheduled',
    'edited' => 'Details updated',
    'completed' => 'Visit completed',
    'bill' => 'Treatment bill issued',
    'bill_paid' => 'Bill paid',
    'cancelled' => 'Cancelled',
    _ => k,
  };
}

/// The top of the page: the picture, the date and time big, a colour for the state, and where the visit is on its way.
class _ApptHero extends StatelessWidget {
  const _ApptHero(this.a, this.soon);
  final Appointment a;
  final String? soon;
  @override
  Widget build(BuildContext context) {
    final color = statusColor(a.status);
    final step = switch (a.status) {
      'requested' => 0,
      'confirmed' => 1,
      'checked_in' => 2,
      'completed' => 3,
      _ => -1,
    };
    const labels = ['Requested', 'Confirmed', 'Visit', 'Done'];
    return HeroBanner(
      tint: color,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99)),
                child: Text(
                  a.statusLabel,
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
              if (soon != null) ...[
                const SizedBox(width: 10),
                Text(
                  soon!,
                  style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ],
              const Spacer(),
              Text(a.bookingRef, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
            ],
          ),
          const Gap(14),
          Text(fmtDay(a.date), style: T.title.copyWith(fontSize: 30, color: Colors.white, height: 1.1)),
          const Gap(4),
          Row(
            children: [
              const FmdIcon('clock', size: 17, color: Colors.white),
              const SizedBox(width: 7),
              Text(
                fmtTime(a.time),
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  '· ${visitTypes[a.reason]?.$1 ?? a.reason}',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (step >= 0) ...[
            const Gap(18),
            Row(
              children: [
                for (final (i, l) in labels.indexed) ...[
                  if (i > 0)
                    Expanded(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: i <= step ? 1 : 0),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => Container(
                          height: 2.5,
                          margin: const EdgeInsets.only(bottom: 18),
                          color: Color.lerp(Colors.white24, T.ok, v),
                        ),
                      ),
                    ),
                  Column(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: i <= step ? T.ok : Colors.white24),
                        child: i <= step ? const Center(child: FmdIcon('check', size: 13, color: Colors.white)) : null,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l,
                        style: TextStyle(
                          color: i <= step ? Colors.white : Colors.white60,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Quick extends StatelessWidget {
  const _Quick(this.icon, this.label, this.onTap);
  final String icon, label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Opacity(
      opacity: onTap == null ? .35 : 1,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: T.surface,
                border: Border.all(color: T.border),
              ),
              child: Center(child: FmdIcon(icon, size: 20, color: T.accent)),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: T.small.copyWith(fontSize: 11.5, color: T.fg),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
}

/// The nudge to pay online: what you get, and one big button.
class _PayPromo extends StatelessWidget {
  const _PayPromo({
    required this.title,
    required this.points,
    required this.cta,
    required this.onTap,
    required this.urgent,
  });
  final String title, cta;
  final List<String> points;
  final bool urgent;
  final Future<void> Function() onTap;
  @override
  Widget build(BuildContext context) {
    final c = urgent ? T.warning : T.accent;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(T.radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.withValues(alpha: .2), c.withValues(alpha: .05)],
        ),
        border: Border.all(color: c.withValues(alpha: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (urgent)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Pill('Waiting for your payment', color: T.warning, icon: 'clock'),
            ),
          Text(title, style: T.h3.copyWith(fontSize: 17)),
          const Gap(10),
          for (final p in points)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  const FmdIcon('check', size: 15, color: T.ok),
                  const SizedBox(width: 9),
                  Expanded(child: Text(p, style: T.bodyMuted)),
                ],
              ),
            ),
          const Gap(14),
          Btn(cta, icon: 'lock', onPressed: onTap),
          const Gap(6),
          Center(child: Text('UPI · Cards · Netbanking · Wallets · EMI', style: T.small)),
        ],
      ),
    );
  }
}
