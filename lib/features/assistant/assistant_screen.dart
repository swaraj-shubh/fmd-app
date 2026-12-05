// FMD AI, laid out as the website's phone chat (fmd-website/web, Chat.tsx): a menu with your chats and tools, the
// language beside the name, a greeting with the live mascot on a new chat, then the conversation with the box docked
// below and the mascot beside it. Scripted replies behind the safety rules (assistant_script.dart); it never books,
// messages or pays for you.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json.dart';
import '../../core/state.dart';
import '../../core/widgets/motion.dart' show Glow;
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import '../explore/data/explore_repository.dart';
import '../find/data/find_repository.dart';
import '../home/home_hero.dart' show greetingFor;
import '../home/home_intro.dart' show MascotAura;
import 'assistant_repository.dart';
import 'chat_widgets.dart';
import 'drawer.dart';
import 'mascot.dart';

/// What the chip says, and the question it asks.
const _suggestions = [
  ('Tooth sensitivity', 'My tooth hurts when I drink something cold'),
  ('Braces or aligners', "Braces or clear aligners: what's the difference?"),
  ('First visit', 'How do I prepare for my first dental visit?'),
  ('Cleaning', 'How often should I get a cleaning?'),
];

/// The starter cards on a new chat: an emoji, a tint, then the chip's title and question.
const _starterLook = [
  ('❄️', Color(0xFF38BDF8)),
  ('😁', Color(0xFFB06CFF)),
  ('🗓️', Color(0xFF34D399)),
  ('✨', Color(0xFFFBBF24)),
];

/// Example questions the empty box rotates through, so there is always something to try.
const _hints = [
  'Why does my tooth hurt with cold water?',
  'Is teeth whitening safe?',
  'What should I do about bleeding gums?',
  'How do I prepare for a root canal?',
  'How often should I really floss?',
  'Do I need to replace my old filling?',
];

/// Quick next questions after an answer.
const _followUps = [
  'What can I do at home?',
  'When should I see a dentist?',
  'Explain it more simply',
  'What would a dentist check?',
];

/// It thinks at least this long before an answer shows, so its thinking pose reads.
const _minThink = Duration(milliseconds: 1800);

const languages = [('en', 'English'), ('hi', 'हिन्दी'), ('te', 'తెలుగు'), ('kn', 'ಕನ್ನಡ'), ('ta', 'தமிழ்')];

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});
  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  // Plays each time this tab comes on screen: the welcome builds up piece by piece (see _stage).
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );
  late final AnimationController _spin = AnimationController(vsync: this, duration: MascotAura.loop)..repeat();
  late final AnimationController _hop = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  bool _active = false;
  int _hint = 0;
  Timer? _hintTimer;
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _mascotKey = GlobalKey(); // one mascot, moving between the greeting and the box
  final _files = <({String name, String type, int size})>[];
  List<J> _messages = [];
  J? _pending; // the question on its way, shown before the answer comes back
  String? _conversation, _error, _live;
  String _lang = 'en';
  bool _busy = false, _hasFocus = false;
  int _tip = 0;
  Timer? _typer, _liveTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(() => setState(() => _hasFocus = _focus.hasFocus));
    _input.addListener(() => setState(() {}));
    _hintTimer = Timer.periodic(const Duration(milliseconds: 3600), (_) {
      if (mounted && _active && _fresh && !_hasFocus && _input.text.isEmpty) setState(() => _hint++);
    });
  }

  // The tab bar's Scaffold already shrinks this page for the keyboard and reports no inset to it, so the keyboard is
  // read from the view itself.
  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = TickerMode.valuesOf(context).enabled;
    if (on && !_active) _enter.forward(from: MediaQuery.disableAnimationsOf(context) ? 1 : 0);
    _active = on;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hintTimer?.cancel();
    _enter.dispose();
    _spin.dispose();
    _hop.dispose();
    _typer?.cancel();
    _liveTimer?.cancel();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The mascot beside the box: thinks while the answer comes, explains while it types out, listens while you type.
  Mood get _mood => _busy
      ? Mood.thinking
      : _live != null
      ? Mood.explaining
      : (_hasFocus && _input.text.trim().isNotEmpty)
      ? Mood.listening
      : Mood.idle;

  bool get _fresh => _messages.isEmpty && _pending == null;

  void _reset() {
    _typer?.cancel();
    _liveTimer?.cancel();
    setState(() {
      _messages = [];
      _pending = null;
      _conversation = null;
      _error = null;
      _live = null;
      _files.clear();
    });
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: fmdEase);
    }
  });

  Future<void> _ask([String? text]) async {
    final q = (text ?? _input.text).trim();
    if (_busy || (q.isEmpty && _files.isEmpty)) return;
    _typer?.cancel();
    _liveTimer?.cancel();
    final files = [
      for (final f in _files) {'name': f.name, 'type': f.type, 'size': f.size},
    ];
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
      _live = null; // an answer still typing out shows in full
      _pending = {'role': 'user', 'text': q, 'attachments': files};
    });
    _input.clear();
    _toEnd();
    try {
      final done = await Future.wait<dynamic>([
        ref.read(exploreRepoProvider).ask(q, _conversation, language: _lang, attachments: files),
        Future<void>.delayed(_minThink),
      ]);
      final r = done[0] as J;
      if (!mounted) return;
      final reply = r['reply'] as J;
      setState(() {
        _conversation = r['conversation_id'] as String?;
        _messages = [..._messages, r['user'] as J, reply];
        _files.clear();
        _live = reply['id'] as String?;
      });
      ref.invalidate(conversationsProvider);
      HapticFeedback.selectionClick();
      _liveTimer = Timer(typeTime(reply['text'] as String) + const Duration(milliseconds: 200), () {
        if (mounted && _live == reply['id']) {
          setState(() => _live = null);
          // The buttons and the rating row rise in after it; keep them in view.
          _toEnd();
          Future<void>.delayed(const Duration(milliseconds: 700), () {
            if (mounted) _toEnd();
          });
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = ApiError.from(e).message;
        if (_input.text.isEmpty) _input.text = q; // nothing is lost
      });
    } finally {
      if (mounted) {
        setState(() {
          _pending = null;
          _busy = false;
        });
        _toEnd();
      }
    }
  }

  /// Types a question into the box letter by letter (and, with [send], sends it after a beat), as the website does.
  void _typeIn(String q, {bool send = false}) {
    _typer?.cancel();
    _focus.requestFocus();
    var n = 0;
    _typer = Timer.periodic(const Duration(milliseconds: 28), (t) {
      n++;
      _input.value = TextEditingValue(
        text: q.substring(0, n),
        selection: TextSelection.collapsed(offset: n),
      );
      if (n >= q.length) {
        t.cancel();
        if (send) {
          _typer = Timer(const Duration(milliseconds: 450), () {
            _focus.unfocus(); // the answer needs the room
            _ask(q);
          });
        }
      }
    });
  }

  void _suggest() {
    HapticFeedback.selectionClick();
    _typeIn(_suggestions[_tip % _suggestions.length].$2);
    _tip++;
  }

  Future<void> _attach() async {
    if (_files.length >= 3) return setState(() => _error = 'You can attach up to 3 files.');
    final picked = await ImagePicker().pickMultiImage();
    if (picked.isEmpty) return;
    for (final x in picked.take(3 - _files.length)) {
      final name = x.name;
      final ext = name.split('.').last.toLowerCase();
      final type = switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => x.mimeType ?? '',
      };
      final size = await x.length();
      if (!const ['image/jpeg', 'image/png', 'image/webp'].contains(type)) {
        return setState(() => _error = 'Attach a PDF, JPG, PNG or WebP.');
      }
      if (size > 20 * 1024 * 1024) return setState(() => _error = 'Attach a file under 20 MB.');
      setState(() {
        _error = null;
        _files.add((name: name, type: type, size: size));
      });
    }
  }

  void _go(String href) {
    final u = Uri.parse(href);
    if (u.path.startsWith('/assistant/tools/')) return unawaited(context.push(u.path));
    if (u.path == '/find') {
      ref.read(findPresetProvider.notifier).set((
        specialty: u.queryParameters['specialty'],
        treatment: u.queryParameters['treatment'],
      ));
    }
    context.go(u.path);
  }

  void _rate(J m, bool helpful) {
    HapticFeedback.selectionClick();
    setState(() => m['helpful'] = helpful);
    ref.read(assistantRepoProvider).rate(_conversation, m['id'] as String, helpful).ignore();
  }

  Future<void> _pickLanguage() async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Reply language', style: T.cardTitle),
              ),
            ),
            for (final (code, label) in languages)
              ListTile(
                title: Text(label, style: T.body.copyWith(color: T.fg)),
                trailing: code == _lang ? const FmdIcon('check', size: 20, color: T.accent) : null,
                onTap: () => Navigator.pop(c, code),
              ),
            const Gap(8),
          ],
        ),
      ),
    );
    if (pick != null && pick != _lang) {
      HapticFeedback.selectionClick();
      setState(() => _lang = pick);
    }
  }

  void _openMenu() {
    HapticFeedback.selectionClick();
    showAssistantDrawer(
      context,
      currentId: _conversation,
      onNewChat: _reset,
      onOpen: (c) {
        _typer?.cancel();
        _liveTimer?.cancel();
        setState(() {
          _messages = objs(c['messages']);
          _conversation = c['id'] as String;
          _pending = null;
          _live = null;
          _error = null;
        });
        _toEnd();
      },
      onDeleted: (id) {
        if (id == null || id == _conversation) _reset();
      },
    );
  }

  /// A piece of the entrance: it rises (and grows from [from]) between [a] and [b] of the entrance, then stays put.
  Widget _stage(double a, double b, Widget child, {double dy = 26, double from = 1, Curve curve = fmdEase}) =>
      AnimatedBuilder(
        animation: _enter,
        child: child,
        builder: (_, c) {
          final t = curve.transform(((_enter.value - a) / (b - a)).clamp(0.0, 1.0));
          return Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, (1 - t) * dy),
              child: Transform.scale(scale: from + (1 - from) * t, child: c),
            ),
          );
        },
      );

  /// Tapping the mascot makes it hop and puts an idea in the box.
  void _tapMascot() {
    HapticFeedback.mediumImpact();
    _hop.forward(from: 0);
    _suggest();
  }

  Widget _mascotStage(double h) => SizedBox(
    width: 280,
    height: h + 14,
    child: Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        Positioned(
          bottom: -h * .35,
          child: Glow(size: h * 2.1),
        ),
        AnimatedBuilder(
          animation: Listenable.merge([_spin, _hop]),
          builder: (_, _) {
            final still = MediaQuery.disableAnimationsOf(context);
            final lift = still ? 0.0 : math.sin(_spin.value * math.pi * 4) * 5 + math.sin(_hop.value * math.pi) * 22;
            return Transform.translate(
              offset: Offset(0, -lift),
              child: SizedBox(
                width: h * .75,
                height: h,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (!still) Positioned.fill(child: CustomPaint(painter: MascotAura(_spin.value, front: false))),
                    Semantics(
                      button: true,
                      label: 'FMD AI mascot. Tap for an idea',
                      child: GestureDetector(onTap: _tapMascot, behavior: HitTestBehavior.opaque, child: _mascot(h)),
                    ),
                    if (!still)
                      Positioned.fill(
                        child: IgnorePointer(child: CustomPaint(painter: MascotAura(_spin.value, front: true))),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    ),
  );

  Widget _starter(int i) {
    final (title, q) = _suggestions[i];
    final (emoji, tint) = _starterLook[i];
    return Expanded(
      child: _stage(
        .46 + i * .07,
        .8 + i * .05,
        PressScale(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              _typeIn(q, send: true);
            },
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [tint.withValues(alpha: .20), tint.withValues(alpha: .05)],
                ),
                border: Border.all(color: tint.withValues(alpha: .32)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: .22),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(emoji, style: const TextStyle(fontSize: 18)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      style: T.label.copyWith(color: T.fg, fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        dy: 30,
        from: .9,
        curve: Curves.easeOutBack,
      ),
    );
  }

  Widget _welcome(bool keyboard, String name) {
    final now = DateTime.now();
    final hello = name.isEmpty ? greetingFor(now) : '${greetingFor(now)}, $name';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: T.pad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _stage(0, .5, _mascotStage(keyboard ? 88 : 168), dy: 70, from: .45, curve: Curves.easeOutBack),
            const Gap(8),
            _stage(
              .2,
              .55,
              Column(
                children: [
                  Text(hello, style: T.bodyMuted.copyWith(fontSize: 15)),
                  const Gap(4),
                  ShaderMask(
                    shaderCallback: (r) =>
                        const LinearGradient(colors: [Colors.white, Color(0xFFB7CBFF)]).createShader(r),
                    child: Text(
                      "What's on your smile today?",
                      textAlign: TextAlign.center,
                      style: T.title.copyWith(fontSize: 28, height: 1.15, letterSpacing: -0.7, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
            const Gap(8),
            _stage(
              .3,
              .62,
              Text(
                'Ask in your own words. I explain, and point you to the right care.',
                textAlign: TextAlign.center,
                style: T.small.copyWith(fontSize: 13.5),
              ),
            ),
            if (!keyboard) ...[
              const Gap(18),
              Row(children: [_starter(0), const SizedBox(width: 10), _starter(1)]),
              const SizedBox(height: 10),
              Row(children: [_starter(2), const SizedBox(width: 10), _starter(3)]),
              const Gap(14),
              _stage(
                .85,
                1,
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const FmdIcon('shield', size: 13, color: T.muted),
                    const SizedBox(width: 6),
                    Text("Doesn't diagnose, prescribe, or book for you", style: T.small.copyWith(fontSize: 12)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Under the latest answer: the mascot on the left (thinking while the answer comes, explaining while it types), and on
  /// the right either the thinking line or the follow-up questions, right-aligned.
  Widget _tail() {
    final last = _messages.isEmpty ? null : _messages.last;
    final showAsk = !_busy && _live == null && last != null && last['role'] != 'user' && last['urgent'] != true;
    final at = _messages.length ~/ 2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        SizedBox(width: 75, height: 100, child: _mascot(100)),
        const SizedBox(width: 10),
        Expanded(
          child: _busy
              ? const Rise(key: ValueKey('thinking'), dy: 8, blur: 0, child: ThinkingDots())
              : showAsk
              ? Column(
                  key: ValueKey('ask${last['id']}'),
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var k = 0; k < 3; k++)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: _followChip(_followUps[(at + k) % _followUps.length], k),
                      ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _followChip(String q, int i) => Rise(
    delay: Duration(milliseconds: 400 + i * 100),
    dy: 14,
    blur: 0,
    child: PressScale(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          _ask(q);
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
              Flexible(
                child: Text(q, style: T.small.copyWith(color: const Color(0xFFBCD0FF), fontSize: 13)),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _mascot(double height) => AssistantMascot(key: _mascotKey, mood: _mood, height: height);

  Widget _composer() {
    final focused = _hasFocus;
    final canSend = !_busy && (_input.text.trim().isNotEmpty || _files.isNotEmpty);
    final hint = !_fresh
        ? 'Ask anything about your teeth…'
        : focused
        ? "Describe what you're noticing…"
        : _hints[_hint % _hints.length];
    final inner = Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: T.surface2, borderRadius: BorderRadius.circular(25.5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, f) in _files.indexed)
                    Rise(
                      key: ValueKey('${f.name}$i'),
                      duration: const Duration(milliseconds: 300),
                      blur: 0,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                        decoration: BoxDecoration(
                          color: const Color(0x0AFFFFFF),
                          border: Border.all(color: T.border),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0284C7),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Center(child: FmdIcon('clip', size: 14, color: Colors.white)),
                            ),
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 150),
                              child: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small),
                            ),
                            Semantics(
                              button: true,
                              label: 'Remove ${f.name}',
                              child: GestureDetector(
                                onTap: () => setState(() => _files.removeAt(i)),
                                child: const SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: Center(child: FmdIcon('x', size: 14, color: T.muted)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Stack(
            children: [
              TextField(
                controller: _input,
                focusNode: _focus,
                minLines: 1,
                maxLines: 5,
                maxLength: 2000,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.send,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _ask(),
                style: T.body.copyWith(fontSize: 16, color: T.fg),
                decoration: InputDecoration(
                  counterText: '',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
              if (_input.text.isEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 420),
                        switchInCurve: fmdEase,
                        transitionBuilder: (c, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween(begin: const Offset(0, .35), end: Offset.zero).animate(a),
                            child: c,
                          ),
                        ),
                        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
                        child: Text(
                          hint,
                          key: ValueKey(hint),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.body.copyWith(fontSize: 16, color: T.muted),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Row(
            children: [
              _CircleButton(icon: 'plus', label: 'Attach a photo', bordered: true, onTap: _attach),
              const SizedBox(width: 6),
              _CircleButton(icon: 'bulb', label: 'Suggest a question', onTap: _suggest),
              const Spacer(),
              AnimatedScale(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutBack,
                scale: canSend || _busy ? 1 : .88,
                child: PressScale(
                  enabled: canSend,
                  child: Semantics(
                    button: true,
                    enabled: canSend,
                    label: _busy ? 'FMD AI is answering' : 'Send',
                    child: GestureDetector(
                      onTap: canSend ? _ask : null,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: canSend || _busy ? null : const Color(0x14FFFFFF),
                          gradient: canSend || _busy
                              ? const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [Color(0xFF8FB2FF), T.accent, Color(0xFF3D5BD9)],
                                )
                              : null,
                          boxShadow: canSend
                              ? [BoxShadow(color: T.accent.withValues(alpha: .6), blurRadius: 18, spreadRadius: -3)]
                              : const [],
                        ),
                        child: Center(
                          child: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                                )
                              : FmdIcon('arrowup', size: 20, color: canSend ? Colors.white : T.muted),
                        ),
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
    // The border is a light that circles the box while you are writing in it.
    return AnimatedBuilder(
      animation: _spin,
      child: inner,
      builder: (_, child) => Container(
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(27),
          color: focused ? null : const Color(0x2B96B4FF),
          gradient: focused
              ? SweepGradient(
                  transform: GradientRotation(_spin.value * math.pi * 2),
                  colors: const [T.accent, Color(0xFF9CE7FF), Color(0xFFB06CFF), Color(0x335B8CFF), T.accent],
                )
              : null,
          boxShadow: [
            BoxShadow(
              color: focused ? T.accent.withValues(alpha: 0.32) : const Color(0xA6000000),
              blurRadius: focused ? 32 : 22,
              offset: const Offset(0, 14),
              spreadRadius: -12,
            ),
          ],
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // A different person never sees this conversation.
    ref.listen(sessionProvider.select((s) => s.value?.id), (_, _) => _reset());
    final draft = ref.watch(aiDraftProvider);
    if (draft != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(aiDraftProvider.notifier).set(null);
        _input.text = draft;
      });
    }
    final keyboard = View.of(context).viewInsets.bottom > 0;
    final langLabel = languages.firstWhere((l) => l.$1 == _lang).$2;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    _CircleButton(icon: 'menu', label: 'Chats and tools', size: 44, onTap: _openMenu),
                    Semantics(
                      button: true,
                      label: 'Reply language: $langLabel',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _pickLanguage,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                          child: Row(
                            children: [
                              Text('FMD AI', style: T.cardTitle.copyWith(fontSize: 17)),
                              const SizedBox(width: 6),
                              Text(langLabel, style: T.bodyMuted.copyWith(fontSize: 17)),
                              const SizedBox(width: 2),
                              const FmdIcon('chevdown', size: 16, color: T.muted),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Pill('Demo', color: T.muted),
                    const Spacer(),
                    _CircleButton(icon: 'edit', label: 'New chat', size: 44, onTap: _reset),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _fresh
                  ? _welcome(keyboard, ref.watch(sessionProvider).value?.firstName ?? '')
                  : ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      children: [
                        for (final m in _messages)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 28),
                            child: m['role'] == 'user'
                                ? Rise(
                                    key: ValueKey(m['id']),
                                    dy: 12,
                                    blur: 0,
                                    duration: const Duration(milliseconds: 380),
                                    child: UserBubble(m),
                                  )
                                : Reply(
                                    m,
                                    key: ValueKey(m['id']),
                                    live: _live == m['id'],
                                    onGrow: _toEnd,
                                    onAction: _go,
                                    onRate: (h) => _rate(m, h),
                                  ),
                          ),
                        if (_pending != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 28),
                            child: Rise(
                              key: const ValueKey('pending'),
                              dy: 12,
                              blur: 0,
                              duration: const Duration(milliseconds: 380),
                              child: UserBubble(_pending!),
                            ),
                          ),
                        _tail(),
                        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: ErrorBox(_error)),
                      ],
                    ),
            ),
            if (_fresh && _error != null)
              Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: ErrorBox(_error)),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: _stage(.12, .5, dy: 70, curve: Curves.easeOutCubic, _composer()),
            ),
            if (!keyboard) const Gap(dockClearance - 12),
          ],
        ),
      ),
    );
  }
}

/// A round 40 px icon button (the website's header and box buttons), pressing in a touch.
class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.size = 40,
    this.bordered = false,
  });
  final String icon, label;
  final VoidCallback onTap;
  final double size;
  final bool bordered;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: PressScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: bordered ? Border.all(color: T.border) : null,
          ),
          child: Center(child: FmdIcon(icon, size: 20, color: bordered ? const Color(0xFFD5DBE7) : T.muted)),
        ),
      ),
    ),
  );
}
