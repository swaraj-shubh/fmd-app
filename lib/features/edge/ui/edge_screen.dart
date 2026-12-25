import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/format.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../data/edge_repository.dart';
import 'edge_widgets.dart';

const _steps = [
  ('You ask', 'Tell us what you need, where and when. It takes a minute.', 'edit'),
  ('We reach out', 'A coordinator gets in touch the way you prefer.', 'phone'),
  ('We find options', 'Verified dentists with real open times, picked for you.', 'search'),
  ('You decide', 'Choose one and it is booked. Nothing happens without your yes.', 'check'),
];

const _promises = [
  ('Free to ask', 'Any fee is shown to you first and is paid at the clinic.', 'rupee'),
  ('Your yes, always', 'Nothing is booked, paid or shared until you approve it.', 'check'),
  ('Only verified dentists', 'Every option is a dentist whose registration FMD has checked.', 'verified'),
  ('Your details stay with you', 'A clinic sees them only after you approve that clinic.', 'lock'),
];

const _questions = [
  (
    'Is FMD Edge for emergencies?',
    'No. For severe pain, swelling, bleeding that will not stop or an injury, call 112 or go to your nearest hospital. Edge is for planning care.',
  ),
  (
    'Who is the coordinator?',
    'A person on the FMD team. They coordinate: they find options and times. Your dentist diagnoses and treats.',
  ),
  (
    'What does it cost?',
    'Asking is free. Fees for a consultation or treatment are set by the dentist and shown to you before you choose.',
  ),
  (
    'When will someone reply?',
    'On working days, in working hours. This demo answers in seconds so you can see the whole journey.',
  ),
];

/// FMD Edge: a human coordinator finds the right dentist and arranges it. The page explains the service, shows your open
/// requests first, and starts a new one from a need (the website's /concierge). Demo only: the backend has no Edge yet.
class EdgeScreen extends ConsumerStatefulWidget {
  const EdgeScreen({super.key});
  @override
  ConsumerState<EdgeScreen> createState() => _EdgeScreenState();
}

class _EdgeScreenState extends ConsumerState<EdgeScreen> {
  Timer? _poll;
  int? _faq;

  @override
  void initState() {
    super.initState();
    // the demo coordinator works while you watch
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => ref.invalidate(edgeListProvider));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _ask([String? need]) => context.push(need == null ? '/edge/new' : '/edge/new?need=$need');

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(edgeListProvider).value ?? const <EdgeRequest>[];
    final config = ref.watch(edgeConfigProvider).value;
    final open = list.where((r) => r.open).toList();
    final past = list.where((r) => !r.open).toList();
    return PushedPage(
      title: 'FMD Edge',
      bottom: Btn('Ask FMD Edge', icon: 'plus', onPressed: _ask),
      children: [
        const Reveal(child: _Hero()),
        const Gap(22),
        if (open.isNotEmpty) ...[
          const SectionTitle('Your requests'),
          for (final (i, r) in open.indexed)
            Reveal(
              index: i,
              child: Padding(padding: const EdgeInsets.only(bottom: 10), child: _RequestCard(r)),
            ),
          const Gap(12),
        ],
        const SectionTitle('How it works'),
        const Reveal(child: _Steps()),
        const Gap(24),
        const SectionTitle('What can we help with?', sub: 'Pick one to start. You can change it on the next screen.'),
        if (config != null)
          LayoutBuilder(
            builder: (context, c) {
              final w = (c.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (i, n) in config.needs.indexed)
                    SizedBox(
                      width: w,
                      child: Reveal(
                        index: i % 4,
                        scale: .95,
                        child: _NeedCard(n, onTap: () => _ask(n.id)),
                      ),
                    ),
                ],
              );
            },
          )
        else
          const SkeletonList(count: 2, height: 90),
        const Gap(24),
        const SectionTitle('Our promise'),
        CardBox(
          padding: const EdgeInsets.symmetric(horizontal: T.pad, vertical: 6),
          child: Column(
            children: [
              for (final (i, p) in _promises.indexed) ...[
                if (i > 0) const Divider(height: 1, color: T.border),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EdgeIcon(p.$3, size: 34),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.$1, style: T.label.copyWith(fontSize: 14)),
                            const SizedBox(height: 2),
                            Text(p.$2, style: T.bodyMuted),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const Gap(14),
        const Notice(
          'In an emergency, call 112. Severe pain, swelling, an injury or bleeding that will not stop needs urgent care, not a coordinator.',
          color: T.warning,
          icon: 'alert',
        ),
        const Gap(24),
        const SectionTitle('Questions'),
        CardBox(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, q) in _questions.indexed) ...[
                if (i > 0) const Divider(height: 1, color: T.border),
                InkWell(
                  onTap: () => setState(() => _faq = _faq == i ? null : i),
                  child: Padding(
                    padding: const EdgeInsets.all(T.pad),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(q.$1, style: T.label.copyWith(fontSize: 14))),
                            AnimatedRotation(
                              turns: _faq == i ? .5 : 0,
                              duration: const Duration(milliseconds: 200),
                              child: const FmdIcon('down', size: 16, color: T.muted),
                            ),
                          ],
                        ),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: fmdEase,
                          alignment: Alignment.topCenter,
                          child: _faq == i
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(q.$2, style: T.bodyMuted),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (past.isNotEmpty) ...[
          const Gap(24),
          const SectionTitle('Earlier requests'),
          for (final r in past) Padding(padding: const EdgeInsets.only(bottom: 10), child: _RequestCard(r)),
        ],
        const Gap(18),
        Center(child: LinkText('Not sure what you need? Ask FMD AI', onTap: () => context.go('/assistant'))),
        const Gap(8),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: edgeGold.withValues(alpha: .28)),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [edgeGold.withValues(alpha: .20), T.surface, T.accent.withValues(alpha: .10)],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const EdgeIcon('users', size: 46),
            const SizedBox(width: 12),
            const Pill('Concierge', color: edgeGold),
            const Spacer(),
            Text('Demo', style: T.small),
          ],
        ),
        const Gap(16),
        Semantics(
          header: true,
          child: Text('A real person to find your dentist', style: T.title.copyWith(fontSize: 26, height: 1.15)),
        ),
        const Gap(10),
        Text(
          'Tell us what you need. An FMD coordinator finds verified dentists with open times and arranges the visit with you. '
          'FMD coordinates; your dentist treats.',
          style: T.bodyMuted.copyWith(fontSize: 14.5),
        ),
        const Gap(14),
        const Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Pill('Free to ask', color: T.ok, icon: 'check'),
            Pill('You approve everything', color: T.accent, icon: 'shield'),
          ],
        ),
      ],
    ),
  );
}

class _Steps extends StatelessWidget {
  const _Steps();
  @override
  Widget build(BuildContext context) => CardBox(
    child: Column(
      children: [
        for (final (i, s) in _steps.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    EdgeIcon(s.$3, size: 36),
                    if (i < _steps.length - 1) Expanded(child: Container(width: 2, color: T.border)),
                  ],
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: i < _steps.length - 1 ? 18 : 0, top: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${i + 1}. ${s.$1}', style: T.label.copyWith(fontSize: 14.5)),
                        const SizedBox(height: 2),
                        Text(s.$2, style: T.bodyMuted),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _NeedCard extends StatelessWidget {
  const _NeedCard(this.n, {required this.onTap});
  final EdgeNeed n;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => PressScale(
    child: Semantics(
      button: true,
      label: '${n.label}. ${n.hint}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 118,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: T.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: T.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              EdgeIcon(n.icon, size: 36),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n.label, style: T.label.copyWith(fontSize: 13.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(n.hint, style: T.small.copyWith(fontSize: 11.5), maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _RequestCard extends StatelessWidget {
  const _RequestCard(this.r);
  final EdgeRequest r;
  @override
  Widget build(BuildContext context) {
    final c = edgeColor(r);
    final last = r.messages.isEmpty ? null : r.messages.last;
    return CardBox(
      edge: r.waitingForYou ? T.warning : null,
      onTap: () => context.push('/edge/${r.ref}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(r.need, style: T.h3.copyWith(fontSize: 16))),
              Pill(r.statusLabel, color: c),
            ],
          ),
          const SizedBox(height: 4),
          Text('${r.ref} · ${r.area} · ${fmtAgo(r.createdAt)}', style: T.small),
          if (r.open) ...[const Gap(14), EdgeStages(r)],
          if (r.waitingForYou) ...[
            const Gap(12),
            Text(
              '${r.options.where((o) => o.pending).length} options are waiting for you.',
              style: T.body.copyWith(color: T.warning),
            ),
          ] else if (r.open && last != null) ...[
            const Gap(12),
            Text('“${last['text']}”', style: T.bodyMuted, maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ],
      ),
    );
  }
}
