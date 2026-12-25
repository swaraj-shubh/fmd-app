import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';

/// A header with the FMD "Earth at night" picture behind it, darkened and tinted. The tint says what state it is in
/// (a green payment, an amber request); [trailing] is an optional picture on the right (the shield mascot).
class HeroBanner extends StatelessWidget {
  const HeroBanner({
    super.key,
    required this.child,
    this.tint = T.accent,
    this.trailing,
    this.radius = T.radius + 4,
    this.padding = const EdgeInsets.all(20),
    this.glow = true,
  });
  final Widget child;
  final Color tint;
  final Widget? trailing;
  final double radius;
  final EdgeInsets padding;
  final bool glow;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: glow
          ? [BoxShadow(color: tint.withValues(alpha: .28), blurRadius: 26, offset: const Offset(0, 10))]
          : null,
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/img/hero-earth.webp',
              fit: BoxFit.cover,
              alignment: const Alignment(-.3, .3),
              cacheWidth: 900,
              gaplessPlayback: true,
            ),
          ),
          // no colour wash: just a plain dark veil so white text stays readable
          Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: .42))),
          // a thin line of the state's colour along the bottom edge
          Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 3, color: tint)),
          if (trailing != null) Positioned(right: 6, top: 4, child: trailing!),
          Padding(padding: padding, child: child),
        ],
      ),
    ),
  );
}

/// The shield mascot, for headers about trust and safety.
class ShieldMascot extends StatelessWidget {
  const ShieldMascot({super.key, this.height = 120});
  final double height;
  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/img/mascot-shield-1024.webp', height: height, cacheHeight: 300, gaplessPlayback: true);
}

/// A ticket: the header on top, a dashed tear line with notches, the details, and a barcode strip drawn from [code].
class TicketCard extends StatelessWidget {
  const TicketCard({super.key, required this.header, required this.rows, this.code});
  final Widget header;
  final List<Widget> rows;
  final String? code;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: T.surface,
      borderRadius: BorderRadius.circular(T.radius + 4),
      border: Border.all(color: T.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        header,
        Row(
          children: [
            Container(
              width: 12,
              height: 26,
              decoration: const BoxDecoration(
                color: T.bg,
                borderRadius: BorderRadius.horizontal(right: Radius.circular(13)),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (_, c) => Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var i = 0; i < (c.maxWidth / 12).floor(); i++)
                      Container(width: 6, height: 1.5, color: T.border),
                  ],
                ),
              ),
            ),
            Container(
              width: 12,
              height: 26,
              decoration: const BoxDecoration(
                color: T.bg,
                borderRadius: BorderRadius.horizontal(left: Radius.circular(13)),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
          child: Column(children: rows),
        ),
        if (code != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
            child: SizedBox(
              height: 46,
              width: double.infinity,
              child: CustomPaint(painter: _BarcodePainter(code!)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 16),
            child: Text(code!, style: T.small.copyWith(letterSpacing: 2.2, fontSize: 11)),
          ),
        ] else
          const SizedBox(height: 10),
      ],
    ),
  );
}

/// Bars from the code's letters: the same code always draws the same strip. Decoration only, it is not a scannable code.
class _BarcodePainter extends CustomPainter {
  _BarcodePainter(this.code);
  final String code;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = T.fg.withValues(alpha: .85);
    var x = 0.0;
    var i = 0;
    final units = code.codeUnits;
    while (x < s.width) {
      final u = units[i % units.length] + i * 7;
      final w = 1.0 + (u % 3);
      if (i.isEven) canvas.drawRect(Rect.fromLTWH(x, 0, w, s.height), p);
      x += w + 1.5 + (u % 2);
      i++;
    }
  }

  @override
  bool shouldRepaint(_BarcodePainter o) => o.code != code;
}
