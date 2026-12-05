// How the tabs move: switching from one tab to another slides the new page in from the side it sits on in the dock (right
// when it is further right, left when it is further left) while the page you leave eases the other way, dims and shrinks a
// little. Every tab keeps its state; only the two in motion are drawn.
import 'package:material_ui/material_ui.dart';

import '../app/theme/tokens.dart';

/// Set before a jump that has its own transition (the mascot portal): the next tab change doesn't slide.
class TabSlide {
  static bool skipNext = false;
}

class TabSlider extends StatefulWidget {
  const TabSlider({super.key, required this.current, required this.children, required this.order});

  /// The shell's current branch.
  final int current;

  /// One navigator per branch, in branch order.
  final List<Widget> children;

  /// Branch numbers in the order the dock shows them: it decides which side a tab slides from.
  final List<int> order;
  @override
  State<TabSlider> createState() => _TabSliderState();
}

class _TabSliderState extends State<TabSlider> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: const Cubic(0.22, 1, 0.36, 1));
  int? _from;
  int _dir = 1;

  int _pos(int branch) {
    final i = widget.order.indexOf(branch);
    return i < 0 ? branch : i;
  }

  @override
  void didUpdateWidget(TabSlider old) {
    super.didUpdateWidget(old);
    if (old.current == widget.current) return;
    if (TabSlide.skipNext || MediaQuery.disableAnimationsOf(context)) {
      TabSlide.skipNext = false;
      _from = null;
      _c.value = 1;
      return;
    }
    _from = old.current;
    _dir = _pos(widget.current) >= _pos(old.current) ? 1 : -1;
    _c.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _from = null);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return AnimatedBuilder(
      animation: _t,
      builder: (_, _) {
        final t = _t.value;
        final moving = _from != null && _c.isAnimating;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              _slot(
                active: i == widget.current || (moving && i == _from),
                child: () {
                  final child = widget.children[i];
                  if (!moving) return child;
                  if (i == widget.current) {
                    // Arriving: from its side, fading up, with a soft shadow on the leading edge.
                    return Transform.translate(
                      offset: Offset(_dir * w * (1 - t), 0),
                      child: Opacity(
                        opacity: (0.35 + 0.65 * t).clamp(0, 1),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: Color.fromRGBO(0, 0, 0, 0.55 * (1 - t)),
                                blurRadius: 40,
                                offset: Offset(-_dir * 18, 0),
                              ),
                            ],
                          ),
                          child: ColoredBox(color: T.bg, child: child),
                        ),
                      ),
                    );
                  }
                  // Leaving: slides a little the other way, dims and shrinks.
                  return Transform.translate(
                    offset: Offset(-_dir * w * 0.28 * t, 0),
                    child: Transform.scale(
                      scale: 1 - 0.06 * t,
                      child: Opacity(opacity: (1 - 0.65 * t).clamp(0, 1), child: child),
                    ),
                  );
                }(),
              ),
          ],
        );
      },
    );
  }

  Widget _slot({required bool active, required Widget child}) => Offstage(
    offstage: !active,
    child: TickerMode(
      enabled: active,
      child: IgnorePointer(ignoring: _from != null && _c.isAnimating, child: child),
    ),
  );
}
