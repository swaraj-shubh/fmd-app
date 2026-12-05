// How the tabs move. Drag left or right anywhere (except on something that scrolls sideways, which keeps its own swipe)
// and the next page follows your finger; let go and it settles into place or springs back. Tapping a tab in the dock plays
// the same slide. Pages move side by side, the one leaving shrinks a little and rounds its corners like a card: no fading.
// Every tab keeps its state; only the pages in motion are drawn. A page that isn't ready shows a skeleton.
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
  // _t runs 0 to 1 from the page you are on ([_from]) to the one you are heading to ([_to]).
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 480));
  int? _from, _to;
  int _dir = 1; // +1: the new page comes from the right
  bool _dragging = false;
  double _drag = 0; // finger travel in pixels, signed

  int _pos(int branch) {
    final i = widget.order.indexOf(branch);
    return i < 0 ? branch : i;
  }

  bool get _busy => _to != null || _dragging;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((st) {
      if ((st == AnimationStatus.completed || st == AnimationStatus.dismissed) && !_dragging) _settled();
    });
  }

  void _settled() {
    if (!mounted || _from == null) return;
    setState(() {
      _from = null;
      _to = null;
      _c.value = 0;
    });
  }

  @override
  void didUpdateWidget(TabSlider old) {
    super.didUpdateWidget(old);
    if (old.current == widget.current || _busy) return;
    if (TabSlide.skipNext || MediaQuery.disableAnimationsOf(context)) {
      TabSlide.skipNext = false;
      return;
    }
    _from = old.current;
    _to = widget.current;
    _dir = _pos(widget.current) >= _pos(old.current) ? 1 : -1;
    _c.duration = const Duration(milliseconds: 520);
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  // ── Finger ──
  void _start(DragStartDetails d) {
    if (_to != null) return; // already settling
    _dragging = true;
    _drag = 0;
    _from = widget.current;
    _to = null;
    _c.stop();
    _c.value = 0;
  }

  /// The neighbour in the direction of travel (dir +1: next in the dock), if any.
  int? _neighbour(int dir) {
    final i = widget.order.indexOf(_from ?? widget.current);
    final j = i + dir;
    return i < 0 || j < 0 || j >= widget.order.length ? null : widget.order[j];
  }

  void _update(DragUpdateDetails d) {
    if (!_dragging) return;
    final w = MediaQuery.sizeOf(context).width;
    _drag -= d.delta.dx; // dragging left (negative dx) moves forward
    final dir = _drag >= 0 ? 1 : -1;
    final to = _neighbour(dir);
    setState(() {
      _dir = dir;
      _to = to;
      if (to == null) {
        // Nothing further: it gives a little, then resists.
        _c.value = (0.18 * (1 - 1 / (1 + _drag.abs() / (w * 0.5)))).clamp(0.0, 0.18);
      } else {
        _c.value = (_drag.abs() / w).clamp(0.0, 1.0);
      }
    });
  }

  void _end(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final v = -(d.primaryVelocity ?? 0) * _dir; // positive: moving the way of the drag
    final fastWith = v > 650, fastBack = v < -650;
    final go = _to != null && !fastBack && (_c.value > 0.5 || fastWith);
    if (go) {
      HapticFeedback.selectionClick();
      widget.onGo(_to!);
      _c.animateTo(
        1,
        duration: Duration(milliseconds: (340 * (1 - _c.value) + 140).round()),
        curve: Curves.easeOutCubic,
      );
    } else {
      // Not far enough: it springs back.
      _c.animateTo(
        0,
        duration: Duration(milliseconds: (280 * _c.value + 120).round()),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final stack = AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = _c.value;
        final moving = _from != null;
        final resisting = moving && _to == null;
        final shown = {
          if (!moving) widget.current else ...{_from!, ?_to},
        };
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              _slot(
                active: shown.contains(i),
                child: () {
                  final child = _ready(widget.children[i]);
                  if (!moving) return child;
                  // The page you leave slides out and the new one in, side by side: one offset each, 0 when centred.
                  double? o;
                  if (i == _from) o = -_dir * t;
                  if (i == _to) o = _dir * (1 - t);
                  if (resisting && i == _from) o = -_dir * t;
                  if (o == null) return child;
                  return _card(child, o, w);
                }(),
              ),
          ],
        );
      },
    );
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
      child: stack,
    );
  }

  /// A page at horizontal offset [o] (in screen widths, 0 centred): it shrinks and rounds off as it leaves the middle.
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
      child: IgnorePointer(ignoring: _busy, child: child),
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
