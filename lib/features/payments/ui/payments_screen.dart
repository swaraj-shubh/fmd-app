import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/fx.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ticket.dart';
import '../../../core/widgets/ui.dart';
import '../../business/business_repository.dart' show rupees;
import '../data/payments_repository.dart';
import 'pay_forms.dart';

String _when(DateTime? d) => d == null ? '' : DateFormat('d MMM yyyy, h:mm a').format(d.toLocal());

(String, Color) statusOf(String s) => switch (s) {
  'paid' => ('Paid', T.ok),
  'refunded' => ('Refunded', T.info),
  'partially_refunded' => ('Part refunded', T.info),
  'pay_at_clinic' => ('Pay at clinic', T.muted),
  'unpaid' => ('Unpaid', T.warning),
  'free' => ('No fee', T.muted),
  _ => (s, T.muted),
};

/// Everything you have paid, with refunds, newest first.
class PaymentsScreen extends ConsumerWidget {
  const PaymentsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(paymentsProvider);
    return PushedPage(
      title: 'Payments',
      children: [
        list.when(
          loading: () => const SkeletonList(count: 3),
          error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(paymentsProvider)),
          data: (rows) => rows.isEmpty
              ? const StateView(
                  icon: 'wallet',
                  title: 'No payments yet',
                  body: 'When you pay a consultation fee, a treatment bill or a membership online, it shows up here with its receipt.',
                )
              : Column(
                  children: [
                    _Summary(rows),
                    const Gap(14),
                    for (final p in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: CardBox(
                          onTap: () => context.push('/payments/${p.orderId}'),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                margin: const EdgeInsets.only(right: 12),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: statusOf(p.status).$2.withValues(alpha: .14),
                                ),
                                child: Center(
                                  child: FmdIcon(
                                    p.kind == 'membership'
                                        ? 'shield'
                                        : p.kind == 'treatment'
                                        ? 'tooth'
                                        : 'cal',
                                    size: 19,
                                    color: statusOf(p.status).$2,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.description,
                                      style: T.cardTitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const Gap(3),
                                    Text(
                                      '${_when(p.paidAt)}${p.methodLabel == null ? '' : ' · ${p.methodLabel}'}',
                                      style: T.small,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(rupees(p.amount), style: T.cardTitle),
                                  const Gap(4),
                                  Pill(statusOf(p.status).$1, color: statusOf(p.status).$2),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// The receipt: what was paid, how, the refund and (for a SaveIN EMI) the whole instalment schedule.
class ReceiptScreen extends ConsumerWidget {
  const ReceiptScreen(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(receiptProvider(id));
    return PushedPage(
      title: 'Receipt',
      children: [
        r.when(
          loading: () => const SkeletonList(count: 3),
          error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(receiptProvider(id))),
          data: (o) {
            final (label, color) = statusOf(o.status == 'created' ? 'unpaid' : o.status);
            final emi = o.emi;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RiseIn(child: _Ticket(o, label, color)),
                const SectionTitle('Breakdown'),
                CardBox(
                  child: Column(
                    children: [
                      for (final l in o.breakdown)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(child: Text(l.label, style: T.bodyMuted)),
                              Text(l.amount < 0 ? '−${rupees(-l.amount)}' : rupees(l.amount), style: T.body),
                            ],
                          ),
                        ),
                      const Divider(height: 20, color: T.border),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Total',
                              style: TextStyle(color: T.fg, fontWeight: FontWeight.w700),
                            ),
                          ),
                          Text(rupees(o.amount), style: T.cardTitle),
                        ],
                      ),
                    ],
                  ),
                ),
                if (o.refunds.isNotEmpty) ...[
                  const SectionTitle('Refund'),
                  for (final f in o.refunds)
                    CardBox(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text('${rupees(f.amount)} refunded (${f.percent}%)', style: T.cardTitle)),
                              const Pill('Processed', color: T.info),
                            ],
                          ),
                          const Gap(4),
                          Text(f.reason, style: T.bodyMuted),
                          const Gap(4),
                          Text(f.eta, style: T.small),
                          const Gap(6),
                          Text('Refund ID ${f.id} · ${_when(f.createdAt)}', style: T.small),
                        ],
                      ),
                    ),
                ],
                if (emi != null) ...[
                  const SectionTitle('SaveIN no-cost EMI'),
                  CardBox(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text('${rupees(emi.perMonth)} × ${emi.months} months', style: T.cardTitle)),
                            const Pill('0% interest', color: saveinGreen),
                          ],
                        ),
                        Text('Loan ${emi.loanRef} · on ${emi.card}', style: T.small),
                        const Divider(height: 20, color: T.border),
                        for (final i in emi.schedule)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                SizedBox(width: 26, child: Text('${i.no}', style: T.small)),
                                Expanded(
                                  child: Text(
                                    DateFormat('d MMM yyyy').format(DateTime.parse(i.due)),
                                    style: T.bodyMuted,
                                  ),
                                ),
                                Text(rupees(i.amount), style: T.body),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Notice(
                    'Instalments are charged to your card by SaveIN on the due dates. No interest, no processing fee.',
                    icon: 'info',
                  ),
                ],
                const Gap(14),
                Btn.secondary(
                  'Copy payment details',
                  icon: 'copy',
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(
                        text:
                            'FMD receipt ${o.receiptNo ?? ''}\n${o.description}\n${rupees(o.amount)} via ${o.methodLabel}\nPayment ${o.paymentId}\nOrder ${o.orderId}',
                      ),
                    );
                    if (context.mounted) toast(context, 'Receipt copied');
                  },
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// The receipt as a ticket: the picture header with the amount, a dashed tear line, the details and a barcode.
class _Ticket extends StatelessWidget {
  const _Ticket(this.o, this.label, this.color);
  final PayOrder o;
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => TicketCard(
    code: o.receiptNo,
    header: HeroBanner(
      tint: color,
      radius: 0,
      glow: false,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('FMD RECEIPT', style: T.eyebrow.copyWith(color: Colors.white70)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99)),
                child: Text(
                  label.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .5,
                  ),
                ),
              ),
            ],
          ),
          const Gap(8),
          CountUp(
            o.amount,
            format: rupees,
            style: T.title.copyWith(fontSize: 38, color: Colors.white),
          ),
          const Gap(2),
          Text(o.description, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
        ],
      ),
    ),
    rows: [
      InfoRow('Receipt no.', o.receiptNo),
      InfoRow('Paid on', _when(o.paidAt)),
      InfoRow('Paid with', o.methodLabel),
      InfoRow('Payment ID', o.paymentId),
      InfoRow('Order ID', o.orderId),
      InfoRow('Billed to', o.billedName),
    ],
  );
}

/// The top of the history: what you have paid and got back, over the FMD picture.
class _Summary extends StatelessWidget {
  const _Summary(this.rows);
  final List<PaymentRow> rows;
  @override
  Widget build(BuildContext context) {
    final paid = rows.fold<num>(0, (s, r) => s + r.amount);
    final back = rows.fold<num>(0, (s, r) => s + r.refunded);
    return HeroBanner(
      tint: T.ok,
      trailing: const ShieldMascot(height: 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('YOU HAVE PAID', style: T.eyebrow.copyWith(color: Colors.white70)),
          const Gap(4),
          CountUp(
            paid - back,
            format: rupees,
            style: T.title.copyWith(fontSize: 38, color: Colors.white),
          ),
          const Gap(4),
          Padding(
            padding: const EdgeInsets.only(right: 90),
            child: Text(
              '${rows.length} payment${rows.length == 1 ? '' : 's'}${back > 0 ? ' · ${rupees(back)} refunded' : ''}. Every receipt is saved here.',
              style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
