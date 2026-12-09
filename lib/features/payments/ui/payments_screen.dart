import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/scaffolds.dart';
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
                    for (final p in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: CardBox(
                          onTap: () => context.push('/payments/${p.orderId}'),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(p.description, style: T.cardTitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                                    const Gap(3),
                                    Text('${_when(p.paidAt)}${p.methodLabel == null ? '' : ' · ${p.methodLabel}'}', style: T.small),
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
                CardBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [Text('FMD', style: T.eyebrow), const Spacer(), Pill(label, color: color)]),
                      const Gap(8),
                      Text(rupees(o.amount), style: T.title.copyWith(fontSize: 30)),
                      Text(o.description, style: T.bodyMuted),
                      const Divider(height: 26, color: T.border),
                      InfoRow('Receipt no.', o.receiptNo),
                      InfoRow('Paid on', _when(o.paidAt)),
                      InfoRow('Paid with', o.methodLabel),
                      InfoRow('Payment ID', o.paymentId),
                      InfoRow('Order ID', o.orderId),
                      InfoRow('Billed to', o.billedName),
                    ],
                  ),
                ),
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
                          const Expanded(child: Text('Total', style: TextStyle(color: T.fg, fontWeight: FontWeight.w700))),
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
                                Expanded(child: Text(DateFormat('d MMM yyyy').format(DateTime.parse(i.due)), style: T.bodyMuted)),
                                Text(rupees(i.amount), style: T.body),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Notice('Instalments are charged to your card by SaveIN on the due dates. No interest, no processing fee.', icon: 'info'),
                ],
                const Gap(14),
                Btn.secondary('Copy payment details', icon: 'copy', onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(
                      text: 'FMD receipt ${o.receiptNo ?? ''}\n${o.description}\n${rupees(o.amount)} via ${o.methodLabel}\nPayment ${o.paymentId}\nOrder ${o.orderId}',
                    ),
                  );
                  if (context.mounted) toast(context, 'Receipt copied');
                }),
              ],
            );
          },
        ),
      ],
    );
  }
}
