// FMD AI's live mascot: the website's four mood videos (fmd-website/web/public/models/videos/assistant-*.webm),
// crossfading as the chat moves between waiting, listening, thinking and explaining.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// idle: a little hand movement · listening: hand by the ear, while you type · thinking: hand to the chin, while the
/// answer comes · explaining: presenting with both hands, while the answer types out.
enum Mood { idle, listening, thinking, explaining }

// The videos carry their transparency in a VP9 alpha channel, which Android's player drops, leaving black where the
// page should show. This turns black into see-through (alpha follows brightness), so the mascot sits on any surface.
const _cutout = ColorFilter.matrix(<double>[1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 6, 6, 6, 0, 0]);

class AssistantMascot extends StatefulWidget {
  const AssistantMascot({
    super.key,
    required this.mood,
    this.height = 120,
    this.fade = const Duration(milliseconds: 500),
  });
  final Mood mood;
  final double height;

  /// How long the cross-fade between two moods takes. The clips share a standing pose, so a short one reads as a cut.
  final Duration fade;

  /// Loads a mood's clip ahead of its first use, so switching to it later is instant.
  static Future<void> preload(Mood m) => _clipFor(m).load();
  @override
  State<AssistantMascot> createState() => _AssistantMascotState();
}

// One player per mood for the whole app, shared by every mascot on screen: two mascots (the Home one and the one that
// flies in on the cold-open) show the very same frame, so handing over from one to the other is seamless.
class _Clip {
  _Clip(Mood m)
    : controller = VideoPlayerController.asset(
        'assets/video/assistant-${m.name}.webm',
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
  final VideoPlayerController controller;
  final users = <Object>{}; // mascots that want it playing right now
  bool ready = false;
  Future<void>? _loading;

  Future<void> load() => _loading ??= () async {
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setVolume(0);
      ready = true;
    } catch (_) {
      // A phone that can't play it keeps the still picture.
    }
  }();

  /// Plays while anyone wants it, pauses when nobody does.
  void sync() {
    if (!ready) return;
    if (users.isEmpty) {
      controller.pause();
    } else {
      controller.play();
    }
  }
}

final _clips = <Mood, _Clip>{};
_Clip _clipFor(Mood m) => _clips.putIfAbsent(m, () => _Clip(m));

class _AssistantMascotState extends State<AssistantMascot> {
  final _used = <Mood>{};
  final _ready = <Mood>{};
  bool _visible = true;
  Mood? _prev; // the mood just left: stays solid underneath while the new one fades in over it
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    _start(Mood.idle);
  }

  void _start(Mood m) {
    final clip = _clipFor(m);
    _used.add(m);
    if (clip.ready) {
      _ready.add(m); // already loaded by someone else: no still picture, no wait
      _sync();
      return;
    }
    clip.load().then((_) {
      if (!mounted || !clip.ready) return;
      setState(() => _ready.add(m));
      _sync();
    });
  }

  /// Only the current mood plays; the page being offscreen (another tab) stops asking for it.
  void _sync() {
    for (final m in _used) {
      final clip = _clipFor(m);
      if (_visible && m == widget.mood && _ready.contains(m)) {
        clip.users.add(this);
      } else {
        clip.users.remove(this);
      }
      clip.sync();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(AssistantMascot old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood) {
      _prev = old.mood;
      _settle?.cancel();
      _settle = Timer(widget.fade, () {
        if (mounted) setState(() => _prev = null);
      });
      _start(widget.mood);
      _sync();
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    for (final m in _used) {
      final clip = _clipFor(m)..users.remove(this);
      clip.sync();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = Image.asset('assets/img/mascot-guide-1024.webp', height: widget.height, excludeFromSemantics: true);
    if (MediaQuery.disableAnimationsOf(context)) return still;
    final fade = widget.fade;
    return ExcludeSemantics(
      child: SizedBox(
        height: widget.height,
        width: widget.height * 576 / 768,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // The still holds the place until the first video is ready.
            AnimatedOpacity(
              duration: fade,
              opacity: _ready.contains(Mood.idle) ? 0 : 1,
              child: FittedBox(child: still),
            ),
            // The current mood is drawn last, fading in over the one it replaces (which stays fully solid until it is
            // covered): a plain cross-fade dips both to half opacity and the page shows through as a ghost.
            for (final m in [...Mood.values.where((m) => m != widget.mood), widget.mood])
              if (_ready.contains(m))
                AnimatedOpacity(
                  key: ValueKey(m),
                  duration: fade,
                  curve: Curves.easeInOut,
                  // With no fade it is a plain cut: nothing is kept underneath (the clips' dark eyes are see-through, so
                  // a clip kept under another shows through as double eyes).
                  opacity: m == widget.mood || (m == _prev && fade > Duration.zero) ? 1 : 0,
                  child: ColorFiltered(colorFilter: _cutout, child: VideoPlayer(_clipFor(m).controller)),
                ),
          ],
        ),
      ),
    );
  }
}
