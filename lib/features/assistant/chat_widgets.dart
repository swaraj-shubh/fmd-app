// The pieces of FMD AI's conversation, as on the website's phone chat (fmd-website/web, Chat.tsx).
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/tokens.dart';
import '../../core/models/json.dart';
import '../../core/widgets/ui.dart';

/// How long an answer takes to type out: 45 letters a second, never longer than 12 seconds (the website's typeMs).
Duration typeTime(String text) {
  final cps = text.length / 12 > 45 ? text.length / 12 : 45;
  return Duration(milliseconds: (text.length / cps * 1000).round());
}

/// Fades in while rising out of a blur: a message arrives, and an answer builds piece by piece (each piece [delay]
/// later). Stills under "reduce motion".
class Rise extends StatefulWidget {
  const Rise({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 550),
    this.dy = 10,
    this.blur = 6,
  });
  final Widget child;
  final Duration delay, duration;
  final double dy, blur;
  @override
  State<Rise> createState() => _RiseState();
}

class _RiseState extends State<Rise> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: widget.delay + widget.duration);
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(widget.delay.inMilliseconds / (widget.delay + widget.duration).inMilliseconds, 1, curve: fmdEase),
  );

  @override
  void initState() {
    super.initState();
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (_, child) {
        final t = _t.value;
        final sigma = (1 - t) * widget.blur;
        Widget c = Opacity(opacity: t, child: child);
        if (sigma > 0.2) {
          c = ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: c,
          );
        }
        return Transform.translate(offset: Offset(0, (1 - t) * widget.dy), child: c);
      },
    );
  }
}

/// An answer's text. While [live] it types out letter by letter behind a blinking caret.
class Typed extends StatefulWidget {
  const Typed(this.text, {super.key, required this.live, this.onGrow});
  final String text;
  final bool live;

  /// Called as the text grows, so the thread can keep the end in view.
  final VoidCallback? onGrow;
  @override
  State<Typed> createState() => _TypedState();
}

class _TypedState extends State<Typed> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  int _n = 0;
  bool _caret = true;

  @override
  void initState() {
    super.initState();
    if (widget.live) _ticker.start();
  }

  void _tick(Duration elapsed) {
    final total = typeTime(widget.text).inMilliseconds;
    final k = total == 0 ? widget.text.length : (elapsed.inMilliseconds / total * widget.text.length).ceil();
    final n = k.clamp(0, widget.text.length);
    final caret = (elapsed.inMilliseconds ~/ 450).isEven;
    if (n != _n || caret != _caret) {
      setState(() {
        if (n != _n) widget.onGrow?.call();
        _n = n;
        _caret = caret;
      });
    }
  }

  @override
  void didUpdateWidget(Typed old) {
    super.didUpdateWidget(old);
    if (widget.live && !old.live && !_ticker.isActive) _ticker.start();
    if (!widget.live && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.live && !MediaQuery.disableAnimationsOf(context);
    final style = T.body.copyWith(fontSize: 16, height: 1.7, color: T.fg);
    if (!live) return Text(widget.text, style: style);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: widget.text.substring(0, _n.clamp(0, widget.text.length))),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              width: 2,
              height: 17,
              margin: const EdgeInsets.only(left: 3),
              decoration: BoxDecoration(
                color: _caret ? T.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
        ],
      ),
      semanticsLabel: widget.text,
    );
  }
}

/// "FMD AI is thinking…": three dots bouncing in turn.
class ThinkingDots extends StatefulWidget {
  const ThinkingDots({super.key});
  @override
  State<ThinkingDots> createState() => _ThinkingDotsState();
}

class _ThinkingDotsState extends State<ThinkingDots> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  static const _phrases = [
    'Reading your question…',
    'Checking dental guidance…',
    'Putting it simply…',
    'Almost there…',
  ];
  int _phrase = 0;
  late final Timer _t = Timer.periodic(const Duration(milliseconds: 1500), (_) {
    if (mounted) setState(() => _phrase++);
  });

  @override
  void initState() {
    super.initState();
    _t; // starts the phrase timer
  }

  @override
  void dispose() {
    _t.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      liveRegion: true,
      label: 'FMD AI is thinking',
      child: Row(
        children: [
          ExcludeSemantics(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) => Row(
                children: [
                  for (var i = 0; i < 3; i++)
                    () {
                      // Each dot is a beat behind the one before it.
                      final p = still ? 0.0 : ((_c.value - i * 0.15) % 1.0);
                      final wave = p < 0.5 ? (p / 0.5) : (1 - (p - 0.5) / 0.5);
                      final e = Curves.easeInOut.transform(wave);
                      return Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 6),
                        transform: Matrix4.translationValues(0, -5 * e, 0),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF38BDF8).withValues(alpha: 0.35 + 0.65 * e),
                        ),
                      );
                    }(),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, .5), end: Offset.zero).animate(a),
                child: c,
              ),
            ),
            layoutBuilder: (cur, prev) => Stack(children: [...prev, ?cur]),
            child: Text(
              _phrases[_phrase % _phrases.length],
              key: ValueKey(_phrase),
              style: T.small.copyWith(fontSize: 13.5, color: const Color(0xFFBCD0FF)),
            ),
          ),
        ],
      ),
    );
  }
}

class UserBubble extends StatelessWidget {
  const UserBubble(this.m, {super.key});
  final J m;
  @override
  Widget build(BuildContext context) {
    final text = (m['text'] as String?) ?? '';
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final a in objs(m['attachments']))
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0x0AFFFFFF),
                  border: Border.all(color: T.border),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const FmdIcon('clip', size: 14, color: T.muted),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(a['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small),
                    ),
                  ],
                ),
              ),
            if (text.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF6E97FF), T.accent, Color(0xFF3D5BD9)],
                  ),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(22),
                    topRight: Radius.circular(22),
                    bottomLeft: Radius.circular(22),
                    bottomRight: Radius.circular(6),
                  ),
                  boxShadow: [BoxShadow(color: T.accent.withValues(alpha: .35), blurRadius: 18, spreadRadius: -6)],
                ),
                child: Text(text, style: T.body.copyWith(fontSize: 15.5, height: 1.5, color: Colors.white)),
              ),
          ],
        ),
      ),
    );
  }
}

/// One answer from FMD AI: its name, the text (typed out while [live]), a note, what it is, buttons to FMD pages, and
/// Copy / Helpful / Not helpful. An urgent answer is a red card with Call 112 instead.
class Reply extends StatefulWidget {
  const Reply(
    this.m, {
    super.key,
    required this.live,
    required this.onAction,
    required this.onRate,
    this.onGrow,
    this.followUps = const [],
    this.onAsk,
  });
  final List<String> followUps;
  final ValueChanged<String>? onAsk;
  final J m;
  final bool live;
  final ValueChanged<String> onAction;
  final ValueChanged<bool> onRate;
  final VoidCallback? onGrow;
  @override
  State<Reply> createState() => _ReplyState();
}

class _ReplyState extends State<Reply> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.m['text'] as String));
    HapticFeedback.selectionClick();
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final live = widget.live;
    final urgent = m['urgent'] == true;
    final actions = objs(m['actions']);
    final helpful = m['helpful'] as bool?;
    Widget act(String icon, String label, VoidCallback onTap, {Color? color, bool on = false}) => Semantics(
      button: true,
      label: label,
      toggled: on ? true : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(child: FmdIcon(icon, size: 17, color: color ?? T.muted)),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Rise(
          child: Row(
            children: [
              _LiveAvatar(live: live),
              const SizedBox(width: 10),
              Text('FMD AI', style: T.label.copyWith(color: T.fg)),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: live
                    ? Padding(
                        key: const ValueKey('live'),
                        padding: const EdgeInsets.only(left: 8),
                        child: Text('answering…', style: T.small.copyWith(color: T.accent, fontSize: 12.5)),
                      )
                    : const SizedBox.shrink(key: ValueKey('idle')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (urgent)
          Rise(
            delay: const Duration(milliseconds: 120),
            child: Semantics(
              liveRegion: true,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: T.error.withValues(alpha: 0.08),
                  border: Border.all(color: T.error.withValues(alpha: 0.55)),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const FmdIcon('alert', size: 20, color: T.error),
                        const SizedBox(width: 8),
                        Text('This may need urgent care', style: T.h3.copyWith(fontSize: 15.5)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(m['text'] as String, style: T.body.copyWith(fontSize: 14.5, color: T.fg)),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Btn.small('Call 112', icon: 'phone', onPressed: () => launchUrl(Uri.parse('tel:112'))),
                        for (final a in actions)
                          Btn.small(
                            a['label'] as String,
                            kind: BtnKind.secondary,
                            onPressed: () => widget.onAction(a['href'] as String),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          )
        else ...[
          Rise(
            delay: const Duration(milliseconds: 120),
            child: Typed(m['text'] as String, live: live, onGrow: widget.onGrow),
          ),
          // The rest comes in once it has finished typing.
          if (!live && m['note'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Rise(child: Text(m['note'] as String, style: T.small.copyWith(fontSize: 13.5))),
            ),
          if (!live)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Rise(
                delay: const Duration(milliseconds: 120),
                child: const Align(
                  alignment: Alignment.centerLeft,
                  child: Pill('Educational guidance, not a diagnosis', color: T.muted),
                ),
              ),
            ),
          if (!live && actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Rise(
                delay: const Duration(milliseconds: 240),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final a in actions)
                      Btn.small(
                        a['label'] as String,
                        kind: BtnKind.secondary,
                        onPressed: () => widget.onAction(a['href'] as String),
                      ),
                  ],
                ),
              ),
            ),
        ],
        if (!live)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 0),
            child: Rise(
              delay: const Duration(milliseconds: 300),
              child: Row(
                children: [
                  act(_copied ? 'check' : 'copy', _copied ? 'Copied' : 'Copy', _copy, color: _copied ? T.ok : null),
                  act(
                    'thumbup',
                    'Helpful',
                    () => widget.onRate(true),
                    color: helpful == true ? const Color(0xFF38BDF8) : null,
                    on: helpful == true,
                  ),
                  act(
                    'thumbdown',
                    'Not helpful',
                    () => widget.onRate(false),
                    color: helpful == false ? const Color(0xFF38BDF8) : null,
                    on: helpful == false,
                  ),
                  const SizedBox(width: 4),
                  Text('Was this helpful?', style: T.small.copyWith(fontSize: 12.5)),
                ],
              ),
            ),
          ),
        if (!live && !urgent && widget.followUps.isNotEmpty && widget.onAsk != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, q) in widget.followUps.indexed)
                  Rise(
                    delay: Duration(milliseconds: 450 + i * 90),
                    dy: 14,
                    blur: 0,
                    child: PressScale(
                      child: GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          widget.onAsk!(q);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: T.accent.withValues(alpha: .10),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: T.accent.withValues(alpha: .35)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const FmdIcon('spark', size: 13, color: T.accent),
                              const SizedBox(width: 6),
                              Text(q, style: T.small.copyWith(color: const Color(0xFFBCD0FF), fontSize: 13)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// FMD AI's small round face beside each answer; while it is answering, a ring of light breathes around it.
class _LiveAvatar extends StatefulWidget {
  const _LiveAvatar({required this.live});
  final bool live;
  @override
  State<_LiveAvatar> createState() => _LiveAvatarState();
}

class _LiveAvatarState extends State<_LiveAvatar> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didUpdateWidget(_LiveAvatar old) {
    super.didUpdateWidget(old);
    if (widget.live && !_c.isAnimating) _c.repeat(reverse: true);
    if (!widget.live && _c.isAnimating) _c.animateTo(0);
  }

  @override
  void initState() {
    super.initState();
    if (widget.live) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) => Container(
      width: 32,
      height: 32,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0x1AFFFFFF),
        border: Border.all(color: T.accent.withValues(alpha: .35 + .5 * _c.value)),
        boxShadow: [BoxShadow(color: T.accent.withValues(alpha: .55 * _c.value), blurRadius: 14, spreadRadius: 1)],
      ),
      child: Image.asset('assets/img/logo-mascot.webp', excludeFromSemantics: true),
    ),
  );
}
