import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/ui.dart';
import '../../business/business_repository.dart' show rupees;
import '../data/payments_repository.dart';

/// Brand colour of SaveIN's offer in the checkout.
const saveinGreen = Color(0xFF2DD4BF);

const banks = {
  'HDFC': 'HDFC Bank',
  'ICIC': 'ICICI Bank',
  'SBIN': 'State Bank of India',
  'UTIB': 'Axis Bank',
  'KKBK': 'Kotak Mahindra Bank',
  'YESB': 'Yes Bank',
  'IDFB': 'IDFC First Bank',
};
const wallets = {'paytm': 'Paytm', 'phonepe': 'PhonePe', 'amazonpay': 'Amazon Pay', 'mobikwik': 'MobiKwik'};

/// Groups digits as you type: 4111 1111 1111 1111.
class _CardNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) {
    final d = v.text.replaceAll(RegExp(r'\D'), '');
    final t = [for (var i = 0; i < d.length && i < 19; i += 4) d.substring(i, i + 4 > d.length ? d.length : i + 4)]
        .join(' ');
    return TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
  }
}

/// MM/YY, adding the slash itself.
class _ExpiryFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) {
    var d = v.text.replaceAll(RegExp(r'\D'), '');
    if (d.length > 4) d = d.substring(0, 4);
    final t = d.length > 2
        ? '${d.substring(0, 2)}/${d.substring(2)}'
        : (d.length == 2 && old.text.length < v.text.length ? '$d/' : d);
    return TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
  }
}

/// A form reports the body to pay with whenever it changes, or null while it is incomplete.
typedef BodyChanged = void Function(Map<String, Object?>? body);

class UpiForm extends StatefulWidget {
  const UpiForm({super.key, required this.onBody});
  final BodyChanged onBody;
  @override
  State<UpiForm> createState() => _UpiFormState();
}

class _UpiFormState extends State<UpiForm> {
  final _vpa = TextEditingController();

  void _changed() {
    final v = _vpa.text.trim();
    widget.onBody(RegExp(r'^[\w.\-]{2,}@[a-zA-Z]{2,}$').hasMatch(v) ? {'method': 'upi', 'vpa': v} : null);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onBody(null));
  }

  @override
  void dispose() {
    _vpa.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Field(
        label: 'UPI ID',
        controller: _vpa,
        hint: 'name@okhdfcbank',
        keyboard: TextInputType.emailAddress,
        help: 'You will get a request in your UPI app. Open it and approve.',
        onChanged: (_) => _changed(),
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final v in const ['success@razorpay', 'failure@razorpay'])
            ActionChip(
              label: Text(v, style: T.small.copyWith(color: T.fg)),
              backgroundColor: T.surface2,
              side: const BorderSide(color: T.border),
              onPressed: () {
                _vpa.text = v;
                _changed();
              },
            ),
        ],
      ),
    ],
  );
}

/// Card number, expiry, CVV and name; used by the card method and by the EMI method (SaveIN is paid on a card).
class CardFields extends StatefulWidget {
  const CardFields({super.key, required this.onChanged, this.name = ''});
  final void Function(Map<String, String>? card) onChanged;
  final String name;
  @override
  State<CardFields> createState() => _CardFieldsState();
}

class _CardFieldsState extends State<CardFields> {
  final _number = TextEditingController(), _expiry = TextEditingController(), _cvv = TextEditingController();
  late final _name = TextEditingController(text: widget.name);

  void _changed() {
    final n = _number.text.replaceAll(' ', '');
    final ok = n.length >= 13 && _expiry.text.length == 5 && _cvv.text.length >= 3 && _name.text.trim().length >= 2;
    widget.onChanged(ok ? {'number': n, 'expiry': _expiry.text, 'cvv': _cvv.text, 'name': _name.text.trim()} : null);
  }

  @override
  void dispose() {
    for (final c in [_number, _expiry, _cvv, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Field(
        label: 'Card number',
        controller: _number,
        hint: '1234 5678 9012 3456',
        keyboard: TextInputType.number,
        formatters: [_CardNumberFormatter()],
        autofill: const [AutofillHints.creditCardNumber],
        onChanged: (_) => _changed(),
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Field(
              label: 'Expiry',
              controller: _expiry,
              hint: 'MM/YY',
              keyboard: TextInputType.number,
              formatters: [_ExpiryFormatter()],
              onChanged: (_) => _changed(),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Field(
              label: 'CVV',
              controller: _cvv,
              hint: '•••',
              obscure: true,
              keyboard: TextInputType.number,
              maxLength: 4,
              formatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => _changed(),
            ),
          ),
        ],
      ),
      Field(
        label: 'Name on card',
        controller: _name,
        capitalization: TextCapitalization.words,
        onChanged: (_) => _changed(),
      ),
    ],
  );
}

class CardForm extends StatelessWidget {
  const CardForm({super.key, required this.onBody, this.name = ''});
  final BodyChanged onBody;
  final String name;
  @override
  Widget build(BuildContext context) =>
      CardFields(name: name, onChanged: (c) => onBody(c == null ? null : {'method': 'card', ...c}));
}

class ChoiceChips extends StatelessWidget {
  const ChoiceChips({super.key, required this.items, required this.value, required this.onChanged});
  final Map<String, String> items;
  final String? value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final e in items.entries)
        Semantics(
          button: true,
          selected: value == e.key,
          child: GestureDetector(
            onTap: () => onChanged(e.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: value == e.key ? T.soft : T.surface2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: value == e.key ? T.accent : T.border, width: value == e.key ? 1.5 : 1),
              ),
              child: Text(e.value, style: T.label.copyWith(color: value == e.key ? T.accent : T.fg)),
            ),
          ),
        ),
    ],
  );
}

class ListedForm extends StatefulWidget {
  const ListedForm({super.key, required this.method, required this.items, required this.onBody});
  final String method; // netbanking | wallet
  final Map<String, String> items;
  final BodyChanged onBody;
  @override
  State<ListedForm> createState() => _ListedFormState();
}

class _ListedFormState extends State<ListedForm> {
  String? _pick;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onBody(null));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(widget.method == 'wallet' ? 'Choose a wallet' : 'Choose your bank', style: T.label),
      const Gap(10),
      ChoiceChips(
        items: widget.items,
        value: _pick,
        onChanged: (v) {
          setState(() => _pick = v);
          widget.onBody({'method': widget.method, if (widget.method == 'wallet') 'wallet': v else 'bank': v});
        },
      ),
      const Gap(6),
      Text('You will be taken to a ${widget.method == 'wallet' ? 'wallet' : 'bank'} page to finish.', style: T.small),
    ],
  );
}

/// SaveIN no-cost EMI: pick a plan, tell SaveIN who you are (PAN, the number linked to your card) and give the card.
class EmiForm extends StatefulWidget {
  const EmiForm({super.key, required this.order, required this.onBody, this.mobile = '', this.name = ''});
  final PayOrder order;
  final BodyChanged onBody;
  final String mobile, name;
  @override
  State<EmiForm> createState() => _EmiFormState();
}

class _EmiFormState extends State<EmiForm> {
  int? _months;
  Map<String, String>? _card;
  final _pan = TextEditingController();
  late final _mobile = TextEditingController(text: widget.mobile);
  bool _agree = false;

  void _changed() {
    final ok =
        _months != null &&
        _card != null &&
        RegExp(r'^[A-Za-z]{5}[0-9]{4}[A-Za-z]$').hasMatch(_pan.text.trim()) &&
        _mobile.text.replaceAll(RegExp(r'\D'), '').length >= 10 &&
        _agree;
    widget.onBody(
      ok
          ? {
              'method': 'emi',
              'months': _months,
              'pan': _pan.text.trim().toUpperCase(),
              'mobile': _mobile.text.trim(),
              'card': _card,
            }
          : null,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onBody(null));
  }

  @override
  void dispose() {
    _pan.dispose();
    _mobile.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: saveinGreen.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
          child: Text(
            'SaveIN splits this bill into equal monthly instalments on your credit card. No-cost: no interest and no '
            'processing fee. It checks eligibility in seconds.',
            style: T.small.copyWith(color: T.fg),
          ),
        ),
        const Gap(14),
        Text('Choose a plan', style: T.label),
        const Gap(8),
        for (final p in o.emiPlans)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              button: true,
              selected: _months == p.months,
              child: GestureDetector(
                onTap: () {
                  setState(() => _months = p.months);
                  _changed();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _months == p.months ? saveinGreen.withValues(alpha: .1) : T.surface2,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _months == p.months ? saveinGreen : T.border,
                      width: _months == p.months ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${rupees(p.perMonth)} × ${p.months} months', style: T.label.copyWith(fontSize: 14)),
                            Text('Total ${rupees(p.total)} · interest ₹0', style: T.small),
                          ],
                        ),
                      ),
                      const Pill('No-cost', color: saveinGreen),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const Gap(8),
        Field(
          label: 'PAN',
          controller: _pan,
          hint: 'ABCDE1234F',
          capitalization: TextCapitalization.characters,
          maxLength: 10,
          help: 'SaveIN uses it only to check your eligibility.',
          formatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]'))],
          onChanged: (_) => _changed(),
        ),
        Field(
          label: 'Mobile number linked to your card',
          controller: _mobile,
          keyboard: TextInputType.phone,
          onChanged: (_) => _changed(),
        ),
        const Text(
          'Credit card',
          style: TextStyle(color: T.fg, fontWeight: FontWeight.w600),
        ),
        const Gap(8),
        CardFields(
          name: widget.name,
          onChanged: (c) {
            _card = c;
            _changed();
          },
        ),
        CheckRow(
          value: _agree,
          onChanged: (v) {
            setState(() => _agree = v);
            _changed();
          },
          label: const Text('I agree to SaveIN charging my card each month for this EMI.'),
        ),
      ],
    );
  }
}
