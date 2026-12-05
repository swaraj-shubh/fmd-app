// FMD AI's companion tools, as on the website (fmd-website/web, assistant/Tools.tsx): treatment budget, insurance
// explainer, reminders, dental history. Demo data, yours alone. Estimates are not quotes; FMD can't confirm insurance
// cover; reminders are your own and imply no monitoring; your history is kept only if you choose, and deleting it
// deletes all of it.
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import '../business/business_repository.dart' show rupees;
import 'assistant_repository.dart';
import 'chat_widgets.dart' show Rise;

const _sky = Color(0xFF38BDF8);
const _skyDeep = Color(0xFF0284C7);

/// The tool at /assistant/tools/:tool.
class ToolScreen extends StatelessWidget {
  const ToolScreen(this.tool, {super.key});
  final String tool;
  @override
  Widget build(BuildContext context) => switch (tool) {
    'budget' => const _BudgetTool(),
    'insurance' => const _InsuranceTool(),
    'reminders' => const _RemindersTool(),
    'history' => const _HistoryTool(),
    _ => PushedPage(
      title: 'FMD AI',
      children: [
        Text("That tool doesn't exist", style: T.title),
        const Gap(14),
        Btn('FMD AI', onPressed: () => context.go('/assistant')),
      ],
    ),
  };
}

// ───────────────────────────── the frame every tool shares ─────────────────────────────

const _tabs = [
  ('budget', 'Budget', 'wallet'),
  ('insurance', 'Insurance', 'shield'),
  ('reminders', 'Reminders', 'bell'),
  ('history', 'Dental history', 'file'),
];

/// A tool page: the title, a switcher between the four tools, and the tool's honest-limits note.
class _Frame extends StatelessWidget {
  const _Frame({
    required this.tool,
    required this.title,
    required this.intro,
    required this.label,
    required this.children,
    this.bottom,
  });
  final String tool, title, intro, label;
  final List<Widget> children;
  final Widget? bottom;
  @override
  Widget build(BuildContext context) => PushedPage(
    title: title,
    bottom: bottom,
    children: [
      Row(
        children: [
          Expanded(child: Text(intro, style: T.bodyMuted.copyWith(fontSize: 14))),
          const SizedBox(width: 8),
          const Pill('Demo', color: T.muted),
        ],
      ),
      const Gap(14),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          children: [
            for (final (slug, l, icon) in _tabs)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: PressScale(
                  child: GestureDetector(
                    onTap: () {
                      if (slug != tool) {
                        HapticFeedback.selectionClick();
                        context.replace('/assistant/tools/$slug');
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: slug == tool ? _sky.withValues(alpha: 0.2) : const Color(0x0FFFFFFF),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        children: [
                          FmdIcon(icon, size: 16, color: slug == tool ? const Color(0xFF7DD3FC) : T.muted),
                          const SizedBox(width: 8),
                          Text(
                            l,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                              color: slug == tool ? const Color(0xFF7DD3FC) : T.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      const Gap(14),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: T.warning.withValues(alpha: 0.08),
          border: Border.all(color: T.warning.withValues(alpha: 0.35)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: FmdIcon('info', size: 16, color: T.warning),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: T.body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w500, color: T.fg),
              ),
            ),
          ],
        ),
      ),
      const Gap(16),
      for (final (i, c) in children.indexed)
        Rise(
          delay: Duration(milliseconds: 60 * i),
          blur: 0,
          child: c,
        ),
    ],
  );
}

/// One section: a title (and a note on the right), then its content, in a rounded card.
class _Card extends StatelessWidget {
  const _Card({required this.title, this.note, required this.children});
  final String title;
  final String? note;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: T.surface,
      border: Border.all(color: T.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(title, style: T.cardTitle.copyWith(fontSize: 16))),
            if (note != null) Text(note!, style: T.small.copyWith(fontSize: 12.5)),
          ],
        ),
        const Gap(14),
        ...children,
      ],
    ),
  );
}

/// A dashed "add" button across the card.
class _AddButton extends StatelessWidget {
  const _AddButton(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => PressScale(
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x2B96B4FF)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FmdIcon('plus', size: 16, color: Color(0xFFD5DBE7)),
            const SizedBox(width: 6),
            Text(
              label,
              style: T.body.copyWith(fontSize: 14, fontWeight: FontWeight.w500, color: const Color(0xFFD5DBE7)),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _result(({bool ok, String text})? r) => r == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: r.ok ? Notice(r.text, color: T.ok, icon: 'check') : ErrorBox(r.text),
      );

/// The tool's actions, kept in reach at the bottom of the screen.
Widget _saveBar(List<Widget> children) => Container(
  padding: const EdgeInsets.fromLTRB(T.pad, 10, T.pad, 10),
  decoration: const BoxDecoration(
    color: T.bg,
    border: Border(top: BorderSide(color: T.border)),
  ),
  child: SafeArea(top: false, child: Row(children: children)),
);

// ───────────────────────────── treatment budget ─────────────────────────────

class _BudgetTool extends ConsumerStatefulWidget {
  const _BudgetTool();
  @override
  ConsumerState<_BudgetTool> createState() => _BudgetToolState();
}

class _BudgetToolState extends ConsumerState<_BudgetTool> {
  List<J>? _lines;
  num _discount = 0, _insurance = 0;
  ({bool ok, String text})? _msg;
  int _n = 0;

  @override
  void initState() {
    super.initState();
    ref.read(toolsRepoProvider).budget().then((b) {
      if (mounted) {
        setState(() {
          _lines = objs(b['lines']);
          _discount = b['discount'] as num? ?? 0;
          _insurance = b['insurance'] as num? ?? 0;
        });
      }
    });
  }

  ({num subtotal, num discount, num insurance, num you}) get _t {
    final sub = _lines!.fold<num>(
      0,
      (n, l) => n + ((l['amount'] as num).clamp(0, double.infinity)) * ((l['qty'] as num) < 1 ? 1 : l['qty'] as num),
    );
    final d = _discount.clamp(0, sub);
    final i = _insurance.clamp(0, sub - d);
    return (subtotal: sub, discount: d, insurance: i, you: sub - d - i);
  }

  J get _body => {'lines': _lines, 'discount': _discount, 'insurance': _insurance, 'source': null};

  Future<void> _save() async {
    try {
      await ref.read(toolsRepoProvider).saveBudget(_body);
      HapticFeedback.selectionClick();
      setState(() => _msg = (ok: true, text: 'Budget saved.'));
    } catch (e) {
      setState(() => _msg = (ok: false, text: ApiError.from(e).message));
    }
  }

  /// A spreadsheet-friendly copy, with the estimate label in it.
  String get _csv {
    final t = _t;
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    return [
      'Item,Quantity,Amount (INR),Line total (INR)',
      for (final l in _lines!)
        [esc('${l['label']}'), l['qty'], l['amount'], (l['amount'] as num) * (l['qty'] as num)].join(','),
      'Subtotal,,,${t.subtotal}',
      'Discount,,,-${t.discount}',
      'Expected from insurance,,,-${t.insurance}',
      'You may pay,,,${t.you}',
      esc('Estimate, not a quote. Your dentist and insurer confirm the actual amounts.'),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    if (lines == null) {
      return const PushedPage(title: 'Treatment budget', children: [SkeletonList(count: 3, height: 90)]);
    }
    final t = _t;
    return _Frame(
      tool: 'budget',
      title: 'Treatment budget',
      intro: "Add up what a treatment might cost, from your own figures or your clinic's estimate.",
      label: 'Estimate, not a quote. Your dentist and insurer confirm the real amounts.',
      bottom: _saveBar([
        Expanded(
          child: Btn.secondary(
            'Copy as CSV',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _csv));
              if (context.mounted) toast(context, 'Copied. Paste it into a spreadsheet.');
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Btn('Save budget', onPressed: _save)),
      ]),
      children: [
        _Card(
          title: 'Items',
          note: '${lines.length} ${lines.length == 1 ? 'item' : 'items'}',
          children: [
            if (lines.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('No items yet.', style: T.bodyMuted),
              ),
            for (final l in lines)
              _LineRow(
                key: ValueKey(l['id']),
                line: l,
                onChanged: () => setState(() => _msg = null),
                onRemove: () => setState(() {
                  lines.remove(l);
                  _msg = null;
                }),
              ),
            _AddButton('Add an item', () {
              setState(() {
                lines.add({
                  'id': 'l${_n++}${DateTime.now().microsecondsSinceEpoch}',
                  'label': '',
                  'amount': 0,
                  'qty': 1,
                });
                _msg = null;
              });
            }),
          ],
        ),
        _Card(
          title: 'Discounts and insurance',
          children: [
            Field(
              label: 'Discount from the clinic (₹)',
              controller: TextEditingController(text: _discount == 0 ? '' : '$_discount'),
              keyboard: TextInputType.number,
              formatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (v) => setState(() {
                _discount = num.tryParse(v) ?? 0;
                _msg = null;
              }),
            ),
            Field(
              label: 'Expected from insurance (₹)',
              help: 'Only an amount your insurer has confirmed.',
              controller: TextEditingController(text: _insurance == 0 ? '' : '$_insurance'),
              keyboard: TextInputType.number,
              formatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (v) => setState(() {
                _insurance = num.tryParse(v) ?? 0;
                _msg = null;
              }),
            ),
          ],
        ),
        // The receipt.
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _sky.withValues(alpha: 0.3)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_sky.withValues(alpha: 0.12), T.surface, T.surface],
            ),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    for (final (k, v) in [
                      ('Subtotal', rupees(t.subtotal)),
                      ('Discount', '− ${rupees(t.discount)}'),
                      ('Expected from insurance', '− ${rupees(t.insurance)}'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(k, style: T.bodyMuted.copyWith(fontSize: 14.5)),
                            Text(v, style: T.body.copyWith(fontSize: 14.5, color: T.fg)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Color(0x2B96B4FF))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('You may pay (estimate)', style: T.h3.copyWith(fontSize: 15)),
                    // The total rolls to its new value as items change.
                    TweenAnimationBuilder<double>(
                      tween: Tween(end: t.you.toDouble()),
                      duration: const Duration(milliseconds: 400),
                      curve: fmdEase,
                      builder: (_, v, _) =>
                          Text(rupees(v.round()), style: T.title.copyWith(fontSize: 26, letterSpacing: -0.26)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _result(_msg),
      ],
    );
  }
}

/// One budget line: item, quantity, price each, remove.
class _LineRow extends StatefulWidget {
  const _LineRow({super.key, required this.line, required this.onChanged, required this.onRemove});
  final J line;
  final VoidCallback onChanged, onRemove;
  @override
  State<_LineRow> createState() => _LineRowState();
}

class _LineRowState extends State<_LineRow> {
  late final _label = TextEditingController(text: widget.line['label'] as String);
  late final _qty = TextEditingController(text: '${widget.line['qty']}');
  late final _amount = TextEditingController(text: widget.line['amount'] == 0 ? '' : '${widget.line['amount']}');

  @override
  void dispose() {
    _label.dispose();
    _qty.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Rise(
    blur: 0,
    duration: const Duration(milliseconds: 300),
    child: Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 0),
      decoration: BoxDecoration(
        color: const Color(0x05FFFFFF),
        border: Border.all(color: T.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Field(
            label: 'Item',
            controller: _label,
            maxLength: 120,
            onChanged: (v) {
              widget.line['label'] = v;
              widget.onChanged();
            },
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 80,
                child: Field(
                  label: 'Qty',
                  controller: _qty,
                  keyboard: TextInputType.number,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (v) {
                    widget.line['qty'] = int.tryParse(v) ?? 0;
                    widget.onChanged();
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Field(
                  label: 'Each (₹)',
                  controller: _amount,
                  keyboard: TextInputType.number,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (v) {
                    widget.line['amount'] = int.tryParse(v) ?? 0;
                    widget.onChanged();
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 22),
                child: RoundIconButton(
                  'x',
                  label: 'Remove ${widget.line['label'] == '' ? 'item' : widget.line['label']}',
                  onTap: widget.onRemove,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

// ───────────────────────────── insurance explainer ─────────────────────────────

const _claimChecklist = [
  "Your policy number and the insured person's ID",
  'The claim form from your insurer, filled in and signed',
  "The clinic's itemised invoice and payment receipts",
  "The dentist's treatment notes or a treatment summary",
  'X-rays or reports, if the insurer asks for them',
  'Your bank details for the payout (a cancelled cheque, if asked)',
];
const _policyTerms = [
  ('Waiting period', 'Time after buying the policy before certain treatments are covered.'),
  ('Sub-limit', 'The most the policy pays for one kind of treatment, like dental, even if the total cover is higher.'),
  ('Co-pay', 'The share of each bill you always pay yourself, often a percentage.'),
  ('Exclusions', 'What the policy never pays for. Cosmetic dental work is often excluded.'),
  (
    'Cashless vs reimbursement',
    'Cashless: the insurer pays a network clinic directly. Reimbursement: you pay, then claim.',
  ),
];

class _InsuranceTool extends ConsumerStatefulWidget {
  const _InsuranceTool();
  @override
  ConsumerState<_InsuranceTool> createState() => _InsuranceToolState();
}

class _InsuranceToolState extends ConsumerState<_InsuranceTool> {
  List<bool>? _ticks;
  String? _file;

  @override
  void initState() {
    super.initState();
    ref.read(toolsRepoProvider).checklist().then((t) {
      if (mounted) setState(() => _ticks = t);
    });
  }

  void _tick(int i, bool v) {
    HapticFeedback.selectionClick();
    setState(() => _ticks![i] = v);
    ref.read(toolsRepoProvider).saveChecklist(_ticks!).ignore();
  }

  Future<void> _choose() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x != null) setState(() => _file = x.name);
  }

  @override
  Widget build(BuildContext context) {
    final ticks = _ticks;
    if (ticks == null) {
      return const PushedPage(title: 'Insurance explainer', children: [SkeletonList(count: 3, height: 90)]);
    }
    final ready = ticks.where((x) => x).length;
    return _Frame(
      tool: 'insurance',
      title: 'Insurance explainer',
      intro: 'Understand the words in a dental policy, and get your claim papers together.',
      label: "We can't confirm cover or approval. Your insurer decides.",
      children: [
        _Card(
          title: 'Your policy or claim document',
          children: [
            PressScale(
              child: GestureDetector(
                onTap: _choose,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0x2B96B4FF), width: 2),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(color: _sky.withValues(alpha: 0.15), shape: BoxShape.circle),
                        child: const Center(child: FmdIcon('upload', size: 24, color: _sky)),
                      ),
                      const Gap(8),
                      Text(_file == null ? 'Choose a photo' : 'Choose another photo', style: T.h3),
                      Text('JPG or PNG', style: T.small.copyWith(fontSize: 12.5)),
                    ],
                  ),
                ),
              ),
            ),
            if (_file != null) ...[
              const Gap(12),
              Notice(
                '"$_file" stays on your device. In this demo FMD AI can\'t read it yet; the live version will summarise what your policy says about dental care, quoting the document.',
              ),
            ],
          ],
        ),
        _Card(
          title: "Words you'll see in a policy",
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: T.border),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  for (final (i, (k, v)) in _policyTerms.indexed)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        border: i == 0 ? null : const Border(top: BorderSide(color: T.border)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(k, style: T.h3.copyWith(fontSize: 14)),
                          Text(v, style: T.body.copyWith(fontSize: 14, color: const Color(0xFFD5DBE7))),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        _Card(
          title: 'What a claim usually needs',
          note: '$ready of ${_claimChecklist.length} ready',
          children: [
            // Fills as papers are ticked.
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: Container(
                height: 8,
                color: const Color(0x14FFFFFF),
                alignment: Alignment.centerLeft,
                child: AnimatedFractionallySizedBox(
                  duration: const Duration(milliseconds: 500),
                  curve: fmdEase,
                  widthFactor: ready / _claimChecklist.length,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(colors: [Color(0xFF0EA5E9), Color(0xFF34D399)]),
                    ),
                  ),
                ),
              ),
            ),
            const Gap(10),
            Text(
              "General guidance. Your insurer's own list always wins. Ticks are saved for you.",
              style: T.small.copyWith(fontSize: 13.5),
            ),
            const Gap(6),
            for (final (i, c) in _claimChecklist.indexed)
              CheckRow(
                value: ticks[i],
                onChanged: (v) => _tick(i, v),
                label: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  style: T.body.copyWith(
                    fontSize: 14.5,
                    color: ticks[i] ? T.muted : T.fg,
                    decoration: ticks[i] ? TextDecoration.lineThrough : null,
                    decorationColor: T.muted,
                  ),
                  child: Text(c),
                ),
              ),
            const Gap(8),
            Wrap(
              children: [
                Text(
                  '$ready of ${_claimChecklist.length} ready. ',
                  style: T.body.copyWith(fontSize: 14, color: const Color(0xFFD5DBE7)),
                ),
                LinkText('Your invoices and reports are in Records.', onTap: () => context.go('/records')),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

// ───────────────────────────── reminders ─────────────────────────────

const _templates = [
  ('Brush for 2 minutes', 'day', 1, '21:30'),
  ('Clean between teeth (floss or interdental brush)', 'day', 1, '21:35'),
  ('Change to the next aligner', 'days', 14, '20:00'),
  ('Soft food only after your treatment', 'once', 0, '09:00'),
  ('Book a check-up', 'once', 0, '10:00'),
];

String _clock(String hhmm) {
  final p = hhmm.split(':');
  final h = int.parse(p[0]);
  return '${h % 12 == 0 ? 12 : h % 12}:${p[1]} ${h < 12 ? 'am' : 'pm'}';
}

String _every(J r) => switch (r['every']) {
  'day' => 'Every day at ${_clock(r['time'] as String)}',
  'days' => 'Every ${r['days']} days at ${_clock(r['time'] as String)}',
  _ => '${r['date']} at ${_clock(r['time'] as String)}',
};

class _RemindersTool extends ConsumerStatefulWidget {
  const _RemindersTool();
  @override
  ConsumerState<_RemindersTool> createState() => _RemindersToolState();
}

class _RemindersToolState extends ConsumerState<_RemindersTool> {
  List<J>? _list;
  final _title = TextEditingController();
  final _days = TextEditingController(text: '14');
  String _repeat = 'day', _time = '21:30';
  DateTime? _date;
  String? _err;

  @override
  void initState() {
    super.initState();
    ref.read(toolsRepoProvider).reminders().then((l) {
      if (mounted) setState(() => _list = l);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _days.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    try {
      final l = await ref.read(toolsRepoProvider).addReminder({
        'title': _title.text,
        'every': _repeat,
        'days': _repeat == 'days' ? int.tryParse(_days.text) ?? 0 : (_repeat == 'day' ? 1 : 0),
        'time': _time,
        'date': _repeat == 'once' && _date != null ? _date!.toIso8601String().substring(0, 10) : null,
      });
      HapticFeedback.selectionClick();
      setState(() {
        _list = l;
        _err = null;
        _title.clear();
      });
    } catch (e) {
      setState(() => _err = ApiError.from(e).message);
    }
  }

  Future<void> _pickTime() async {
    final p = _time.split(':');
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
    if (t != null) {
      setState(() => _time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 730)),
    );
    if (d != null) setState(() => _date = d);
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    if (list == null) return const PushedPage(title: 'Reminders', children: [SkeletonList(count: 3, height: 70)]);
    final repo = ref.read(toolsRepoProvider);
    Widget pick(String label, String value, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FieldLabel(label),
          GestureDetector(
            onTap: onTap,
            child: Container(
              height: 50,
              width: double.infinity,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: T.surface,
                border: Border.all(color: T.border),
                borderRadius: BorderRadius.circular(T.radiusInput),
              ),
              child: Text(value, style: T.body.copyWith(color: T.fg)),
            ),
          ),
        ],
      ),
    );
    return _Frame(
      tool: 'reminders',
      title: 'Reminders',
      intro: 'Gentle nudges for brushing, cleaning between teeth and your aligners.',
      label: "Reminders you set yourself. FMD doesn't watch your health or check whether you did them.",
      children: [
        _Card(
          title: 'Your reminders',
          note: '${list.where((r) => r['on'] == true).length} on',
          children: [
            if (list.isEmpty) Text('None yet. Add one below.', style: T.bodyMuted),
            for (final r in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Rise(
                  key: ValueKey(r['id']),
                  blur: 0,
                  duration: const Duration(milliseconds: 300),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                    decoration: BoxDecoration(
                      color: const Color(0x05FFFFFF),
                      border: Border.all(color: T.border),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: AnimatedOpacity(
                            duration: const Duration(milliseconds: 200),
                            opacity: r['on'] == true ? 1 : 0.5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r['title'] as String, style: T.h3.copyWith(fontSize: 14.5)),
                                Text(_every(r), style: T.small),
                              ],
                            ),
                          ),
                        ),
                        CupertinoSwitch(
                          value: r['on'] == true,
                          activeTrackColor: T.accent,
                          onChanged: (on) async {
                            HapticFeedback.selectionClick();
                            final l = await repo.setReminder(r['id'] as String, on);
                            if (mounted) setState(() => _list = l);
                          },
                        ),
                        RoundIconButton(
                          'trash',
                          label: 'Delete reminder: ${r['title']}',
                          size: 40,
                          onTap: () async {
                            final l = await repo.deleteReminder(r['id'] as String);
                            if (mounted) setState(() => _list = l);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        _Card(
          title: 'Add one',
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (name, every, days, time) in _templates)
                    Padding(
                      padding: const EdgeInsets.only(right: 8, bottom: 12),
                      child: PressScale(
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _title.text = name;
                              _repeat = every;
                              _time = time;
                              if (days > 0) _days.text = '$days';
                              _err = null;
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0x14FFFFFF),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              name,
                              style: T.body.copyWith(fontSize: 13, fontWeight: FontWeight.w500, color: T.fg),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_err != null) ErrorBox(_err),
            Field(
              label: 'What to remind you',
              controller: _title,
              maxLength: 120,
              capitalization: TextCapitalization.sentences,
            ),
            FieldLabel('Repeat'),
            Segmented(
              tabs: const ['Every day', 'Every few days', 'Once'],
              index: ['day', 'days', 'once'].indexOf(_repeat),
              onChanged: (i) => setState(() => _repeat = ['day', 'days', 'once'][i]),
            ),
            const Gap(14),
            pick('Time', _clock(_time), _pickTime),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: fmdEase,
              alignment: Alignment.topCenter,
              child: switch (_repeat) {
                'days' => Field(
                  label: 'Every how many days?',
                  controller: _days,
                  keyboard: TextInputType.number,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                  help: '2 to 90 days.',
                ),
                'once' => pick(
                  'Date',
                  _date == null ? 'Choose a date' : _date!.toIso8601String().substring(0, 10),
                  _pickDate,
                ),
                _ => const SizedBox(width: double.infinity),
              },
            ),
            Btn('Add reminder', onPressed: _add),
          ],
        ),
      ],
    );
  }
}

// ───────────────────────────── dental history ─────────────────────────────

const _conditions = [
  'Diabetes',
  'Heart condition',
  'High blood pressure',
  'Bleeding disorder or blood thinners',
  'Pregnancy',
  'Asthma',
];

class _HistoryTool extends ConsumerStatefulWidget {
  const _HistoryTool();
  @override
  ConsumerState<_HistoryTool> createState() => _HistoryToolState();
}

class _HistoryToolState extends ConsumerState<_HistoryTool> {
  bool _loaded = false;
  J? _h; // null until the person chooses to keep a history
  final _allergies = TextEditingController(), _medicines = TextEditingController(), _prefs = TextEditingController();
  ({bool ok, String text})? _msg;
  int _n = 0;

  @override
  void initState() {
    super.initState();
    ref.read(toolsRepoProvider).history().then((h) {
      if (mounted) {
        setState(() {
          _loaded = true;
          _set(h);
        });
      }
    });
  }

  void _set(J? h) {
    _h = h;
    _allergies.text = h?['allergies'] as String? ?? '';
    _medicines.text = h?['medicines'] as String? ?? '';
    _prefs.text = h?['preferences'] as String? ?? '';
  }

  @override
  void dispose() {
    _allergies.dispose();
    _medicines.dispose();
    _prefs.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final h = _h!;
    h
      ..['allergies'] = _allergies.text
      ..['medicines'] = _medicines.text
      ..['preferences'] = _prefs.text;
    try {
      await ref.read(toolsRepoProvider).saveHistory(h);
      HapticFeedback.selectionClick();
      setState(() => _msg = (ok: true, text: 'Saved. Only you can see this.'));
    } catch (e) {
      setState(() => _msg = (ok: false, text: ApiError.from(e).message));
    }
  }

  Future<void> _delete() async {
    final yes = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Delete your dental history?', style: T.title.copyWith(fontSize: 20)),
              const Gap(8),
              Text(
                "Everything on this page is deleted. Your records and appointments aren't affected.",
                style: T.bodyMuted,
              ),
              const Gap(16),
              Row(
                children: [
                  Expanded(child: Btn.secondary('Cancel', onPressed: () => Navigator.pop(c, false))),
                  const SizedBox(width: 10),
                  Expanded(child: Btn('Delete', onPressed: () => Navigator.pop(c, true))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (yes == true) {
      await ref.read(toolsRepoProvider).deleteHistory();
      if (mounted) setState(() => _set(null));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const PushedPage(title: 'My dental history', children: [SkeletonList(count: 3, height: 90)]);
    final h = _h;
    const intro = 'Your past treatments, allergies and medicines in one place, ready for your next visit.';
    const label = 'Only you see this. You choose what to share with a clinic.';
    if (h == null) {
      return _Frame(
        tool: 'history',
        title: 'My dental history',
        intro: intro,
        label: label,
        children: [
          _Card(
            title: 'Keep a dental history?',
            children: [
              Text(
                "Add your past treatments, allergies, medicines and health conditions so you don't have to remember them at every clinic. It's kept only if you choose, only you see it, and you can delete all of it any time.",
                style: T.body.copyWith(fontSize: 14.5, color: const Color(0xFFD5DBE7)),
              ),
              const Gap(14),
              Btn(
                'Start my dental history',
                onPressed: () async {
                  final fresh = <String, dynamic>{
                    'treatments': <dynamic>[],
                    'allergies': '',
                    'medicines': '',
                    'conditions': <dynamic>[],
                    'preferences': '',
                  };
                  await ref.read(toolsRepoProvider).saveHistory(fresh);
                  if (mounted) setState(() => _set(fresh));
                },
              ),
            ],
          ),
        ],
      );
    }
    final treatments = objs(h['treatments']);
    final conditions = ((h['conditions'] as List?) ?? []).cast<String>().toList();
    return _Frame(
      tool: 'history',
      title: 'My dental history',
      intro: intro,
      label: label,
      bottom: _saveBar([
        Expanded(child: Btn.secondary('Delete history', onPressed: _delete)),
        const SizedBox(width: 10),
        Expanded(child: Btn('Save', onPressed: _save)),
      ]),
      children: [
        _Card(
          title: 'Past treatments',
          note: '${treatments.length} added',
          children: [
            for (final x in treatments)
              _TreatmentRow(
                key: ValueKey(x['id']),
                t: x,
                onChanged: () => setState(() => _msg = null),
                onRemove: () => setState(() {
                  treatments.remove(x);
                  h['treatments'] = treatments;
                  _msg = null;
                }),
              ),
            _AddButton('Add a treatment', () {
              setState(() {
                treatments.add({
                  'id': 't${_n++}${DateTime.now().microsecondsSinceEpoch}',
                  'what': '',
                  'when': '',
                  'where': '',
                });
                h['treatments'] = treatments;
                _msg = null;
              });
            }),
          ],
        ),
        _Card(
          title: 'Allergies and medicines',
          children: [
            Field(
              label: 'Allergies',
              help: 'Medicines, latex, anaesthetics, foods.',
              controller: _allergies,
              maxLines: 3,
              maxLength: 500,
            ),
            Field(
              label: 'Medicines you take',
              help: 'Include blood thinners and supplements.',
              controller: _medicines,
              maxLines: 3,
              maxLength: 500,
            ),
          ],
        ),
        _Card(
          title: 'Health conditions',
          note: '${conditions.length} chosen',
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in _conditions)
                  PressScale(
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          conditions.contains(c) ? conditions.remove(c) : conditions.add(c);
                          h['conditions'] = conditions;
                          _msg = null;
                        });
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(
                          color: conditions.contains(c) ? _skyDeep.withValues(alpha: 0.25) : const Color(0x0FFFFFFF),
                          border: Border.all(
                            color: conditions.contains(c) ? _sky.withValues(alpha: 0.6) : Colors.transparent,
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          c,
                          style: T.body.copyWith(fontSize: 13.5, fontWeight: FontWeight.w500, color: T.fg),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        _Card(
          title: 'Preferences',
          children: [
            Field(
              label: 'Preferences',
              help: 'e.g. nervous about injections, prefer morning visits, prefer a woman dentist.',
              controller: _prefs,
              maxLines: 3,
              maxLength: 500,
            ),
          ],
        ),
        _result(_msg),
      ],
    );
  }
}

class _TreatmentRow extends StatefulWidget {
  const _TreatmentRow({super.key, required this.t, required this.onChanged, required this.onRemove});
  final J t;
  final VoidCallback onChanged, onRemove;
  @override
  State<_TreatmentRow> createState() => _TreatmentRowState();
}

class _TreatmentRowState extends State<_TreatmentRow> {
  late final _what = TextEditingController(text: widget.t['what'] as String);
  late final _when = TextEditingController(text: widget.t['when'] as String);
  late final _where = TextEditingController(text: widget.t['where'] as String);

  @override
  void dispose() {
    _what.dispose();
    _when.dispose();
    _where.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Rise(
    blur: 0,
    duration: const Duration(milliseconds: 300),
    child: Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 0),
      decoration: BoxDecoration(
        color: const Color(0x05FFFFFF),
        border: Border.all(color: T.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Field(
                  label: 'What',
                  hint: 'e.g. Filling',
                  controller: _what,
                  maxLength: 120,
                  onChanged: (v) {
                    widget.t['what'] = v;
                    widget.onChanged();
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 22),
                child: RoundIconButton(
                  'x',
                  label: 'Remove ${widget.t['what'] == '' ? 'treatment' : widget.t['what']}',
                  onTap: widget.onRemove,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Field(
                  label: 'When',
                  hint: 'e.g. 2024',
                  controller: _when,
                  maxLength: 30,
                  onChanged: (v) {
                    widget.t['when'] = v;
                    widget.onChanged();
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Field(
                  label: 'Where',
                  controller: _where,
                  maxLength: 120,
                  onChanged: (v) {
                    widget.t['where'] = v;
                    widget.onChanged();
                  },
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ],
      ),
    ),
  );
}
