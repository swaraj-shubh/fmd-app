// The top of Home: FMD's mascot greets you by name, says something kind, and invites a tap. A tap opens FMD AI through a
// portal: a circle of colour grows from the mascot, the mascot flies to the middle, and the assistant appears behind it.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/widgets/motion.dart';
import '../../shells/tab_slider.dart';
import '../assistant/mascot.dart';
import 'home_intro.dart';

String greetingFor(DateTime now) {
  final h = now.hour;
  if (h < 5) return 'Hello, night owl';
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  if (h < 21) return 'Good evening';
  return 'Good night';
}

const _quotes = [
  'A healthy smile is a quiet superpower.',
  'Small habits, big smiles.',
  'Brush today so you can grin tomorrow.',
  'Two minutes, twice a day. That is the whole secret.',
  'Your smile is the first thing people remember.',
  'Take care of your teeth. They take care of your smile.',
  'Every great day starts with a great smile.',
  'Healthy gums, happy life.',
  'Be kind to your teeth. They do so much for you.',
  'A smile costs nothing and gives so much.',
];

const _nudges = [
  'Psst… tap me! I can answer your dental questions. ✨',
  'Try me! Ask anything about your teeth.',
  "Got a question? Tap me, I'm all ears. 👂",
  'Tap me and ask FMD AI about your smile.',
];

class MascotHero extends StatefulWidget {
  const MascotHero({super.key, required this.name});
  final String name;
  @override
  State<MascotHero> createState() => _MascotHeroState();
}

class _MascotHeroState extends State<MascotHero> with TickerProviderStateMixin {
  // Starts floating once the cold-open has put the mascot in its place.
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );
  late final AnimationController _ring = AnimationController(vsync: this, duration: MascotAura.loop)..repeat();
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  final _mascotKey = GlobalKey();
  Timer? _timer;
  late final List<String> _script;
  int _line = 0, _chars = 0;
  // Typing only repaints the bubble's text, not the whole hero.
  final _typed = ValueNotifier<int>(0);
  bool _going = false, _intro = true;

  /// When the cold-open last started: a rebuild of Home soon after must not play it again.
  static DateTime? _lastIntro;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final day = now.difference(DateTime(now.year)).inDays;
    _script = [
      '${greetingFor(now)}, ${widget.name}! 👋',
      _quotes[day % _quotes.length],
      _nudges[day % _nudges.length],
      _quotes[(day + 3) % _quotes.length],
      _nudges[(day + 1) % _nudges.length],
      _quotes[(day + 6) % _quotes.length],
      _nudges[(day + 2) % _nudges.length],
    ];
    _timer = Timer.periodic(const Duration(milliseconds: 32), (_) => _tick());
    AssistantMascot.preload(Mood.explaining); // ready by the time the first line is typed
    WidgetsBinding.instance.addPostFrameCallback((_) => _startIntro());
  }

  /// Every cold start and every sign-in the mascot springs out of the FMD AI tab (see home_intro.dart).
  Future<void> _startIntro() async {
    final last = _lastIntro;
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context) || (last != null && DateTime.now().difference(last).inSeconds < 10)) {
      return _settle();
    }
    _lastIntro = DateTime.now();
    await Future<void>.delayed(const Duration(milliseconds: 350)); // let the page settle under it
    if (!mounted) return;
    playIntro(
      context,
      landing: () {
        final box = _mascotKey.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.attached) return const Rect.fromLTWH(60, 300, 157, 210);
        return box.localToGlobal(Offset.zero) & box.size;
      },
      onLanded: () {
        if (mounted) _settle();
      },
    );
  }

  void _settle() {
    if (!_intro && _float.isAnimating) return;
    setState(() => _intro = false);
    _float.repeat(reverse: true);
  }

  int _hold = 0;

  int get _len => _script[_line].characters.length;

  /// Sets how much of the line is typed. The hero itself only rebuilds when talking starts or stops.
  void _type(int n) {
    final talking = _chars < _len;
    _chars = n;
    _typed.value = n;
    if (talking != _chars < _len) setState(() {});
  }

  void _tick() {
    if (!mounted || _going || _intro || !TickerMode.valuesOf(context).enabled) return; // not while another tab is up
    if (MediaQuery.disableAnimationsOf(context)) {
      if (_chars != _len) _type(_len);
      return;
    }
    if (_chars < _len) {
      _type(_chars + 1);
      if (_chars == _len) _hold = 0;
      return;
    }
    _hold++;
    // How long a finished line stays: the greeting a little, a quote or a nudge longer.
    if (_hold > (_line == 0 ? 55 : 95)) {
      setState(() {
        _line = (_line + 1) % _script.length == 0 ? 1 : (_line + 1) % _script.length;
        _chars = 0;
        _typed.value = 0;
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _float.dispose();
    _ring.dispose();
    _bounce.dispose();
    _typed.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_going) return;
    _going = true;
    HapticFeedback.mediumImpact();
    setState(() {
      _script[_line] = "Let's go! ✨";
      _chars = _len;
      _typed.value = _chars;
    });
    _bounce.forward(from: 0);
    final box = _mascotKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box == null ? const Offset(300, 400) : box.localToGlobal(box.size.center(Offset.zero));
    final size = box?.size ?? const Size(150, 200);
    final router = GoRouter.of(context);
    await Future<void>.delayed(const Duration(milliseconds: 380));
    if (!mounted) return;
    playPortal(context, origin: origin, from: size, go: () => router.go('/assistant'));
    // Back on Home later, it is waiting again.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (!mounted) return;
    setState(() {
      _going = false;
      _script[_line] = _nudges[0];
      _chars = 0;
      _typed.value = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    const mh = 210.0;
    // It talks while its words are being typed (or when tapped), and settles back to idle when it has said them.
    final speaking = !_intro && !still && (_going || _chars < _len);
    return SizedBox(
      height: 250,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned(left: -90, top: -60, child: RepaintBoundary(child: Glow(size: 340))),
          const Positioned(
            right: -120,
            bottom: -90,
            child: RepaintBoundary(child: Glow(color: Color(0xFFB06CFF), size: 280)),
          ),
          // The bubble.
          Positioned(
            left: 128,
            right: 0,
            top: 14,
            child: AnimatedScale(
              scale: _intro ? 0 : 1,
              alignment: Alignment.centerLeft,
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutBack,
              child: _Bubble(typed: _typed, line: _script[_line], big: _line == 0, onTap: _open),
            ),
          ),
          // The mascot: a ring that pulses to invite a tap, a gentle float, and a bounce when tapped.
          Positioned(
            left: -6,
            bottom: 0,
            child: Opacity(
              opacity: _intro ? 0 : 1,
              child: IgnorePointer(
                ignoring: _intro,
                child: Semantics(
                  button: true,
                  label: 'Ask FMD AI. Opens the assistant',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: _open,
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_float, _ring, _bounce]),
                      builder: (_, child) {
                        final f = still ? 0.0 : math.sin(_float.value * math.pi) * 7;
                        final b = _bounce.isAnimating ? math.sin(_bounce.value * math.pi) * 0.14 : 0.0;
                        return Stack(
                          alignment: Alignment.bottomCenter,
                          clipBehavior: Clip.none,
                          children: [
                            if (!still)
                              Positioned.fill(
                                child: Transform.translate(
                                  offset: Offset(0, -f),
                                  child: RepaintBoundary(
                                    child: CustomPaint(painter: MascotAura(_ring.value, front: false)),
                                  ),
                                ),
                              ),
                            Transform.translate(
                              offset: Offset(0, -f),
                              child: Transform.scale(scale: 1 + b, alignment: Alignment.bottomCenter, child: child),
                            ),
                            if (!still)
                              Positioned.fill(
                                child: Transform.translate(
                                  offset: Offset(0, -f),
                                  child: RepaintBoundary(
                                    child: CustomPaint(painter: MascotAura(_ring.value, front: true)),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                      child: RepaintBoundary(
                        child: SizedBox(
                          key: _mascotKey,
                          height: mh,
                          width: mh * 576 / 768,
                          child: AssistantMascot(
                            mood: speaking ? Mood.explaining : Mood.idle,
                            height: mh,
                            fade: Duration.zero,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A speech bubble whose tail points at the mascot on its left. The box (gradient, border, glow) is painted once; only
/// the text, on its own layer, changes as it types.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.typed, required this.line, required this.big, required this.onTap});
  final ValueListenable<int> typed;
  final String line;
  final bool big;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _TailPainter(),
        child: Container(
          margin: const EdgeInsets.only(left: 10),
          constraints: const BoxConstraints(minHeight: 112),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF16213F), Color(0xFF0F1630)],
            ),
            border: Border.all(color: const Color(0x335B8CFF)),
            boxShadow: const [BoxShadow(color: Color(0x665B8CFF), blurRadius: 30, spreadRadius: -14)],
          ),
          child: RepaintBoundary(
            child: ValueListenableBuilder<int>(
              valueListenable: typed,
              builder: (_, n, _) => Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: line.characters.take(n).toString()),
                    if (n < line.characters.length)
                      const TextSpan(
                        text: '▍',
                        style: TextStyle(color: T.accent),
                      ),
                  ],
                ),
                style: T.title.copyWith(
                  fontSize: big ? 21 : 17,
                  height: 1.25,
                  letterSpacing: -0.3,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _TailPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * 0.62;
    final p = Path()
      ..moveTo(21, y - 11)
      ..lineTo(4, y + 6)
      ..lineTo(21, y + 12)
      ..close();
    canvas.drawPath(p, Paint()..color = const Color(0xFF111A36));
    canvas.drawPath(
      p,
      Paint()
        ..color = const Color(0x335B8CFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_) => false;
}

/// Plays the jump into FMD AI from [origin] (the mascot, or a question chip) and runs [go] when the screen is covered.
void playPortal(
  BuildContext context, {
  required Offset origin,
  required Size from,
  required VoidCallback go,
  String subtitle = 'Ask me anything about your smile',
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Portal(
      origin: origin,
      from: from,
      subtitle: subtitle,
      onMid: () {
        // The portal is the transition: the tab underneath changes without its own slide.
        TabSlide.skipNext = true;
        go();
      },
      onDone: () => entry.remove(),
    ),
  );
  overlay.insert(entry);
}

/// The jump into FMD AI: colour grows from the mascot, the mascot flies to the middle, then it all melts into the page.
class _Portal extends StatefulWidget {
  const _Portal({
    required this.origin,
    required this.from,
    required this.subtitle,
    required this.onMid,
    required this.onDone,
  });
  final Offset origin;
  final Size from;
  final String subtitle;
  final VoidCallback onMid, onDone;
  @override
  State<_Portal> createState() => _PortalState();
}

class _PortalState extends State<_Portal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1250));
  bool _mid = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (!_mid && _c.value >= 0.52) {
        _mid = true;
        widget.onMid();
      }
    });
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final far = [
      widget.origin,
      Offset(size.width, 0) - widget.origin,
      Offset(0, size.height) - widget.origin,
      size.bottomRight(Offset.zero) - widget.origin,
    ].map((o) => o.distance).reduce(math.max);
    return IgnorePointer(
      ignoring: false,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final grow = Curves.easeInCubic.transform((_c.value / 0.52).clamp(0, 1));
          final fly = Curves.easeInOutCubic.transform((_c.value / 0.6).clamp(0, 1));
          final out = ((_c.value - 0.62) / 0.38).clamp(0.0, 1.0);
          final fade = 1 - Curves.easeIn.transform(out);
          // The mascot goes from where it stood to the middle and grows.
          final centre = Offset(size.width / 2, size.height * 0.4);
          final pos = Offset.lerp(widget.origin, centre, fly)!;
          final h = widget.from.height + (300 - widget.from.height) * fly;
          final hello = Curves.easeOut.transform(((_c.value - 0.3) / 0.3).clamp(0, 1));
          return Opacity(
            opacity: fade,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipPath(
                  clipper: _CircleClip(widget.origin, far * grow),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(
                          (widget.origin.dx / size.width) * 2 - 1,
                          (widget.origin.dy / size.height) * 2 - 1,
                        ),
                        radius: 1.3,
                        colors: const [Color(0xFF2F55D6), Color(0xFF16245C), T.bg],
                        stops: const [0, .45, 1],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: pos.dx - h * 0.375,
                  top: pos.dy - h / 2 - out * 30,
                  child: Transform.scale(
                    scale: 1 + out * 0.12,
                    child: AssistantMascot(mood: Mood.idle, height: h),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: centre.dy + 170,
                  child: Opacity(
                    opacity: hello,
                    child: Transform.translate(
                      offset: Offset(0, (1 - hello) * 16),
                      child: Column(
                        children: [
                          Text(
                            'FMD AI',
                            style: TextStyle(
                              fontFamily: T.font,
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              decoration: TextDecoration.none,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            widget.subtitle,
                            textAlign: TextAlign.center,
                            maxLines: 3,
                            style: TextStyle(
                              fontFamily: T.font,
                              color: Colors.white70,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CircleClip extends CustomClipper<Path> {
  const _CircleClip(this.c, this.r);
  final Offset c;
  final double r;
  @override
  Path getClip(Size size) => Path()..addOval(Rect.fromCircle(center: c, radius: r));
  @override
  bool shouldReclip(_CircleClip old) => old.r != r || old.c != c;
}
