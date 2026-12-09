import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../app/config.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../business/business_repository.dart' show rupees;
import '../../payments/data/payments_repository.dart';
import '../../payments/ui/payments_screen.dart' show statusOf;
import '../data/booking_repository.dart';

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
        toast(context, r.payment?.refund != null ? 'Cancelled. ${rupees(r.payment!.refund!.amount)} refund started.' : 'Appointment cancelled');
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
            Field(label: 'Note for the dentist', controller: c, maxLines: 3, maxLength: 300, optional: true, hint: 'Symptoms, anything to know'),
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
      error: (e, _) => PushedPage(title: 'Appointment', children: [ErrorView(e, onRetry: () => ref.invalidate(appointmentProvider(id)))]),
      data: (a) => _body(context, ref, a),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, Appointment a) {
    final pay = a.payment;
    final dr = rules.drName(a.dentistName);
    final address = [a.clinicName, a.clinicAddress ?? a.clinicArea].where((e) => e != null && e.isNotEmpty).join(', ');
    final until = a.startsAt.difference(DateTime.now());
    final soon = a.open && !until.isNegative
        ? (until.inDays >= 1 ? 'In ${until.inDays} day${until.inDays == 1 ? '' : 's'}' : until.inHours >= 1 ? 'In ${until.inHours} hours' : 'In ${until.inMinutes} minutes')
        : null;
    final statusColor = switch (a.status) {
      'confirmed' || 'completed' => T.ok,
      'requested' => T.info,
      _ => T.muted,
    };
    final payLabel = pay == null ? null : statusOf(pay.status);
    return PushedPage(
      title: 'Appointment',
      actions: [
        if (a.open)
          RoundIconButton('share', label: 'Share details', onTap: () async {
            await Clipboard.setData(ClipboardData(text: 'Appointment ${a.bookingRef}\n$dr · ${visitTypes[a.reason]?.$1 ?? a.reason}\n${fmtDay(a.date)}, ${fmtTime(a.time)}\n$address'));
            if (context.mounted) toast(context, 'Details copied');
          }),
      ],
      bottom: _actions(context, ref, a),
      children: [
        CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Pill(a.statusLabel, color: statusColor),
                  if (soon != null) ...[const SizedBox(width: 8), Text(soon, style: T.small)],
                  const Spacer(),
                  Text(a.bookingRef, style: T.small),
                ],
              ),
              const Gap(10),
              Text(fmtDay(a.date), style: T.title.copyWith(fontSize: 24)),
              Text(fmtTime(a.time), style: T.h3.copyWith(color: T.accent)),
              const Gap(4),
              Text(visitTypes[a.reason]?.$1 ?? a.reason, style: T.bodyMuted),
            ],
          ),
        ),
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
                if (a.clinicAddress != null || a.clinicArea != null) Text(a.clinicAddress ?? a.clinicArea!, style: T.bodyMuted),
                const Gap(10),
                Btn.small('Copy address', icon: 'copy', kind: BtnKind.secondary, onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: address));
                  if (context.mounted) toast(context, 'Address copied');
                }),
              ],
            ),
          ),
        ],
        SectionTitle('Visit details', trailing: a.open ? LinkText('Edit', onTap: () => _editNote(context, ref, a)) : null),
        CardBox(
          child: Column(
            children: [
              InfoRow('Visit type', visitTypes[a.reason]?.$1 ?? a.reason),
              InfoRow('Note', a.note ?? 'None'),
              InfoRow('Booked on', a.createdAt == null ? null : _stamp(a.createdAt!)),
            ],
          ),
        ),
        if (pay != null) ...[
          const SectionTitle('Payment'),
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(a.fee == 0 ? 'No fee listed' : 'Consultation fee', style: T.bodyMuted)),
                    if (a.fee > 0) Text(rupees(a.fee), style: T.cardTitle),
                  ],
                ),
                const Gap(8),
                if (payLabel != null && a.fee > 0) Pill(payLabel.$1, color: payLabel.$2),
                if (pay.paid) ...[
                  const Gap(8),
                  InfoRow('Paid with', pay.method),
                  InfoRow('Payment ID', pay.paymentId),
                  if (pay.refund != null) InfoRow('Refund', '${rupees(pay.refund!.amount)} (${pay.refund!.percent}%)'),
                  if (pay.refund != null) Text(pay.refund!.eta, style: T.small),
                  const Gap(8),
                  Btn.small('View receipt', kind: BtnKind.secondary, onPressed: () => context.push('/payments/${pay.orderId}')),
                ] else if (pay.status == 'pay_at_clinic')
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text('You will pay at the clinic.', style: T.small)),
                if (pay.canPay) ...[
                  const Gap(10),
                  Btn(pay.status == 'unpaid' ? 'Pay ${rupees(a.fee)} now' : 'Pay ${rupees(a.fee)} online instead', onPressed: () => _payNow(context, ref, 'consultation')),
                  const Gap(6),
                  Text(
                    pay.status == 'unpaid' ? 'Your visit is confirmed once the payment is done.' : 'Optional. You can still pay at the clinic.',
                    style: T.small,
                  ),
                ],
              ],
            ),
          ),
        ],
        if (a.bill != null) ..._bill(context, ref, a, a.bill!),
        const SectionTitle('History'),
        CardBox(
          child: Column(
            children: [
              for (final (i, e) in a.events.reversed.toList().indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(top: 5, right: 12),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: i == 0 ? T.accent : T.border),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_eventTitle(e.kind), style: T.label),
                            if (e.note != null) Text(e.note!, style: T.small),
                          ],
                        ),
                      ),
                      Text(_stamp(e.at), style: T.small),
                    ],
                  ),
                ),
            ],
          ),
        ),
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

  List<Widget> _bill(BuildContext context, WidgetRef ref, Appointment a, Bill b) => [
    const SectionTitle('Treatment bill'),
    CardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in b.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [Expanded(child: Text(l.label, style: T.bodyMuted)), Text(rupees(l.amount), style: T.body)]),
            ),
          if (b.credit > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [const Expanded(child: Text('Consultation fee already paid', style: TextStyle(color: T.muted))), Text('−${rupees(b.credit)}', style: T.body)]),
            ),
          const Divider(height: 20, color: T.border),
          Row(children: [const Expanded(child: Text('To pay', style: TextStyle(color: T.fg, fontWeight: FontWeight.w700))), Text(rupees(b.total), style: T.title.copyWith(fontSize: 20))]),
          const Gap(6),
          Text(b.note, style: T.small),
          const Gap(10),
          if (b.paid) ...[
            Pill('Paid${b.method == null ? '' : ' · ${b.method}'}', color: T.ok),
            const Gap(8),
            Btn.small('View receipt', kind: BtnKind.secondary, onPressed: () => context.push('/payments/${b.orderId}')),
          ] else ...[
            Btn('Pay ${rupees(b.total)}', onPressed: () => _payNow(context, ref, 'treatment')),
            if (b.total >= 3000) ...[
              const Gap(6),
              Text('Choose no-cost EMI with SaveIN at checkout: from ${rupees((b.total / 12).ceil())} a month.', style: T.small),
            ],
          ],
        ],
      ),
    ),
  ];

  Widget? _actions(BuildContext context, WidgetRef ref, Appointment a) {
    if (a.open) {
      return Row(
        children: [
          Expanded(child: Btn('Reschedule', kind: BtnKind.secondary, onPressed: () => context.push('/book/${a.publicId}?appt=${a.id}'))),
          const SizedBox(width: 10),
          Expanded(child: Btn('Cancel', kind: BtnKind.danger, onPressed: () => _cancel(context, ref, a))),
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
