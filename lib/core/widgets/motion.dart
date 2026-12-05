// Motion: one place for the entrances, transitions and little pops the section uses, so every screen
// moves the same way. All of it stands still when the phone asks to reduce motion.
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import 'ui.dart';

bool _still(BuildContext c) => MediaQuery.disableAnimationsOf(c);

/// A page of FMD Jobs: it slides in from the right while fading, and the page underneath eases left and dims.
Page<void> jobPage(GoRouterState s, Widget child) => CustomTransitionPage<void>(
  key: s.pageKey,
  child: child,
  transitionDuration: const Duration(milliseconds: 380),
  reverseTransitionDuration: const Duration(milliseconds: 300),
  transitionsBuilder: (context, a, b, child) {
    if (_still(context)) return child;
    final in_ = CurvedAnimation(parent: a, curve: fmdEase, reverseCurve: Curves.easeInCubic);
    final out = CurvedAnimation(parent: b, curve: fmdEase);
    return SlideTransition(
      position: Tween(begin: Offset.zero, end: const Offset(-0.08, 0)).animate(out),
      child: FadeTransition(
        opacity: Tween(begin: 1.0, end: 0.6).animate(out),
        child: SlideTransition(
          position: Tween(begin: const Offset(0.16, 0), end: Offset.zero).animate(in_),
          child: FadeTransition(opacity: in_, child: child),
        ),
      ),
    );
  },
);

/// Fades and rises into place when first shown. `index` staggers a list (the first few only, so a long list never
/// makes you wait). Keeps its state, so scrolling back doesn't replay it.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.index = 0, this.dy = 22, this.scale = 1});
  final Widget child;
  final int index;
  final double dy, scale;
  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final AnimationController _c;
  late final Animation<double> _t;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final delay = 55 * widget.index.clamp(0, 6);
    const run = 520;
    _c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: delay + run),
    );
    _t = CurvedAnimation(
      parent: _c,
      curve: Interval(delay / (delay + run), 1, curve: fmdEase),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _still(context) ? _c.value = 1 : _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (_, child) => Opacity(
        opacity: _t.value.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(0, (1 - _t.value) * widget.dy),
          child: widget.scale == 1
              ? child
              : Transform.scale(scale: widget.scale + (1 - widget.scale) * _t.value, child: child),
        ),
      ),
    );
  }
}

/// Counts up to [n] the first time it appears (and eases to a new number when it changes).
class CountUp extends StatelessWidget {
  const CountUp(this.n, {super.key, required this.builder});
  final int n;
  final Widget Function(int shown) builder;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: n.toDouble()),
    duration: _still(context) ? Duration.zero : const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => builder(v.round()),
  );
}

/// Swaps its child with a fade and a small scale, for a state that changes in place (applied, kept, status).
class Swap extends StatelessWidget {
  const Swap({super.key, required this.child, this.ms = 260, this.alignment = Alignment.center});
  final Widget child;
  final int ms;
  final AlignmentGeometry alignment;
  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: _still(context) ? Duration.zero : Duration(milliseconds: ms),
    curve: fmdEase,
    alignment: Alignment.topCenter,
    child: AnimatedSwitcher(
      duration: _still(context) ? Duration.zero : Duration(milliseconds: ms),
      switchInCurve: fmdEase,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(alignment: alignment, children: [...previous, ?current]),
      transitionBuilder: (c, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(a), child: c),
      ),
      child: child,
    ),
  );
}

/// The keep-for-later bookmark: it pops when it changes.
class KeepIcon extends StatelessWidget {
  const KeepIcon({super.key, required this.on, this.size = 20, this.off = T.muted});
  final bool on;
  final double size;
  final Color off;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: _still(context) ? Duration.zero : const Duration(milliseconds: 320),
    switchInCurve: Curves.elasticOut,
    switchOutCurve: Curves.easeIn,
    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
    child: FmdIcon(on ? 'bookmarked' : 'bookmark', key: ValueKey(on), size: size, color: on ? T.accent : off),
  );
}

/// A circle that draws itself with a check: the "done" moment after sending an application.
class DoneBadge extends StatelessWidget {
  const DoneBadge({super.key, this.size = 76});
  final double size;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: _still(context) ? Duration.zero : const Duration(milliseconds: 700),
    curve: Curves.elasticOut,
    onEnd: () => HapticFeedback.mediumImpact(),
    builder: (_, v, _) => Transform.scale(
      scale: v.clamp(0, 1.2),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: T.tint(T.ok),
          boxShadow: [BoxShadow(color: T.ok.withValues(alpha: .25 * v.clamp(0, 1)), blurRadius: 28, spreadRadius: 2)],
        ),
        alignment: Alignment.center,
        child: FmdIcon('check', size: size * 0.46, color: T.ok),
      ),
    ),
  );
}

/// A slow, soft glow behind a header: depth without a picture.
class Glow extends StatelessWidget {
  const Glow({super.key, this.color = T.accent, this.size = 280});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color.withValues(alpha: .28), color.withValues(alpha: 0)]),
      ),
    ),
  );
}

/// Bounces its child each time [on] turns true (a like, a keep): a quick swell and settle.
class Pop extends StatefulWidget {
  const Pop({super.key, required this.on, required this.child});
  final bool on;
  final Widget child;
  @override
  State<Pop> createState() => _PopState();
}

class _PopState extends State<Pop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));
  late final Animation<double> _s = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.38).chain(CurveTween(curve: Curves.easeOut)), weight: 28),
    TweenSequenceItem(tween: Tween(begin: 1.38, end: 1.0).chain(CurveTween(curve: Curves.elasticOut)), weight: 72),
  ]).animate(_c);

  @override
  void didUpdateWidget(Pop old) {
    super.didUpdateWidget(old);
    if (widget.on && !old.on && !_still(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _s, child: widget.child);
}

/// A big heart that swells over a photo and fades, for a double-tap like. Give it a new [n] each time.
class HeartBurst extends StatelessWidget {
  const HeartBurst(this.n, {super.key});
  final int n;
  @override
  Widget build(BuildContext context) {
    if (n == 0 || _still(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: Center(
        child: TweenAnimationBuilder<double>(
          key: ValueKey(n),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 820),
          builder: (_, v, _) => Opacity(
            opacity: v < .6 ? 1 : (1 - (v - .6) / .4).clamp(0, 1),
            child: Transform.scale(
              scale: Curves.elasticOut.transform((v * 1.6).clamp(0, 1)) * 1.05,
              child: const FmdIcon('heart', size: 96, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
