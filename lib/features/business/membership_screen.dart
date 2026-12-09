import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/models/json.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import 'business_repository.dart';

/// Plans and membership, as on the website. Demo: no real payment is taken.
class MembershipScreen extends ConsumerWidget {
  const MembershipScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(plansProvider);
    return PushedPage(
      title: 'Membership',
      children: r.when(
        skipLoadingOnReload: true,
        loading: () => [const SkeletonList(count: 3, height: 160)],
        error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(plansProvider))],
        data: (d) {
          final current = d['membership'] as J?;
          final kind = d['kind'] as String;
          final plans = objs(d['plans']);
          final currentPlan = plans.where((p) => p['id'] == current?['plan']).firstOrNull;
          return [
            Row(
              children: [
                Text('Plans', style: T.title),
                const SizedBox(width: 10),
                const Pill('Demo · no real payments', color: T.muted),
              ],
            ),
            const Gap(6),
            Text(
              'Patients use FMD free. Memberships for dentists, students and companies are yearly, with GST shown '
              'before you pay. A membership never changes where anyone appears in search.',
              style: T.bodyMuted,
            ),
            const Gap(16),
            CardBox(
              edge: current != null ? T.ok : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(currentPlan?['name'] as String? ?? 'Free account', style: T.cardTitle),
                  const Gap(4),
                  Text(
                    current == null
                        ? 'Nothing to pay.'
                        : 'Active until ${fmtDateIso(current['until'] as String)}${current['renews'] == false ? ' · renewal off' : ' · renews yearly'}',
                    style: T.bodyMuted,
                  ),
                ],
              ),
            ),
            const Gap(16),
            for (final p in plans) _PlanCard(p, kind: kind, current: current?['plan'] == p['id']),
            if (objs(d['payments']).isNotEmpty) ...[
              const SectionTitle('Payments'),
              for (final x in objs(d['payments']))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${x['plan']} · ${rupees(x['total'] as int)}', style: T.body),
                  subtitle: Text(
                    '${x['invoice']} · ${fmtDateIso(x['at'] as String)} · demo, not charged',
                    style: T.small,
                  ),
                ),
            ],
          ];
        },
      ),
    );
  }
}

class _PlanCard extends ConsumerWidget {
  const _PlanCard(this.p, {required this.kind, required this.current});
  final J p;
  final String kind;
  final bool current;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final yearly = p['yearly'] as int;
    final fits = p['id'] == kind || (p['id'] == 'dentist' && kind == 'dentist');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CardBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p['name'] as String, style: T.h3),
            const Gap(6),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: yearly == 0 ? 'Free' : rupees(yearly), style: T.title.copyWith(fontSize: 24)),
                  if (yearly > 0) TextSpan(text: ' a year + GST', style: T.bodyMuted),
                ],
              ),
            ),
            if (yearly > 0)
              Text(
                '${rupees(yearly)} + ${rupees(p['gst'] as int)} GST (18%) = ${rupees(p['total'] as int)}. Renews yearly; you can turn that off.',
                style: T.small,
              ),
            const Gap(10),
            for (final f in (p['features'] as List).cast<String>())
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    const FmdIcon('check', size: 15, color: T.ok),
                    const SizedBox(width: 8),
                    Expanded(child: Text(f, style: T.body)),
                  ],
                ),
              ),
            Text(p['note'] as String, style: T.small),
            if (yearly > 0 && fits && !current) ...[
              const Gap(12),
              Btn('Get ${p['name']} · ${rupees(p['total'] as int)}', onPressed: () => _checkout(context, ref)),
            ],
            if (current) ...[const Gap(10), const Pill('Your plan', color: T.ok, icon: 'check')],
          ],
        ),
      ),
    );
  }

  Future<void> _checkout(BuildContext context, WidgetRef ref) async {
    try {
      final repo = ref.read(businessRepoProvider);
      final order = await repo.checkout(p['id'] as String);
      if (context.mounted) await context.push('/pay/$order');
      await repo.refreshAfterPay();
    } catch (e) {
      if (context.mounted) toast(context, ApiError.from(e).message);
    }
  }
}
