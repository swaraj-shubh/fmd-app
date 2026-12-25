import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/state.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../data/edge_repository.dart';
import 'edge_widgets.dart';

/// A new FMD Edge request in three short steps: what, when and where, how to reach you. Each step is checked before the
/// next; the last one shows a summary and asks for consent. Asks only what coordination needs, never medical history.
class EdgeNewScreen extends ConsumerStatefulWidget {
  const EdgeNewScreen({super.key, this.need});
  final String? need;
  @override
  ConsumerState<EdgeNewScreen> createState() => _EdgeNewScreenState();
}

class _EdgeNewScreenState extends ConsumerState<EdgeNewScreen> {
  int _step = 0;
  String? _need;
  String _forWhom = 'me', _timing = 'This week', _language = 'Any', _budget = 'Not sure';
  String _method = 'phone', _bestTime = 'Any time';
  bool _consent = false;
  String? _error;
  final _area = TextEditingController();
  final _notes = TextEditingController();
  final _value = TextEditingController();
  final _alt = TextEditingController();

  @override
  void initState() {
    super.initState();
    _need = widget.need;
    final me = ref.read(sessionProvider).value;
    _area.text = me?.city ?? '';
    _value.text = _digits(me?.phone ?? '');
  }

  @override
  void dispose() {
    _area.dispose();
    _notes.dispose();
    _value.dispose();
    _alt.dispose();
    super.dispose();
  }

  static String _digits(String s) => s.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^91(?=\d{10}$)'), '');

  void _pickMethod(String m) {
    final me = ref.read(sessionProvider).value;
    setState(() {
      _method = m;
      _error = null;
      _value.text = m == 'email' ? (me?.emailVerified == true ? me?.email ?? '' : '') : _digits(me?.phone ?? '');
    });
  }

  String? _check(int step) {
    if (step == 0 && _need == null) return 'Choose what you need help with.';
    if (step == 1 && _area.text.trim().isEmpty) return 'Tell us your area or city.';
    if (step == 2) {
      final v = _value.text.trim();
      final a = _alt.text.trim();
      final phone = RegExp(r'^[6-9]\d{9}$');
      if (_method == 'email' ? !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(v) : !phone.hasMatch(_digits(v))) {
        return _method == 'email' ? 'Enter an email address we can reach you on.' : 'Enter a 10-digit mobile number.';
      }
      if (a.isNotEmpty && !phone.hasMatch(_digits(a))) return 'Enter a 10-digit alternate number, or leave it empty.';
      if (a.isNotEmpty && _method != 'email' && _digits(a) == _digits(v)) {
        return 'The alternate number must be different from the main number.';
      }
      if (!_consent) return 'Agree to FMD Edge contacting you about this request.';
    }
    return null;
  }

  Future<void> _next() async {
    final bad = _check(_step);
    if (bad != null) return setState(() => _error = bad);
    FocusScope.of(context).unfocus();
    if (_step < 2) return setState(() => (_step++, _error = null));
    try {
      final r = await ref.read(edgeRepoProvider).create({
        'need': _need,
        'for_whom': _forWhom,
        'area': _area.text.trim(),
        'timing': _timing,
        'language': _language,
        'budget': _budget,
        'notes': _notes.text.trim(),
        'method': _method,
        'value': _value.text.trim(),
        'alt': _alt.text.trim(),
        'best_time': _bestTime,
        'consent': _consent,
      });
      HapticFeedback.mediumImpact();
      if (mounted) context.pushReplacement('/edge/${r.ref}?new=1');
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  void _back() {
    if (_step == 0) return context.canPop() ? context.pop() : context.go('/edge');
    setState(() => (_step--, _error = null));
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(edgeConfigProvider);
    const titles = ['What do you need?', 'When and where?', 'How can we reach you?'];
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) => didPop ? null : _back(),
      child: PushedPage(
        title: 'Ask FMD Edge',
        onBack: _back,
        bottom: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null) ErrorBox(_error!),
            Row(
              children: [
                if (_step > 0) ...[Expanded(child: Btn.secondary('Back', onPressed: _back)), const SizedBox(width: 10)],
                Expanded(
                  flex: 2,
                  child: Btn(
                    _step < 2 ? 'Continue' : 'Send request',
                    busyLabel: 'Sending…',
                    icon: _step < 2 ? null : 'send',
                    onPressed: _next,
                  ),
                ),
              ],
            ),
          ],
        ),
        children: [
          Row(
            children: [Text('Step ${_step + 1} of 3', style: T.eyebrow.copyWith(color: edgeGold))],
          ),
          const Gap(8),
          ProgressBar((_step + 1) / 3, color: edgeGold),
          const Gap(18),
          Semantics(header: true, child: Text(titles[_step], style: T.title.copyWith(fontSize: 24))),
          const Gap(16),
          ...cfg.when(
            loading: () => [const SkeletonList(count: 3, height: 70)],
            error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(edgeConfigProvider))],
            data: (c) => switch (_step) {
              0 => _stepNeed(c),
              1 => _stepWhen(c),
              _ => _stepContact(c),
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _stepNeed(EdgeConfig c) => [
    for (final n in c.needs)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: _Choice(
          selected: _need == n.id,
          onTap: () => setState(() => (_need = n.id, _error = null)),
          child: Row(
            children: [
              EdgeIcon(n.icon, size: 38, color: _need == n.id ? edgeGold : T.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(n.label, style: T.label.copyWith(fontSize: 14.5)),
                    Text(n.hint, style: T.small),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    if (_need == 'followup')
      const Notice(
        'Still in severe pain, swelling or bleeding? Call 112 or go to a hospital now. Edge is not an emergency service.',
        color: T.warning,
        icon: 'alert',
      ),
    const Gap(6),
    const FieldLabel('Who is this for?'),
    const Gap(8),
    Segmented(
      tabs: const ['Me', 'Someone in my family'],
      index: _forWhom == 'me' ? 0 : 1,
      onChanged: (i) => setState(() => _forWhom = i == 0 ? 'me' : 'family'),
    ),
  ];

  List<Widget> _chips(String label, List<String> items, String value, ValueChanged<String> on, {String? help}) => [
    FieldLabel(label),
    if (help != null)
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(help, style: T.small),
      ),
    const Gap(8),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [for (final t in items) _Chip(t, selected: t == value, onTap: () => setState(() => on(t)))],
    ),
    const Gap(18),
  ];

  List<Widget> _stepWhen(EdgeConfig c) => [
    ..._chips('When would you like help?', c.timings, _timing, (t) => _timing = t),
    Field(
      label: 'Your area or city',
      controller: _area,
      hint: 'e.g. Jayanagar, Bengaluru',
      maxLength: 80,
      capitalization: TextCapitalization.words,
      onChanged: (_) => setState(() => _error = null),
    ),
    ..._chips('Dentist should speak', c.languages, _language, (t) => _language = t),
    ..._chips(
      'Budget for a first visit',
      c.budgets,
      _budget,
      (t) => _budget = t,
      help: 'Optional. It helps us pick options you are comfortable with.',
    ),
    Field(
      label: 'Anything else?',
      controller: _notes,
      optional: true,
      maxLines: 3,
      maxLength: 500,
      showCounter: true,
      help: 'Only what helps us arrange care, like access needs. Please do not add your medical history.',
    ),
  ];

  List<Widget> _stepContact(EdgeConfig c) {
    final need = c.needs.where((n) => n.id == _need).firstOrNull;
    return [
      const FieldLabel('How should we contact you?'),
      const Gap(8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final e in edgeMethods.entries)
            _Chip(e.value, selected: _method == e.key, onTap: () => _pickMethod(e.key)),
        ],
      ),
      const Gap(14),
      Field(
        key: ValueKey(_method),
        label: _method == 'email' ? 'Email address' : 'Mobile number',
        controller: _value,
        keyboard: _method == 'email' ? TextInputType.emailAddress : TextInputType.phone,
        onChanged: (_) => setState(() => _error = null),
      ),
      Field(
        label: 'Alternate number',
        controller: _alt,
        optional: true,
        keyboard: TextInputType.phone,
        help: 'We call it only if we cannot reach you.',
        maxLength: 14,
      ),
      ..._chips('Best time to reach you', c.bestTimes, _bestTime, (t) => _bestTime = t),
      CardBox(
        color: T.surface2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your request', style: T.label),
            const Gap(6),
            InfoRow('Need', need?.label),
            InfoRow('For', _forWhom == 'me' ? 'Me' : 'Someone in my family'),
            InfoRow('Where', _area.text.trim()),
            InfoRow('When', _timing),
            InfoRow('Language', _language),
            InfoRow('Budget', _budget),
          ],
        ),
      ),
      const Gap(12),
      Text(
        'Your coordinator uses these details only to arrange this request. A clinic sees them only after you approve that clinic.',
        style: T.small,
      ),
      CheckRow(
        value: _consent,
        onChanged: (v) => setState(() => (_consent = v, _error = null)),
        label: const Text('I agree to FMD Edge contacting me about this request.'),
      ),
    ];
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.child, required this.selected, required this.onTap});
  final Widget child;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: PressScale(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? edgeGold.withValues(alpha: .10) : T.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? edgeGold : T.border, width: selected ? 1.6 : 1),
          ),
          child: child,
        ),
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, {required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? edgeGold.withValues(alpha: .16) : T.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: selected ? edgeGold : T.border),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: selected ? edgeGold : T.fg),
        ),
      ),
    ),
  );
}
