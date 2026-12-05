// FMD AI, laid out as the website's phone chat (fmd-website/web, Chat.tsx): a menu with your chats and tools, the
// language beside the name, a greeting with the live mascot on a new chat, then the conversation with the box docked
// below and the mascot beside it. Scripted replies behind the safety rules (assistant_script.dart); it never books,
// messages or pays for you.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/api/api_error.dart';
import '../../core/models/json.dart';
import '../../core/state.dart';
import '../../core/widgets/scaffolds.dart';
import '../../core/widgets/ui.dart';
import '../explore/data/explore_repository.dart';
import '../find/data/find_repository.dart';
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

/// It thinks at least this long before an answer shows, so its thinking pose reads.
const _minThink = Duration(milliseconds: 1800);

const languages = [('en', 'English'), ('hi', 'हिन्दी'), ('te', 'తెలుగు'), ('kn', 'ಕನ್ನಡ'), ('ta', 'தமிழ்')];

class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});
  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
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
    _focus.addListener(() => setState(() => _hasFocus = _focus.hasFocus));
    _input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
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
        if (send) _typer = Timer(const Duration(milliseconds: 450), () => _ask(q));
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

  Widget _mascot(double height) => AssistantMascot(key: _mascotKey, mood: _mood, height: height);

  Widget _composer() {
    final focused = _hasFocus;
    final canSend = !_busy && (_input.text.trim().isNotEmpty || _files.isNotEmpty);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: T.surface2,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: focused ? T.accent.withValues(alpha: 0.6) : const Color(0x2B96B4FF)),
        boxShadow: [
          BoxShadow(
            color: focused ? T.accent.withValues(alpha: 0.3) : const Color(0xA6000000),
            blurRadius: focused ? 30 : 22,
            offset: const Offset(0, 14),
            spreadRadius: -12,
          ),
        ],
      ),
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
              hintText: _fresh ? "Describe what you're noticing…" : 'Ask anything about your teeth…',
            ),
          ),
          Row(
            children: [
              _CircleButton(icon: 'plus', label: 'Attach a photo', bordered: true, onTap: _attach),
              const SizedBox(width: 6),
              _CircleButton(icon: 'bulb', label: 'Suggest a question', onTap: _suggest),
              const Spacer(),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: canSend ? 1 : 0.35,
                child: PressScale(
                  enabled: canSend,
                  child: Semantics(
                    button: true,
                    enabled: canSend,
                    label: 'Send',
                    child: GestureDetector(
                      onTap: canSend ? _ask : null,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(color: T.primary, shape: BoxShape.circle),
                        child: const Center(child: FmdIcon('arrowup', size: 20, color: T.onPrimary)),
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
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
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
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: T.pad),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _mascot(keyboard ? 80 : 136),
                            const Gap(10),
                            Rise(
                              key: const ValueKey('greeting'),
                              delay: const Duration(milliseconds: 150),
                              child: Text(
                                'Ask about your teeth, in your own words',
                                textAlign: TextAlign.center,
                                style: T.title.copyWith(fontSize: 26, height: 1.2, letterSpacing: -0.65),
                              ),
                            ),
                            const Gap(10),
                            Rise(
                              delay: const Duration(milliseconds: 300),
                              child: Text(
                                "It explains and points you to the right care. It doesn't diagnose, prescribe, or book anything for you.",
                                textAlign: TextAlign.center,
                                style: T.small.copyWith(fontSize: 13.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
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
                        if (_busy) const Rise(key: ValueKey('thinking'), dy: 8, blur: 0, child: ThinkingDots()),
                        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: ErrorBox(_error)),
                      ],
                    ),
            ),
            if (_fresh && _error != null)
              Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: ErrorBox(_error)),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: _fresh
                  ? _composer()
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        SizedBox(
                          width: 62,
                          height: 86,
                          child: Transform.translate(offset: const Offset(0, 8), child: _mascot(92)),
                        ),
                        const SizedBox(width: 6),
                        Expanded(child: _composer()),
                      ],
                    ),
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
