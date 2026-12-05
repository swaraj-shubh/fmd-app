// How the tabs move. Drag left or right anywhere (except on something that scrolls sideways, which keeps its own swipe)
// and the next page follows your finger; let go and it settles into place or springs back. Tapping a tab in the dock plays
// the same slide. Pages move side by side, the one leaving shrinks a little and rounds its corners like a card: no fading.
// Every tab keeps its state; only the pages in motion are drawn. A page that isn't ready shows a skeleton.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme/tokens.dart';
import '../core/widgets/ui.dart';

/// Set before a jump that has its own transition (the mascot portal): the next tab change doesn't slide.
class TabSlide {
  static bool skipNext = false;
}

class TabSlider extends StatefulWidget {
  const TabSlider({super.key, required this.current, required this.children, required this.order, required this.onGo});

  /// The shell's current branch.
  final int current;

  /// One navigator per branch, in branch order.
  final List<Widget> children;

  /// Branch numbers in the order the dock shows them: it decides which side a tab slides from.
  final List<int> order;

  /// Switches the shell to a branch.
  final void Function(int branch) onGo;
  @override
  State<TabSlider> createState() => _TabSliderState();
}

class _TabSliderState extends State<TabSlider> with SingleTickerProviderStateMixin {
  // One number says where the pages are: [_p] is a position in the dock (2.0 = the third tab centred, 2.5 = halfway to
  // the fourth). The finger sets it, taps animate it, and every page is drawn at (its place - _p) screen widths, so a
  // jump from tab 2 to 5 sweeps through 3 and 4 on the way.
  late final AnimationController _c = AnimationController(vsync: this);
  double _p = 0, _p0 = 0, _p1 = 0;
  Curve _curve = Curves.easeOutCubic;
  bool _dragging = false;
  double _base = 0; // where the finger started
  int? _target; // dock position being settled to

  int _pos(int branch) => widget.order.indexOf(branch);
  int get _n => widget.order.length;
  bool get _moving => _dragging || _c.isAnimating;

  @override
  void initState() {
    super.initState();
    _p = _p0 = _p1 = math.max(0, _pos(widget.current)).toDouble();
    _c.addListener(() {
      if (_c.isAnimating || _c.isCompleted) setState(() => _p = _p0 + (_p1 - _p0) * _curve.transform(_c.value));
    });
  }

  /// Glide to dock position [to], quickly: about 120 ms per tab passed, never longer than 0.6 s.
  void _glide(double to, {double? speed}) {
    _p0 = _p;
    _p1 = to;
    final d = (to - _p).abs();
    _curve = d > 1.05 ? Curves.easeInOutSine : Curves.easeOutCubic;
    final ms = speed != null ? (110 + 170 * d).round() : (150 + 85 * d).round().clamp(150, 600);
    _c.duration = Duration(milliseconds: ms);
    _c.forward(from: 0);
  }

  @override
  void didUpdateWidget(TabSlider old) {
    super.didUpdateWidget(old);
    final to = _pos(widget.current);
    if (old.current == widget.current || to < 0) return;
    if (_dragging || _target == to) return; // the finger already is, or was, taking it there
    if (TabSlide.skipNext || MediaQuery.disableAnimationsOf(context)) {
      TabSlide.skipNext = false;
      _c.stop();
      _p = _p0 = _p1 = to.toDouble();
      return;
    }
    _target = to;
    _glide(to.toDouble());
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  // ── Finger ──
  void _start(DragStartDetails d) {
    if (_c.isAnimating || _pos(widget.current) < 0) return;
    _dragging = true;
    _base = _p;
    _target = null;
  }

  void _update(DragUpdateDetails d) {
    if (!_dragging) return;
    final w = MediaQuery.sizeOf(context).width;
    var p = _p - d.delta.dx / w; // dragging left moves forward
    final max = (_n - 1).toDouble();
    // Past either end it gives a little, then resists.
    if (p < 0) p = _p < 0 ? _p - d.delta.dx / w * 0.35 : p * 0.35;
    if (p > max) p = _p > max ? _p - d.delta.dx / w * 0.35 : max + (p - max) * 0.35;
    setState(() {
      _p = p;
      _p0 = _p1 = p;
    });
  }

  void _end(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final v = -(d.primaryVelocity ?? 0) / MediaQuery.sizeOf(context).width; // screens per second, forward positive
    var to = _p.round();
    if (v > 1.2) to = _p.ceil();
    if (v < -1.2) to = _p.floor();
    to = to.clamp(0, _n - 1);
    if (to != _base.round()) HapticFeedback.selectionClick();
    _target = to;
    _glide(to.toDouble(), speed: v.abs());
    if (to != _pos(widget.current)) widget.onGo(widget.order[to]);
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final inDock = _pos(widget.current) >= 0;
    final settled = !_moving && (_p - _p.roundToDouble()).abs() < 0.001;
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        HorizontalDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
          HorizontalDragGestureRecognizer.new,
          (r) => r
            ..onStart = _start
            ..onUpdate = _update
            ..onEnd = _end
            ..onCancel = () => _end(DragEndDetails()),
        ),
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var b = 0; b < widget.children.length; b++)
            () {
              final k = _pos(b);
              // A tab outside the dock (opened from a card) is just shown when current.
              if (k < 0) return _slot(active: !inDock && b == widget.current, child: widget.children[b]);
              final o = k - _p;
              final child = _ready(widget.children[b]);
              if (settled) return _slot(active: b == widget.current, child: child);
              return _slot(active: o.abs() < 1, child: _card(child, o, w));
            }(),
        ],
      ),
    );
  }

  /// A page [o] screen widths from the middle: it shrinks and rounds off as it leaves.
  Widget _card(Widget child, double o, double w) {
    final a = o.abs().clamp(0.0, 1.0);
    return Transform.translate(
      offset: Offset(o * w, 0),
      child: Transform.scale(
        scale: 1 - 0.07 * a,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(34 * a),
          child: ColoredBox(color: T.bg, child: child),
        ),
      ),
    );
  }

  /// A tab that isn't built yet shows a skeleton page, so there is never a blank.
  Widget _ready(Widget c) => c is SizedBox && c.child == null ? const _SkeletonPage() : c;

  Widget _slot({required bool active, required Widget child}) => Offstage(
    offstage: !active,
    child: TickerMode(
      enabled: active,
      child: IgnorePointer(ignoring: _moving, child: child),
    ),
  );
}

class _SkeletonPage extends StatelessWidget {
  const _SkeletonPage();
  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: T.bg,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(T.pad, 24, T.pad, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Skeleton(height: 34, width: 180),
            SizedBox(height: 18),
            Skeleton(height: 120, radius: T.radius),
            SizedBox(height: 14),
            Skeleton(height: 120, radius: T.radius),
            SizedBox(height: 14),
            Skeleton(height: 120, radius: T.radius),
          ],
        ),
      ),
    ),
  );
}
