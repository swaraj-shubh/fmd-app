// The cold open of Home. A glowing tile rises from the FMD AI tab in the dock, the mascot springs out of it and arcs up to
// its place trailing two orbiting ribbons and a spray of sparkles, lands with a squash and a ring of light, and Home takes
// over. All drawn here (no video, no extra assets) in the app's blue. Tap anywhere to skip.
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/widgets/ui.dart';
import '../assistant/mascot.dart';

const _total = Duration(milliseconds: 3300);
const _fly0 = .26, _fly1 = .70, _hand = .80; // fractions of _total: take-off, touch-down, hand-over to Home

/// Plays the intro. [landing] gives the hero mascot's place on screen (asked every frame, the page may still be settling);
/// [onLanded] runs when Home should take over the mascot.
void playIntro(BuildContext context, {required Rect Function() landing, required VoidCallback onLanded}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Intro(landing: landing, onLanded: onLanded, onDone: () => entry.remove()),
  );
  overlay.insert(entry);
}

double _smooth(double x) {
  final c = x.clamp(0.0, 1.0);
  return c * c * (3 - 2 * c);
}

class _Geo {
  const _Geo(this.s, this.e);
  final Offset s, e; // tile centre, landing centre

  /// Where the mascot's middle is at time [t]: in the tile, on a swooping curve, then home.
  Offset centre(double t) {
    if (t <= _fly0) return s;
    if (t >= _fly1) return e;
    final u = Curves.easeInOutCubic.transform((t - _fly0) / (_fly1 - _fly0));
    final c1 = Offset(s.dx, s.dy - 380), c2 = Offset(e.dx + 170, e.dy + 200), m = 1 - u;
    return s * (m * m * m) + c1 * (3 * m * m * u) + c2 * (3 * m * u * u) + e * (u * u * u);
  }

  double scale(double t) {
    if (t <= _fly0) return 0;
    if (t >= _fly1) return 1;
    return .12 + .88 * Curves.easeOutBack.transform((t - _fly0) / (_fly1 - _fly0));
  }
}

class _Spark {
  const _Spark(this.ts, this.ox, this.oy, this.vx, this.vy, this.size, this.spin, this.life, this.hue);
  final double ts, ox, oy, vx, vy, size, spin, life;
  final int hue;
}

List<_Spark> _makeSparks() {
  final r = math.Random(11);
  double rr(double a, double b) => a + r.nextDouble() * (b - a);
  // [near, far]: how far from the mascot's middle a spark starts, so they spray around the body and don't cover it.
  _Spark one(double ts, double speed, double near, double far, {double down = 0}) {
    final a = rr(0, math.pi * 2), v = rr(.4, 1) * speed, d = rr(near, far);
    return _Spark(
      ts,
      math.cos(a) * d,
      math.sin(a) * d + down,
      math.cos(a) * v,
      math.sin(a) * v - speed * .25,
      rr(7, 16),
      rr(0, 6),
      rr(.14, .26),
      r.nextInt(4),
    );
  }

  return [
    for (var i = 0; i < 8; i++) one(rr(.1, .26), 420, 0, 14), // the tile waking up
    for (var i = 0; i < 26; i++) one(rr(.27, .72), 380, 70, 120), // shed along the flight, clear of the body
    for (var i = 0; i < 14; i++) one(rr(.70, .74), 640, 60, 110, down: 60), // the landing burst, around the feet
  ];
}

/// A four-point star of radius 1, scaled per spark (building a Path for every spark every frame was wasteful).
final _star = Path()
  ..moveTo(0, -1)
  ..quadraticBezierTo(0, 0, 1, 0)
  ..quadraticBezierTo(0, 0, 0, 1)
  ..quadraticBezierTo(0, 0, -1, 0)
  ..quadraticBezierTo(0, 0, 0, -1);

const _sparkColours = [Color(0xFFFFFFFF), Color(0xFFBCD2FF), T.accent, Color(0xFF9CE7FF)];

class _Scene {
  const _Scene(this.t, this.geo, this.lw, this.lh);
  final double t, lw, lh;
  final _Geo geo;

  /// A point of ribbon [k] as it was at time [tau], and how far toward the viewer it is (-1 behind the mascot, 1 in front).
  (Offset, double)? ribbon(double tau, int k) {
    if (tau < _fly0) return null;
    final c = geo.centre(tau);
    final grow = _smooth((tau - _fly0) / .08) * (1 - _smooth((tau - .78) / .17));
    final r = lw * .72 * grow * (.5 + .5 * geo.scale(tau));
    final th = math.pi * 2 * 7 * (tau - _fly0) + k * math.pi;
    return (c + Offset(r * math.cos(th), lh * .16 + r * .30 * math.sin(th)), math.sin(th));
  }
}

/// Draws a ribbon through [pts]: segment i (pts[i] to pts[i+1]) is a quad as wide as [w] at each end, so neighbouring
/// segments share an edge and the ribbon is smooth. Only segments with [show] are drawn; the soft glow under it is the
/// same quad, wider and fainter (no blur, which was the costly part).
void _trail(Canvas canvas, List<Offset> pts, List<double> w, List<Color> col, List<double> alpha, List<bool> show) {
  final n = pts.length;
  final nrm = <Offset>[
    for (var i = 0; i < n; i++)
      () {
        final d = pts[math.min(i + 1, n - 1)] - pts[math.max(i - 1, 0)];
        final l = d.distance;
        return l == 0 ? Offset.zero : Offset(-d.dy / l, d.dx / l);
      }(),
  ];
  final path = Path(), paint = Paint();
  for (final (glow, k, f) in [(true, 2.4, .22), (false, 1.0, .95)]) {
    for (var i = 0; i < n - 1; i++) {
      if (!show[i]) continue;
      final a = pts[i], b = pts[i + 1], wa = w[i] * k / 2, wb = w[i + 1] * k / 2;
      path
        ..reset()
        ..moveTo(a.dx + nrm[i].dx * wa, a.dy + nrm[i].dy * wa)
        ..lineTo(b.dx + nrm[i + 1].dx * wb, b.dy + nrm[i + 1].dy * wb)
        ..lineTo(b.dx - nrm[i + 1].dx * wb, b.dy - nrm[i + 1].dy * wb)
        ..lineTo(a.dx - nrm[i].dx * wa, a.dy - nrm[i].dy * wa)
        ..close();
      canvas.drawPath(path, paint..color = (glow ? T.accent : col[i]).withValues(alpha: alpha[i] * f));
    }
  }
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter(this.scene, {required this.front});
  final _Scene scene;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 28;
    final pts = <Offset>[], w = <double>[], col = <Color>[], alpha = <double>[], depth = <double>[];
    var ok = true; // the ribbon starts when the mascot takes off
    for (var i = 0; i <= n && ok; i++) {
      final s = i / n, cur = scene.ribbon(scene.t - s * .2, 0);
      if (cur == null) {
        ok = false;
        break;
      }
      pts.add(cur.$1);
      depth.add(cur.$2);
      alpha.add(math.pow(1 - s, 1.3).toDouble());
      col.add(Color.lerp(const Color(0xFFD6E4FF), T.accent, math.pow(s, .45).toDouble())!);
      w.add(6 * (1 - s) * (s / .07).clamp(0.0, 1.0) + .8); // pointed head, tapering tail
    }
    if (pts.length < 2) return;
    _trail(canvas, pts, w, col, alpha, [
      for (var i = 0; i < pts.length - 1; i++) ((depth[i] + depth[i + 1]) / 2 > 0) == front,
    ]);
  }

  @override
  bool shouldRepaint(_RibbonPainter old) => old.scene.t != scene.t;
}

class _SparkPainter extends CustomPainter {
  const _SparkPainter(this.scene, this.sparks);
  final _Scene scene;
  final List<_Spark> sparks;

  @override
  void paint(Canvas canvas, Size size) {
    final t = scene.t;
    // A ring of light where the mascot lands, and a pulse where the tile wakes.
    for (final ring in [(_fly1, .62, 210.0, scene.geo.e), (.08, .34, 120.0, scene.geo.s)]) {
      final v = (t - ring.$1) / (ring.$2 - ring.$1);
      if (v > 0 && v < 1) {
        final e = Curves.easeOutCubic.transform(v);
        final paint = Paint()..style = PaintingStyle.stroke;
        canvas.drawCircle(
          ring.$4,
          24 + ring.$3 * e,
          paint
            ..strokeWidth = 9 * (1 - v) + 1
            ..color = T.accent.withValues(alpha: (1 - v) * .18),
        );
        canvas.drawCircle(
          ring.$4,
          24 + ring.$3 * e,
          paint
            ..strokeWidth = 3 * (1 - v) + .5
            ..color = T.accent.withValues(alpha: (1 - v) * .6),
        );
      }
    }
    final fill = Paint(), halo = Paint();
    for (final p in sparks) {
      final dt = t - p.ts;
      if (dt < 0 || dt > p.life) continue;
      final a = 1 - dt / p.life;
      final pos = scene.geo.centre(p.ts) + Offset(p.ox + p.vx * dt, p.oy + p.vy * dt + 700 * dt * dt);
      final r = p.size * (.5 + .5 * a) * (.75 + .25 * math.sin(p.spin + dt * 60));
      final col = _sparkColours[p.hue];
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(p.spin + dt * 4);
      canvas.drawCircle(Offset.zero, r * 1.2, halo..color = col.withValues(alpha: a * .16));
      canvas.scale(r);
      canvas.drawPath(_star, fill..color = col.withValues(alpha: a));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.scene.t != scene.t;
}

class _Intro extends StatefulWidget {
  const _Intro({required this.landing, required this.onLanded, required this.onDone});
  final Rect Function() landing;
  final VoidCallback onLanded, onDone;
  @override
  State<_Intro> createState() => _IntroState();
}

class _IntroState extends State<_Intro> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: _total);
  final _sparks = _makeSparks();
  bool _landed = false, _done = false, _popped = false, _thudded = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(_beats);
    _c.forward().whenComplete(_finish);
  }

  void _beats() {
    final t = _c.value;
    if (!_popped && t >= _fly0) {
      _popped = true;
      HapticFeedback.mediumImpact();
    }
    if (!_thudded && t >= _fly1) {
      _thudded = true;
      HapticFeedback.heavyImpact();
    }
    if (!_landed && t >= _hand) _land();
  }

  void _land() {
    if (_landed) return;
    _landed = true;
    widget.onLanded();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    _land();
    widget.onDone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: _finish, // skip
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value, mq = MediaQuery.of(context);
        final land = widget.landing();
        final dock = Offset(mq.size.width / 2, mq.size.height - math.max(mq.padding.bottom, 20) - 36);
        final tileIn = Curves.easeOutBack.transform((t / .14).clamp(0.0, 1.0));
        final tc = dock - Offset(0, 18 * tileIn);
        final geo = _Geo(dock - const Offset(0, 18), land.center);
        final scene = _Scene(t, geo, land.width, land.height);

        // The tile: pops in, swaps its sparkle for a tooth, bumps, then sinks back into the dock.
        final swap = Curves.easeOutBack.transform(((t - .16) / .08).clamp(0.0, 1.0));
        final bump = math.sin(((t - .16) / .1).clamp(0.0, 1.0) * math.pi);
        final out = ((t - .70) / .1).clamp(0.0, 1.0);
        final tileScale = math.max(0.0, tileIn * (1 + .12 * bump) * (1 - Curves.easeInBack.transform(out)));

        // The mascot: grows out of the tile, wobbles on the way up, squashes as it lands.
        final u = ((t - _fly0) / (_fly1 - _fly0)).clamp(0.0, 1.0);
        final rot = t < _fly1 ? math.sin(u * math.pi * 2.2) * .3 * (1 - u) : 0.0;
        final sq = math.sin(((t - _fly1) / (_hand - _fly1)).clamp(0.0, 1.0) * math.pi);
        final c = geo.centre(t);
        final showMascot = t >= _fly0 && !_landed;

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: RepaintBoundary(child: CustomPaint(painter: _RibbonPainter(scene, front: false))),
            ),
            if (tileScale > 0)
              Positioned(
                left: tc.dx - 30,
                top: tc.dy - 30,
                child: Transform.scale(
                  scale: tileScale,
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF8FB2FF), T.accent, Color(0xFF3D5BD9)],
                      ),
                      boxShadow: [BoxShadow(color: T.accent.withValues(alpha: .8), blurRadius: 32, spreadRadius: 2)],
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.rotate(
                          angle: t * 9,
                          child: Transform.scale(
                            scale: math.max(0, 1 - swap),
                            child: const FmdIcon('spark', size: 30, color: Colors.white),
                          ),
                        ),
                        Transform.scale(
                          scale: swap,
                          child: const FmdIcon('tooth', size: 30, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (showMascot)
              Positioned(
                left: c.dx - land.width / 2,
                top: c.dy - land.height / 2,
                width: land.width,
                height: land.height,
                child: Transform.rotate(
                  angle: rot,
                  child: RepaintBoundary(
                    child: Transform.scale(
                      scale: geo.scale(t),
                      child: Transform.scale(
                        scaleX: 1 + .07 * sq,
                        scaleY: 1 - .09 * sq,
                        alignment: Alignment.bottomCenter,
                        child: AssistantMascot(mood: Mood.idle, height: land.height),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: RepaintBoundary(child: CustomPaint(painter: _RibbonPainter(scene, front: true))),
            ),
            Positioned.fill(
              child: RepaintBoundary(child: CustomPaint(painter: _SparkPainter(scene, _sparks))),
            ),
          ],
        );
      },
    ),
  );
}

/// The mascot's resting glow on Home, in the same language as the cold-open: one slow thin blue ribbon circling it (behind,
/// then in front) and a few sparkles that twinkle and drift up. The ribbon has the look of the one around the rising
/// mascot in the cold-open (same width and orbit; a shorter trail, so it reads as ribbons and not a ring), at a calmer pace. [phase] runs 0 to 1 and repeats every [loop].
class MascotAura extends CustomPainter {
  const MascotAura(this.phase, {required this.front});
  static const loop = Duration(milliseconds: 7500);

  /// Turns of the ribbon per [loop]: 3 is 0.4 a second (the flight turns about 2 a second).
  static const turns = 3;
  final double phase;
  final bool front;

  static final _stars = () {
    final r = math.Random(5);
    return [for (var i = 0; i < 4; i++) (r.nextDouble(), r.nextDouble(), r.nextDouble(), 4 + r.nextDouble() * 5)];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * .66), rx = size.width * .72, ry = rx * .30;
    Offset at(double th) => c + Offset(rx * math.cos(th), ry * math.sin(th));
    const n = 32;
    final head = math.pi * 2 * turns * phase;
    final pts = <Offset>[], w = <double>[], col = <Color>[], alpha = <double>[], depth = <double>[];
    for (var i = 0; i <= n; i++) {
      final s = i / n, th = head - s * 4.2; // a trail of two-thirds of a turn so it never closes into a ring
      pts.add(at(th));
      depth.add(math.sin(th));
      alpha.add(math.pow(1 - s, 1.3).toDouble());
      col.add(Color.lerp(const Color(0xFFD6E4FF), T.accent, math.pow(s, .45).toDouble())!);
      w.add(4.5 * (1 - s) * (s / .07).clamp(0.0, 1.0) + .8); // pointed head, tapering tail
    }
    _trail(canvas, pts, w, col, alpha, [for (var i = 0; i < n; i++) ((depth[i] + depth[i + 1]) / 2 > 0) == front]);
    if (!front) return;
    final fill = Paint(), halo = Paint();
    for (var i = 0; i < _stars.length; i++) {
      final (rx0, ry0, off, sz) = _stars[i];
      final k = (phase * 2 + off) % 1; // each star twinkles about twice per turn of the ribbon
      final a = math.pow(math.sin(k * math.pi), 2).toDouble();
      if (a < .02) continue;
      final p = Offset(
        -size.width * .12 + rx0 * size.width * 1.24,
        size.height * .05 + ry0 * size.height * .9 - 16 * k,
      );
      final r = sz * (.4 + .6 * a);
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(k * 1.5);
      canvas.drawCircle(Offset.zero, r * 1.2, halo..color = _sparkColours[i % 4].withValues(alpha: a * .22));
      canvas.scale(r);
      canvas.drawPath(_star, fill..color = _sparkColours[i % 4].withValues(alpha: a));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(MascotAura old) => old.phase != phase;
}
