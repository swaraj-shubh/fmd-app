import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/format.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../booking/data/booking_repository.dart';
import '../data/edge_repository.dart';
import 'edge_widgets.dart';

/// One FMD Edge request: where it is, the options to choose from, and the conversation with your coordinator.
class EdgeRequestScreen extends ConsumerStatefulWidget {
  const EdgeRequestScreen(this.refId, {super.key, this.justSent = false});
  final String refId;
  final bool justSent;
  @override
  ConsumerState<EdgeRequestScreen> createState() => _EdgeRequestScreenState();
}

class _EdgeRequestScreenState extends ConsumerState<EdgeRequestScreen> {
  Timer? _poll;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  int _seen = 0;

  @override
  void initState() {
    super.initState();
    // the demo coordinator works while you watch
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => ref.invalidate(edgeProvider(widget.refId)));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) toast(context, ApiError.from(e).message);
    }
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    await _run(() => ref.read(edgeRepoProvider).message(widget.refId, t));
  }

  Future<void> _cancel(EdgeRequest r) async {
    final ok = await confirm(
      context,
      title: 'Cancel this request?',
      body: 'Your coordinator stops working on it. You can always start a new one.',
      ok: 'Cancel request',
      danger: true,
    );
    if (ok) await _run(() => ref.read(edgeRepoProvider).cancel(r.ref));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(edgeProvider(widget.refId));
    final r = async.value;
    if (r == null) {
      return PushedPage(
        title: 'FMD Edge',
        children: [
          async.hasError
              ? ErrorView(async.error!, onRetry: () => ref.invalidate(edgeProvider(widget.refId)))
              : const SkeletonList(count: 3, height: 100),
        ],
      );
    }
    // a new coordinator message or option is worth a nudge
    if (r.messages.length != _seen) {
      if (_seen != 0) HapticFeedback.selectionClick();
      _seen = r.messages.length;
    }
    return PushedPage(
      title: r.ref,
      bottom: r.open
          ? Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    maxLength: 500,
                    minLines: 1,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    onSubmitted: (_) => _send(),
                    style: T.body.copyWith(fontSize: 15),
                    decoration: InputDecoration(
                      hintText: 'Write to ${r.coordinator.split(' ').first}',
                      counterText: '',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                RoundIconButton('send', label: 'Send message', onTap: _send),
              ],
            )
          : null,
      children: [
        if (widget.justSent)
          const Notice(
            "We've received your request. This isn't a booked visit yet: your coordinator will be in touch first.",
            color: T.ok,
            icon: 'check',
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(r.need, style: T.title.copyWith(fontSize: 22))),
            const SizedBox(width: 8),
            Pill(r.statusLabel, color: edgeColor(r)),
          ],
        ),
        const SizedBox(height: 4),
        Text('${r.area} · ${r.timing} · sent ${fmtAgo(r.createdAt)}', style: T.small),
        const Gap(16),
        CardBox(child: EdgeStages(r)),
        const Gap(12),
        _Next(r),
        if (r.options.isNotEmpty) ...[
          const Gap(10),
          SectionTitle(
            r.waitingForYou ? 'Options for you' : 'Options',
            sub: r.waitingForYou ? 'Choose one and it is booked. Nothing is paid now.' : null,
          ),
          for (final o in r.options)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _OptionCard(
                o,
                actionable: r.waitingForYou && o.pending,
                onChoose: () => _run(() => ref.read(edgeRepoProvider).respond(r.ref, o.id, accept: true)),
                onPass: () => _run(() => ref.read(edgeRepoProvider).respond(r.ref, o.id, accept: false)),
              ),
            ),
        ],
        const Gap(14),
        SectionTitle('Messages', sub: r.open ? null : 'This request is finished.'),
        if (r.messages.isEmpty)
          Text('${r.coordinator.split(' ').first} will write here once they have reached you.', style: T.bodyMuted),
        for (final m in r.messages) _Bubble(m),
        const Gap(18),
        const SectionTitle('Your request'),
        CardBox(
          child: Column(
            children: [
              InfoRow('For', r.forWhom == 'me' ? 'Me' : 'Someone in my family'),
              InfoRow('Language', r.language),
              InfoRow('Budget', r.budget),
              InfoRow('Contact', '${edgeMethods[r.contactMethod]} · ${r.contactValue}'),
              if (r.notes != null) InfoRow('Note', r.notes),
            ],
          ),
        ),
        const Gap(18),
        const SectionTitle("What's happened"),
        _Timeline(r),
        if (r.open) ...[const Gap(8), Center(child: LinkText('Cancel my request', onTap: () => _cancel(r)))],
        const Gap(8),
      ],
    );
  }
}

class _Next extends StatelessWidget {
  const _Next(this.r);
  final EdgeRequest r;
  @override
  Widget build(BuildContext context) {
    final first = r.coordinator.split(' ').first;
    final (icon, title, body) = switch (r.status) {
      'new' => (
        'clock',
        'Request received',
        '$first will reach you by ${edgeMethods[r.contactMethod]!.toLowerCase()} shortly.',
      ),
      'contacted' => ('chat', '$first is in touch', 'Reply below if there is anything we should know.'),
      'coordinating' => ('search', 'Finding your options', 'Checking verified dentists and their open times.'),
      'awaiting_you' => (
        'alert',
        'Your turn',
        'Choose an option below, or pass on them all and $first will look again.',
      ),
      'confirmed' => ('check', 'All set', 'Your visit is booked. Fees are paid at the clinic.'),
      'cancelled' => ('x', 'Request cancelled', 'Start a new request any time.'),
      _ => ('check', 'Request closed', 'Start a new request any time.'),
    };
    final c = edgeColor(r);
    return CardBox(
      edge: c,
      child: Row(
        children: [
          EdgeIcon(icon, color: c, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: T.label.copyWith(fontSize: 14.5)),
                const SizedBox(height: 2),
                Text(body, style: T.bodyMuted),
                if (r.status == 'confirmed') ...[
                  const SizedBox(height: 10),
                  Btn.small('See my appointment', onPressed: () => context.go('/appointments')),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard(this.o, {required this.actionable, required this.onChoose, required this.onPass});
  final EdgeOption o;
  final bool actionable;
  final VoidCallback onChoose, onPass;
  @override
  Widget build(BuildContext context) {
    final accepted = o.status == 'accepted';
    final dim = o.status == 'declined' || o.status == 'not_needed';
    return Opacity(
      opacity: dim ? .5 : 1,
      child: CardBox(
        edge: accepted ? T.ok : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Avatar(name: o.dentistName, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rules.drName(o.dentistName), style: T.h3.copyWith(fontSize: 15.5)),
                      Text([o.specialty, if (o.years != null) '${o.years} yrs'].join(' · '), style: T.small),
                    ],
                  ),
                ),
                if (accepted) const Pill('You chose this', color: T.ok, icon: 'check'),
                if (o.status == 'declined') const Pill('Passed', color: T.muted),
              ],
            ),
            const Gap(12),
            _Line('cal', '${fmtDay(o.date)} · ${fmtTime(o.time)}'),
            _Line('pin', '${o.clinicName}, ${o.clinicArea}'),
            if (o.fee != null)
              _Line('rupee', '₹${NumberFormat.decimalPattern('en_IN').format(o.fee)} consultation, paid at the clinic'),
            if (actionable) ...[
              const Gap(12),
              Row(
                children: [
                  Expanded(child: Btn.secondary('Not for me', small: true, onPressed: onPass)),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: Btn('Choose and book', busyLabel: 'Booking…', onPressed: onChoose),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.text);
  final String icon, text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: FmdIcon(icon, size: 15, color: edgeGold),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: T.body)),
      ],
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);
  final Map<String, dynamic> m;
  @override
  Widget build(BuildContext context) {
    final mine = m['from'] == 'you';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: mine ? T.accent.withValues(alpha: .22) : T.surface,
            border: mine ? null : Border.all(color: T.border),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(mine ? 16 : 4),
              bottomRight: Radius.circular(mine ? 4 : 16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${m['text']}', style: T.body.copyWith(fontSize: 14.5)),
              const SizedBox(height: 3),
              Text(
                '${mine ? 'You' : 'Coordinator'} · ${fmtAgoShort(DateTime.parse('${m['at']}'))}',
                style: T.small.copyWith(fontSize: 10.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline(this.r);
  final EdgeRequest r;
  static const _label = {
    'new': 'Request sent',
    'contacted': 'Coordinator in touch',
    'coordinating': 'Looking for options',
    'awaiting_you': 'Options ready for you',
    'confirmed': 'Visit confirmed',
    'cancelled': 'Request cancelled',
    'closed': 'Request closed',
  };
  @override
  Widget build(BuildContext context) => CardBox(
    child: Column(
      children: [
        for (final (i, e) in r.events.reversed.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      margin: const EdgeInsets.only(top: 5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == 0 ? edgeGold : T.surface2,
                        border: Border.all(color: i == 0 ? edgeGold : T.border),
                      ),
                    ),
                    if (i < r.events.length - 1) Expanded(child: Container(width: 1.5, color: T.border)),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_label['${e['status']}'] ?? '${e['status']}', style: T.label),
                        Text(
                          '${e['by'] == 'you' ? 'You' : 'Coordinator'} · ${fmtAgo(DateTime.parse('${e['at']}'))}',
                          style: T.small,
                        ),
                        if (e['note'] != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text('${e['note']}', style: T.bodyMuted),
                          ),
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
