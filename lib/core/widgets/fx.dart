import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../app/theme/tokens.dart';

/// Short sounds and haptics. `video_player` already ships with the app and plays a WAV, so no audio package is added.
/// Every call is safe to ignore: no sound device, a silent phone or a test run just do nothing.
class Sfx {
  Sfx._();
  static final _players = <String, VideoPlayerController>{};
  static bool enabled = true;

  static Future<void> _play(String name, double volume) async {
    if (!enabled) return;
    try {
      var c = _players[name];
      if (c == null) {
        c = VideoPlayerController.asset(
          'assets/sound/$name.wav',
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
        );
        _players[name] = c;
        await c.initialize();
      }
      await c.setVolume(volume);
      await c.seekTo(Duration.zero);
      await c.play();
    } catch (_) {
      _players.remove(name);
    }
  }

  /// The payment worked: a bright chime and a firm double tap.
  static void success() {
    HapticFeedback.heavyImpact();
    Future.delayed(const Duration(milliseconds: 140), HapticFeedback.mediumImpact);
    _play('success', .9);
  }

  /// Loads the sound ahead, so it is not late when the payment completes.
  static void warmUp() => _play('success', 0);
}

/// A number that counts up to its value.
class CountUp extends StatelessWidget {
  const CountUp(
    this.value, {
    super.key,
    required this.format,
    this.style,
    this.duration = const Duration(milliseconds: 900),
  });
  final num value;
  final String Function(num) format;
  final TextStyle? style;
  final Duration duration;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.toDouble()),
    duration: duration,
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => Text(format(v == value ? value : v.round()), style: style),
  );
}

/// A circle that draws itself, then a tick that draws itself, then a small pop.
class DrawnTick extends StatefulWidget {
  const DrawnTick({super.key, this.size = 96, this.color = T.ok, this.icon});
  final double size;
  final Color color;
  final bool? icon; // true = cross instead of tick
  @override
  State<DrawnTick> createState() => _DrawnTickState();
}

class _DrawnTickState extends State<DrawnTick> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..forward();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final pop = Curves.elasticOut.transform(((_c.value - .55) / .45).clamp(0, 1));
        return Transform.scale(
          scale: .92 + .08 * pop,
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: _TickPainter(_c.value, widget.color, widget.icon == true),
          ),
        );
      },
    ),
  );
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.t, this.color, this.cross);
  final double t;
  final Color color;
  final bool cross;
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.width / 2 - 4;
    // soft fill grows in
    canvas.drawCircle(
      c,
      r * Curves.easeOut.transform((t / .5).clamp(0, 1)),
      Paint()..color = color.withValues(alpha: .14),
    );
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.width * .045
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -math.pi / 2,
      2 * math.pi * Curves.easeInOut.transform((t / .6).clamp(0, 1)),
      false,
      ring,
    );
    final p = Path();
    if (cross) {
      p
        ..moveTo(c.dx - r * .28, c.dy - r * .28)
        ..lineTo(c.dx + r * .28, c.dy + r * .28)
        ..moveTo(c.dx + r * .28, c.dy - r * .28)
        ..lineTo(c.dx - r * .28, c.dy + r * .28);
    } else {
      p
        ..moveTo(c.dx - r * .36, c.dy + r * .02)
        ..lineTo(c.dx - r * .08, c.dy + r * .3)
        ..lineTo(c.dx + r * .4, c.dy - r * .26);
    }
    final k = Curves.easeOut.transform(((t - .45) / .4).clamp(0, 1));
    for (final m in p.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * k), ring..strokeWidth = s.width * .06);
    }
  }

  @override
  bool shouldRepaint(_TickPainter o) => o.t != t;
}

/// One burst of confetti from the top of its box: a single painter, no blur, a fixed seed so it is cheap and steady.
class Confetti extends StatefulWidget {
  const Confetti({super.key, this.count = 46});
  final int count;
  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..forward();
  late final _p = () {
    final r = math.Random(7);
    const colors = [T.accent, T.ok, Color(0xFFE9C46A), Color(0xFFFF7AA2), Color(0xFF8E7CFF), Color(0xFF3DD6C6)];
    return [
      for (var i = 0; i < widget.count; i++)
        (
          x: r.nextDouble(),
          vx: (r.nextDouble() - .5) * .5,
          vy: .35 + r.nextDouble() * .55,
          size: 5.0 + r.nextDouble() * 5,
          spin: (r.nextDouble() - .5) * 14,
          color: colors[i % colors.length],
          delay: r.nextDouble() * .18,
        ),
    ];
  }();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => CustomPaint(painter: _ConfettiPainter(_c.value, _p), size: Size.infinite),
      ),
    ),
  );
}

typedef _Bit = ({double x, double vx, double vy, double size, double spin, Color color, double delay});

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t, this.bits);
  final double t;
  final List<_Bit> bits;
  @override
  void paint(Canvas canvas, Size s) {
    for (final b in bits) {
      final k = ((t - b.delay) / (1 - b.delay)).clamp(0.0, 1.0);
      if (k == 0) continue;
      final x = s.width * (b.x + b.vx * k);
      final y = s.height * (b.vy * k * k * 1.2 + k * .25) - 10;
      final fade = k < .75 ? 1.0 : (1 - k) / .25;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(b.spin * k);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: b.size, height: b.size * .55),
          const Radius.circular(1.5),
        ),
        Paint()..color = b.color.withValues(alpha: fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter o) => o.t != t;
}

/// Rings that swell and fade around a centre icon, for "working on it".
class PulseRings extends StatefulWidget {
  const PulseRings({super.key, required this.child, this.size = 150, this.color = T.accent});
  final Widget child;
  final double size;
  final Color color;
  @override
  State<PulseRings> createState() => _PulseRingsState();
}

class _PulseRingsState extends State<PulseRings> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) => CustomPaint(
          painter: _RingsPainter(_c.value, widget.color),
          child: Center(child: child),
        ),
        child: widget.child,
      ),
    ),
  );
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.t, this.color);
  final double t;
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    for (var i = 0; i < 3; i++) {
      final k = (t + i / 3) % 1;
      canvas.drawCircle(
        s.center(Offset.zero),
        s.width * (.22 + .28 * k),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color.withValues(alpha: (1 - k) * .55),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter o) => o.t != t;
}

/// Shakes sideways once when built (a payment that failed).
class ShakeOnce extends StatelessWidget {
  const ShakeOnce({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 520),
    builder: (_, v, c) => Transform.translate(offset: Offset(math.sin(v * math.pi * 6) * 10 * (1 - v), 0), child: c),
    child: child,
  );
}

/// Fades and rises in, after a delay: for staggering the parts of a screen.
class RiseIn extends StatelessWidget {
  const RiseIn({super.key, required this.child, this.delay = Duration.zero, this.dy = 18});
  final Widget child;
  final Duration delay;
  final double dy;
  @override
  Widget build(BuildContext context) => _Delayed(
    delay: delay,
    builder: (go) => AnimatedSlide(
      offset: go ? Offset.zero : Offset(0, dy / 100),
      duration: const Duration(milliseconds: 460),
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: go ? 1 : 0,
        duration: const Duration(milliseconds: 460),
        curve: Curves.easeOut,
        child: child,
      ),
    ),
  );
}

class _Delayed extends StatefulWidget {
  const _Delayed({required this.delay, required this.builder});
  final Duration delay;
  final Widget Function(bool go) builder;
  @override
  State<_Delayed> createState() => _DelayedState();
}

class _DelayedState extends State<_Delayed> {
  bool _go = false;
  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) setState(() => _go = true);
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(_go);
}
