import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../api/api_error.dart';
import '../rules/rules.dart' as rules;
import 'icons.dart';

export 'icons.dart';

// ───────────────────────────── buttons ─────────────────────────────

enum BtnKind { primary, secondary, danger, ghost }

/// Shows [busyLabel] while [onPressed]'s future runs and can't be pressed twice.
class Btn extends StatefulWidget {
  const Btn(
    this.label, {
    super.key,
    this.onPressed,
    this.busyLabel,
    this.kind = BtnKind.primary,
    this.small = false,
    this.icon,
    this.expand,
  });
  final String label;
  final String? busyLabel;
  final FutureOr<void> Function()? onPressed;
  final BtnKind kind;
  final bool small;
  final String? icon;
  final bool? expand;

  const Btn.secondary(
    this.label, {
    super.key,
    this.onPressed,
    this.busyLabel,
    this.small = false,
    this.icon,
    this.expand,
  }) : kind = BtnKind.secondary;
  const Btn.small(
    this.label, {
    super.key,
    this.onPressed,
    this.busyLabel,
    this.kind = BtnKind.secondary,
    this.icon,
    this.expand,
  }) : small = true;

  @override
  State<Btn> createState() => _BtnState();
}

class _BtnState extends State<Btn> {
  bool _busy = false;

  Future<void> _tap() async {
    if (_busy || widget.onPressed == null) return;
    final r = widget.onPressed!();
    if (r is! Future) return;
    setState(() => _busy = true);
    try {
      await r;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kind;
    final enabled = widget.onPressed != null && !_busy;
    final (bg, fg, side) = switch (k) {
      BtnKind.primary => (T.primary, T.onPrimary, BorderSide.none),
      BtnKind.secondary => (T.surface, T.fg, const BorderSide(color: T.border)),
      BtnKind.danger => (T.tint(T.error), T.error, BorderSide.none),
      BtnKind.ghost => (Colors.transparent, T.accent, BorderSide.none),
    };
    final h = widget.small ? 38.0 : 50.0;
    final text = _busy ? (widget.busyLabel ?? widget.label) : widget.label;
    final expand = widget.expand ?? !widget.small;
    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: fg)),
          )
        else if (widget.icon != null)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: FmdIcon(widget.icon!, size: 18, color: fg),
          ),
        Flexible(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: widget.small ? 13 : 15, height: 1.2),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      enabled: enabled,
      child: Opacity(
        opacity: widget.onPressed == null ? .45 : 1,
        child: PressScale(
          enabled: enabled,
          child: Material(
            color: bg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(widget.small ? 999 : T.radius),
              side: side,
            ),
            child: InkWell(
              onTap: enabled ? _tap : null,
              borderRadius: BorderRadius.circular(widget.small ? 999 : T.radius),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: h < 44 ? 44 : h),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: widget.small ? 16 : 20, vertical: 8),
                  child: Center(widthFactor: 1, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A text link with a ≥44 px touch target.
class LinkText extends StatelessWidget {
  const LinkText(this.text, {super.key, required this.onTap, this.style, this.align});
  final String text;
  final VoidCallback onTap;
  final TextStyle? style;
  final Alignment? align;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(
          alignment: align ?? Alignment.centerLeft,
          widthFactor: align == null ? 1 : null,
          child: Text(
            text,
            style: style ?? const TextStyle(color: T.accent, fontWeight: FontWeight.w600, fontSize: 13.5),
          ),
        ),
      ),
    ),
  );
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton(this.icon, {super.key, required this.label, required this.onTap, this.size = 40});
  final String icon, label;
  final VoidCallback? onTap;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Tooltip(
      message: label,
      child: Material(
        color: T.surface,
        shape: const CircleBorder(side: BorderSide(color: T.border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: size < 44 ? 44 : size,
            child: Center(child: FmdIcon(icon, size: 20)),
          ),
        ),
      ),
    ),
  );
}

// ───────────────────────────── fields ─────────────────────────────

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.label, {super.key, this.optional = false, this.optionalText = '(optional)'});
  final String label;
  final bool optional;
  final String optionalText;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text.rich(
      TextSpan(
        text: label,
        style: T.label,
        children: [
          if (optional)
            TextSpan(
              text: ' $optionalText',
              style: T.label.copyWith(color: T.muted, fontWeight: FontWeight.w500),
            ),
        ],
      ),
    ),
  );
}

class Field extends StatelessWidget {
  const Field({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.help,
    this.optional = false,
    this.keyboard,
    this.obscure = false,
    this.suffix,
    this.prefix,
    this.maxLength,
    this.maxLines = 1,
    this.autofill,
    this.formatters,
    this.onChanged,
    this.onSubmitted,
    this.onFocusLost,
    this.enabled = true,
    this.capitalization = TextCapitalization.none,
    this.action,
    this.showCounter = false,
    this.fieldKey,
  });
  final String label;
  final TextEditingController? controller;
  final String? hint, help;
  final bool optional, obscure, enabled, showCounter;
  final TextInputType? keyboard;
  final Widget? suffix, prefix;
  final int? maxLength;
  final int maxLines;
  final Iterable<String>? autofill;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged, onSubmitted;
  final VoidCallback? onFocusLost;
  final TextCapitalization capitalization;
  final TextInputAction? action;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    Widget input = TextField(
      key: fieldKey,
      controller: controller,
      enabled: enabled,
      obscureText: obscure,
      keyboardType: keyboard,
      maxLength: maxLength,
      maxLines: obscure ? 1 : maxLines,
      minLines: maxLines > 1 ? 3 : null,
      autofillHints: autofill,
      inputFormatters: formatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textCapitalization: capitalization,
      textInputAction: action,
      style: T.body.copyWith(fontSize: 15),
      decoration: InputDecoration(
        hintText: hint,
        suffixIcon: suffix,
        prefixIcon: prefix,
        counterText: showCounter ? null : '',
        counterStyle: T.small,
      ),
    );
    if (onFocusLost != null) {
      input = Focus(onFocusChange: (f) => f ? null : onFocusLost!(), child: input);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label.isNotEmpty) FieldLabel(label, optional: optional),
          input,
          if (help != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(help!, style: T.small),
            ),
        ],
      ),
    );
  }
}

/// A mobile number with a country picker (India by default), like the web's PhoneField. The number
/// is typed without its country code; the parent keeps [country] and reads the E.164 form with
/// `rules.toPhone(controller.text, country)`.
class PhoneField extends StatelessWidget {
  const PhoneField({
    super.key,
    required this.controller,
    required this.country,
    required this.onCountry,
    this.label = 'Mobile Number',
    this.optional = false,
    this.onChanged,
  });
  final TextEditingController controller;
  final String country;
  final ValueChanged<String> onCountry;
  final String label;
  final bool optional;
  final ValueChanged<String>? onChanged;

  Future<void> _pick(BuildContext context) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CountrySheet(selected: country),
    );
    if (picked != null) onCountry(picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = rules.countryFor(country);
    final india = c.code == rules.defaultCountry;
    return Field(
      label: label,
      optional: optional,
      controller: controller,
      hint: india ? '98765 43210' : 'Mobile number',
      keyboard: TextInputType.phone,
      autofill: const [AutofillHints.telephoneNumberNational],
      formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ()-]')), LengthLimitingTextInputFormatter(20)],
      onChanged: onChanged,
      prefix: Semantics(
        button: true,
        label: 'Country code, ${c.name} ${c.dial}. Tap to change.',
        child: InkWell(
          onTap: () => _pick(context),
          child: Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: const BoxDecoration(
              border: Border(right: BorderSide(color: T.border)),
            ),
            // Only as wide as the code: a plain centred box fills the field and leaves no room for the number.
            child: Align(
              widthFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${c.code} ${c.dial}',
                    style: T.body.copyWith(color: T.muted, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.arrow_drop_down, size: 20, color: T.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountrySheet extends StatefulWidget {
  const _CountrySheet({required this.selected});
  final String selected;
  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = [
      for (final c in rules.countries)
        if (q.isEmpty || c.name.toLowerCase().contains(q) || c.dial.contains(q) || c.code.toLowerCase() == q) c,
    ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 8),
              child: TextField(
                autofocus: false,
                decoration: const InputDecoration(hintText: 'Search country or code'),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final c = list[i];
                  return ListTile(
                    title: Text(c.name, style: T.body),
                    trailing: Text(c.dial, style: T.bodyMuted),
                    selected: c.code == widget.selected,
                    onTap: () => Navigator.of(context).pop(c.code),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Password',
    this.checklist = false,
    this.newPassword = false,
    this.trailing,
  });
  final TextEditingController controller;
  final String label;
  final bool checklist, newPassword;
  final Widget? trailing;
  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _show = false;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Field(
        label: widget.label,
        controller: widget.controller,
        obscure: !_show,
        maxLength: 128,
        autofill: [widget.newPassword ? AutofillHints.newPassword : AutofillHints.password],
        onChanged: widget.checklist ? (_) => setState(() {}) : null,
        suffix: IconButton(
          tooltip: _show ? 'Hide password' : 'Show password',
          onPressed: () => setState(() => _show = !_show),
          icon: FmdIcon(_show ? 'eyeoff' : 'eye', size: 20, color: T.muted),
        ),
      ),
      if (widget.trailing != null) Transform.translate(offset: const Offset(0, -10), child: widget.trailing!),
      if (widget.checklist) PasswordChecklist(widget.controller.text),
    ],
  );
}

/// Live checklist, 2 columns, green tick when met.
class PasswordChecklist extends StatelessWidget {
  const PasswordChecklist(this.password, {super.key});
  final String password;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 0, bottom: 14),
    child: LayoutBuilder(
      builder: (context, c) {
        final w = (c.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final (label, ok) in rules.passwordRules)
              SizedBox(
                width: w,
                child: Semantics(
                  container: true,
                  label: '$label, ${ok(password) ? 'done' : 'not yet'}',
                  excludeSemantics: true,
                  child: Row(
                    children: [
                      FmdIcon(ok(password) ? 'check' : 'x', size: 14, color: ok(password) ? T.ok : T.muted),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label[0].toUpperCase() + label.substring(1),
                          style: T.small.copyWith(color: ok(password) ? T.ok : T.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// Wide 6-digit OTP field with one-time-code autofill.
class OtpField extends StatelessWidget {
  const OtpField({super.key, required this.controller, this.onCompleted});
  final TextEditingController controller;
  final ValueChanged<String>? onCompleted;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FieldLabel('OTP'),
        TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          textAlign: TextAlign.center,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (v) => v.length == 6 ? onCompleted?.call(v) : null,
          style: const TextStyle(fontSize: 24, letterSpacing: 12, fontWeight: FontWeight.w700, color: T.fg),
          decoration: const InputDecoration(counterText: '', hintText: '••••••'),
        ),
      ],
    ),
  );
}

class CheckRow extends StatelessWidget {
  const CheckRow({super.key, required this.value, required this.onChanged, required this.label});
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget label;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: value,
              onChanged: (v) => onChanged(v ?? false),
              materialTapTargetSize: MaterialTapTargetSize.padded,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 13),
                child: DefaultTextStyle(style: T.bodyMuted, child: label),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A dropdown in field style. [items]: value → label.
class SelectField<V> extends StatelessWidget {
  const SelectField({
    super.key,
    required this.label,
    required this.items,
    required this.value,
    required this.onChanged,
    this.optional = false,
    this.hint = 'Choose…',
  });
  final String label, hint;
  final Map<V, String> items;
  final V? value;
  final ValueChanged<V?>? onChanged;
  final bool optional;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(label, optional: optional),
        DropdownButtonFormField<V>(
          initialValue: items.containsKey(value) ? value : null,
          isExpanded: true,
          dropdownColor: T.surface2,
          borderRadius: BorderRadius.circular(T.radiusSm),
          hint: Text(hint, style: T.bodyMuted),
          icon: const FmdIcon('down', size: 18, color: T.muted),
          items: [
            for (final e in items.entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis, style: T.body),
              ),
          ],
          onChanged: onChanged,
        ),
      ],
    ),
  );
}

// ───────────────────────────── display ─────────────────────────────

/// iPhone-style press: the control shrinks a little while a finger is on it.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;
  void _set(bool v) {
    if (widget.enabled && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _down ? 0.97 : 1,
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

class CardBox extends StatelessWidget {
  const CardBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(T.pad),
    this.onTap,
    this.color,
    this.edge,
  });
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;

  /// A coloured left edge (banner cards).
  final Color? edge;
  @override
  Widget build(BuildContext context) {
    Widget c = Padding(padding: padding, child: child);
    if (edge != null) {
      c = IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: edge),
            Expanded(child: c),
          ],
        ),
      );
    }
    final card = Material(
      color: color ?? T.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(T.radius),
        side: const BorderSide(color: T.border),
      ),
      child: onTap == null ? c : InkWell(onTap: onTap, child: c),
    );
    return onTap == null ? card : PressScale(child: card);
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = T.accent, this.icon});
  final String text;
  final Color color;
  final String? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(color: T.tint(color), borderRadius: BorderRadius.circular(999)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FmdIcon(icon!, size: 12, color: color),
          ),
        Flexible(
          child: Text(
            text,
            style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.2),
          ),
        ),
      ],
    ),
  );
}

/// Badge for a dentist's verification_status.
Pill statusBadge(String status) => switch (status) {
  'verified' => const Pill('Registration verified', color: T.ok, icon: 'check'),
  'pending' => const Pill('In review', color: T.info),
  'rejected' => const Pill('Not approved', color: T.error),
  _ => const Pill('Not verified', color: T.warning),
};

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: T.eyebrow.copyWith(color: color));
}

/// Inline error box above the main button: the API's own message.
class ErrorBox extends StatelessWidget {
  const ErrorBox(this.message, {super.key});
  final String? message;
  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: T.tint(T.error), borderRadius: BorderRadius.circular(T.radiusSm)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: FmdIcon('alert', size: 16, color: T.error),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(message!, style: const TextStyle(color: T.error, fontSize: 13, height: 1.4)),
            ),
          ],
        ),
      ),
    );
  }
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.color = T.info, this.icon = 'info', this.child});
  final String text;
  final Color color;
  final String icon;
  final Widget? child;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: T.tint(color), borderRadius: BorderRadius.circular(T.radiusSm)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: FmdIcon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: T.body.copyWith(fontSize: 13)),
              ?child,
            ],
          ),
        ),
      ],
    ),
  );
}

/// Swaps tab content with a fade and a short slide in the direction of travel (the next tab comes in from the
/// right, the previous from the left). [index] is the tab's position; "reduce motion" swaps instantly.
class TabSwitch extends StatefulWidget {
  const TabSwitch({super.key, required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  State<TabSwitch> createState() => _TabSwitchState();
}

class _TabSwitchState extends State<TabSwitch> {
  int _dir = 1;

  @override
  void didUpdateWidget(TabSwitch old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _dir = widget.index > old.index ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) {
    final key = ValueKey(widget.index);
    final child = KeyedSubtree(key: key, child: widget.child);
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: fmdEase,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [
          // The leaving tab floats on top of the layout so the page doesn't keep its height while it fades.
          for (final p in previous) Positioned(top: 0, left: 0, right: 0, child: IgnorePointer(child: p)),
          ?current,
        ],
      ),
      transitionBuilder: (c, anim) {
        final from = (c.key == key ? _dir : -_dir) * 0.07;
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(begin: Offset(from, 0), end: Offset.zero).animate(anim),
            child: c,
          ),
        );
      },
      child: child,
    );
  }
}

/// The pill tab control: the highlight slides to the chosen tab (iPhone's segmented control).
class Segmented extends StatelessWidget {
  const Segmented({super.key, required this.tabs, required this.index, required this.onChanged});
  final List<String> tabs;
  final int index;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final n = tabs.length;
    final dur = still ? Duration.zero : const Duration(milliseconds: 280);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: T.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: T.border),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: dur,
              curve: fmdEase,
              alignment: Alignment(n < 2 ? 0 : -1 + 2 * index / (n - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                heightFactor: 1,
                child: Container(
                  decoration: BoxDecoration(
                    color: T.surface2,
                    border: Border.all(color: T.border),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < n; i++)
                Expanded(
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (i != index) HapticFeedback.selectionClick();
                        onChanged(i);
                      },
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        alignment: Alignment.center,
                        child: AnimatedDefaultTextStyle(
                          duration: dur,
                          style: TextStyle(
                            fontFamily: T.font,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: i == index ? T.fg : T.muted,
                          ),
                          child: Text(tabs[i], textAlign: TextAlign.center),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class ProgressBar extends StatelessWidget {
  const ProgressBar(this.value, {super.key, this.color = T.accent, this.height = 6});
  final double value;
  final Color color;
  final double height;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(99),
    child: LinearProgressIndicator(
      value: value.clamp(0, 1),
      minHeight: height,
      color: color,
      backgroundColor: T.surface2,
    ),
  );
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.image, this.size = 56});
  final String name;
  final ImageProvider? image;
  final double size;
  @override
  Widget build(BuildContext context) {
    final initial = name.replaceFirst(RegExp(r'^dr\.?\s+', caseSensitive: false), '').trim();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: T.soft,
          shape: BoxShape.circle,
          border: Border.all(color: T.border),
          image: image == null ? null : DecorationImage(image: image!, fit: BoxFit.cover),
        ),
        alignment: Alignment.center,
        child: image != null
            ? null
            : Text(
                initial.isEmpty ? '?' : initial[0].toUpperCase(),
                style: TextStyle(color: T.accent, fontWeight: FontWeight.w700, fontSize: size * .38),
              ),
      ),
    );
  }
}

/// A label/value row for read-only details.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.muted = false});
  final String label;
  final String? value;
  final bool muted;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 130, child: Text(label, style: T.bodyMuted)),
          Expanded(
            child: Text(
              value == null || value!.isEmpty ? 'Not added' : value!,
              style: (value == null || value!.isEmpty || muted) ? T.bodyMuted : T.body,
            ),
          ),
        ],
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing, this.sub});
  final String text;
  final String? sub;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(text, style: T.h3.copyWith(fontSize: 16))),
              if (sub != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(sub!, style: T.small),
                ),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class Gap extends StatelessWidget {
  const Gap(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(height: size, width: size);
}

// ───────────────────────────── states ─────────────────────────────

class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.height = 16, this.width, this.radius = 8});
  final double height;
  final double? width;
  final double radius;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _c.stop() : _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: .45, end: 1.0).animate(_c),
    child: Container(
      height: widget.height,
      width: widget.width,
      decoration: BoxDecoration(color: T.surface2, borderRadius: BorderRadius.circular(widget.radius)),
    ),
  );
}

/// A list of card-shaped skeletons.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 3, this.height = 120});
  final int count;
  final double height;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: Column(
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Skeleton(height: height, radius: T.radius),
          ),
      ],
    ),
  );
}

class StateView extends StatelessWidget {
  const StateView({super.key, required this.icon, required this.title, this.body, this.action});
  final String icon, title;
  final String? body;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
    child: Column(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: const BoxDecoration(color: T.surface2, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: FmdIcon(icon, size: 26, color: T.muted),
        ),
        const Gap(14),
        Text(title, textAlign: TextAlign.center, style: T.h3),
        if (body != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(body!, textAlign: TextAlign.center, style: T.bodyMuted),
          ),
        if (action != null) Padding(padding: const EdgeInsets.only(top: 16), child: action!),
      ],
    ),
  );
}

/// Error with retry; offline gets its own wording.
class ErrorView extends StatelessWidget {
  const ErrorView(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    final e = ApiError.from(error);
    return StateView(
      icon: e.offline ? 'wifioff' : 'alert',
      title: e.offline ? "You're offline" : "Couldn't load this",
      body: e.offline ? 'Check your connection and try again.' : e.message,
      action: onRetry == null ? null : Btn.small('Try again', icon: 'refresh', onPressed: onRetry),
    );
  }
}

void toast(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? body,
  required String ok,
  bool danger = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title, style: T.h3.copyWith(fontSize: 17)),
        content: body == null ? null : Text(body, style: T.bodyMuted),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel', style: TextStyle(color: T.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              ok,
              style: TextStyle(color: danger ? T.error : T.accent, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ) ??
    false;
