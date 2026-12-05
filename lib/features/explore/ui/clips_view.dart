import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/models/json.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/ui.dart';
import '../data/explore_repository.dart';
import 'explore_widgets.dart';

/// Clips: one short video per page, swipe up for the next. Muted until asked.
class ClipsView extends ConsumerStatefulWidget {
  const ClipsView({super.key, this.by = '', this.start = 0});

  /// One dentist's reels (their id or FMD id), or everyone's when empty.
  final String by;

  /// The reel to open on.
  final int start;
  @override
  ConsumerState<ClipsView> createState() => _ClipsViewState();
}

class _ClipsViewState extends ConsumerState<ClipsView> {
  late int _current = widget.start;
  late final _page = PageController(initialPage: widget.start);
  bool _sound = false;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ref
      .watch(clipsProvider(widget.by))
      .when(
        skipLoadingOnReload: true,
        loading: () => const Padding(
          padding: EdgeInsets.all(T.pad),
          child: Skeleton(height: 500, radius: T.radius),
        ),
        error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(clipsProvider(widget.by))),
        data: (clips) => PageView.builder(
          controller: _page,
          scrollDirection: Axis.vertical,
          onPageChanged: (i) => setState(() => _current = i),
          itemCount: clips.length,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: _Clip(
              clips[i],
              key: ValueKey(clips[i]['id']),
              // Only the page in view, on the Explore tab, plays.
              play: i == _current && TickerMode.valuesOf(context).enabled,
              sound: _sound,
              inProfile: widget.by.isNotEmpty,
              onSound: () => setState(() => _sound = !_sound),
            ),
          ),
        ),
      );
}

class _Clip extends ConsumerStatefulWidget {
  const _Clip(
    this.clip, {
    super.key,
    required this.play,
    required this.sound,
    required this.onSound,
    required this.inProfile,
  });
  final J clip;
  final bool inProfile;
  final bool play, sound;
  final VoidCallback onSound;
  @override
  ConsumerState<_Clip> createState() => _ClipState();
}

class _ClipState extends ConsumerState<_Clip> {
  VideoPlayerController? _video;
  late bool _liked = widget.clip['liked'] == true;
  late int _likes = widget.clip['likes'] as int;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    final v = VideoPlayerController.asset(widget.clip['video'] as String);
    v.initialize().then((_) {
      if (!mounted) return v.dispose();
      v.setLooping(true);
      setState(() => _video = v);
      _sync();
    }, onError: (_) => v.dispose()); // the poster stays if the phone can't play it
  }

  void _sync() {
    final v = _video;
    if (v == null) return;
    v.setVolume(widget.sound ? 1 : 0);
    // Reduced motion: don't start by itself.
    final still = MediaQuery.disableAnimationsOf(context);
    widget.play && !_paused && !still ? v.play() : v.pause();
  }

  @override
  void didUpdateWidget(_Clip old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  Widget _action(String icon, String label, VoidCallback onTap, {Color color = Colors.white, bool? pop}) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Column(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: const BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle),
              alignment: Alignment.center,
              child: pop == null
                  ? FmdIcon(icon, size: 22, color: color)
                  : Pop(
                      on: pop,
                      child: FmdIcon(icon, size: 22, color: color),
                    ),
            ),
            const Gap(3),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.clip;
    final by = c['by'] as J;
    final v = _video;
    return ClipRRect(
      borderRadius: BorderRadius.circular(T.radius),
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              onTap: () {
                setState(() => _paused = !_paused);
                _sync();
              },
              child: v == null
                  ? Image(image: exploreImage(c['poster'] as String), fit: BoxFit.contain)
                  : Center(
                      child: AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v)),
                    ),
            ),
            if (_paused)
              const IgnorePointer(
                child: Center(child: FmdIcon('play', size: 54, color: Colors.white)),
              ),
            Positioned(
              top: 12,
              right: 12,
              child: TextButton(
                onPressed: widget.onSound,
                style: TextButton.styleFrom(backgroundColor: const Color(0x73000000), foregroundColor: Colors.white),
                child: Text(widget.sound ? 'Sound on' : 'Sound off'),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 90,
              child: Column(
                children: [
                  _action(
                    'heart',
                    '$_likes',
                    () async {
                      if (!requireSignIn(context, ref)) return;
                      setState(() {
                        _liked = !_liked;
                        _likes += _liked ? 1 : -1;
                      });
                      await ref.read(exploreRepoProvider).likeClip(c['id'] as String);
                    },
                    color: _liked ? T.error : Colors.white,
                    pop: _liked,
                  ),
                  _action('forward', 'Pass on', () {
                    Clipboard.setData(ClipboardData(text: '${c['title']} · FMD'));
                    toast(context, 'Copied. Paste it anywhere to pass it on.');
                  }),
                  _action('spark', 'Ask', () {
                    ref.read(aiDraftProvider.notifier).set(c['title'] as String);
                    context.go('/assistant');
                  }),
                ],
              ),
            ),
            Positioned(
              left: 14,
              right: 80,
              bottom: 14,
              child: Reveal(
                dy: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (by['book'] == null) return;
                        // Opened from that dentist's profile: go back to it instead of stacking it again.
                        widget.inProfile ? Navigator.of(context).maybePop() : context.push('/dentists/${by['book']}');
                      },
                      child: Row(
                        children: [
                          CreatorAvatar(by, size: 34),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              by['name'] as String,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.h3.copyWith(color: Colors.white),
                            ),
                          ),
                          if (by['book'] != null) ...[
                            const SizedBox(width: 6),
                            const FmdIcon('tooth', size: 14, color: Colors.white, label: 'Verified'),
                          ],
                        ],
                      ),
                    ),
                    const Gap(6),
                    Text.rich(
                      TextSpan(
                        style: T.body.copyWith(color: Colors.white),
                        children: [
                          TextSpan(
                            text: '${c['title']}. ',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(text: c['caption'] as String),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A dentist's reels, full screen, opened on the one you tapped. Swipe up for the next; the cross closes it.
Future<void> openReels(BuildContext context, {required String by, int start = 0}) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 340),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, _, _) => Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 52),
                  child: ClipsView(by: by, start: start),
                ),
                Positioned(
                  top: 6,
                  left: 10,
                  child: Builder(
                    builder: (c) => RoundIconButton('x', label: 'Close', onTap: () => Navigator.of(c).pop()),
                  ),
                ),
              ],
            ),
          ),
        ),
        transitionsBuilder: (context, a, _, child) {
          final t = CurvedAnimation(parent: a, curve: fmdEase, reverseCurve: Curves.easeInCubic);
          return FadeTransition(
            opacity: t,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, .08), end: Offset.zero).animate(t),
              child: child,
            ),
          );
        },
      ),
    );
