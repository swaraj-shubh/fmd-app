// FMD AI's live mascot: the website's four mood videos (fmd-website/web/public/models/videos/assistant-*.webm),
// crossfading as the chat moves between waiting, listening, thinking and explaining.
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// idle: a little hand movement · listening: hand by the ear, while you type · thinking: hand to the chin, while the
/// answer comes · explaining: presenting with both hands, while the answer types out.
enum Mood { idle, listening, thinking, explaining }

// The videos carry their transparency in a VP9 alpha channel, which Android's player drops, leaving black where the
// page should show. This turns black into see-through (alpha follows brightness), so the mascot sits on any surface.
const _cutout = ColorFilter.matrix(<double>[1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 6, 6, 6, 0, 0]);

class AssistantMascot extends StatefulWidget {
  const AssistantMascot({super.key, required this.mood, this.height = 120});
  final Mood mood;
  final double height;
  @override
  State<AssistantMascot> createState() => _AssistantMascotState();
}

class _AssistantMascotState extends State<AssistantMascot> {
  final _players = <Mood, VideoPlayerController>{};
  final _ready = <Mood>{};
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _start(Mood.idle);
  }

  Future<void> _start(Mood m) async {
    if (_players.containsKey(m)) return;
    final c = VideoPlayerController.asset(
      'assets/video/assistant-${m.name}.webm',
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _players[m] = c;
    try {
      await c.initialize();
      await c.setLooping(true);
      await c.setVolume(0);
      if (!mounted) return;
      setState(() => _ready.add(m));
      _sync();
    } catch (_) {
      // A phone that can't play it keeps the still picture.
    }
  }

  /// Only the current mood plays; the page being offscreen (another tab) pauses everything.
  void _sync() {
    for (final MapEntry(:key, :value) in _players.entries) {
      if (!value.value.isInitialized) continue;
      if (_visible && key == widget.mood) {
        value.play();
      } else {
        value.pause();
      }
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
      _start(widget.mood);
      _sync();
    }
  }

  @override
  void dispose() {
    for (final c in _players.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = Image.asset('assets/img/mascot-guide-1024.webp', height: widget.height, excludeFromSemantics: true);
    if (MediaQuery.disableAnimationsOf(context)) return still;
    final fade = const Duration(milliseconds: 500);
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
            for (final m in Mood.values)
              if (_ready.contains(m))
                AnimatedOpacity(
                  duration: fade,
                  curve: Curves.easeInOut,
                  opacity: m == widget.mood ? 1 : 0,
                  child: ColorFiltered(colorFilter: _cutout, child: VideoPlayer(_players[m]!)),
                ),
          ],
        ),
      ),
    );
  }
}
