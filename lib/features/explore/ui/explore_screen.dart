import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/config.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/format.dart';
import '../../../core/models/json.dart';
import '../../../core/state.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/ui.dart';
import '../../../shells/gates.dart';
import '../data/explore_repository.dart';
import 'clips_view.dart';
import 'explore_widgets.dart';

/// Explore as on the website's phone view: Home | Discover | Clips.
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});
  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  int _view = 0;
  String _tab = 'foryou';
  String _q = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _pills() => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      children: [
        for (final (i, icon, label) in [(0, 'home', 'Home'), (1, 'search', 'Discover'), (2, 'play', 'Clips')])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              button: true,
              selected: _view == i,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _view = i);
                },
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: fmdEase,
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: _view == i ? T.surface2 : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _view == i ? T.border : Colors.transparent),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FmdIcon(icon, size: 18, color: _view == i ? T.fg : T.muted),
                      const SizedBox(width: 8),
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 240),
                        style: T.h3.copyWith(color: _view == i ? T.fg : T.muted),
                        child: Text(label),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_view == 2) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(padding: const EdgeInsets.fromLTRB(T.pad, 12, T.pad, 0), child: _pills()),
              const Expanded(child: ClipsView()),
              const Gap(dockClearance),
            ],
          ),
        ),
      );
    }
    final signedIn = ref.watch(sessionProvider).value != null;
    return TabPage(
      onRefresh: () async => ref
        ..invalidate(feedProvider)
        ..invalidate(momentsProvider),
      children: [_pills(), if (_view == 0) ..._home(signedIn) else ..._discover()],
    );
  }

  List<Widget> _home(bool signedIn) {
    final me = ref.watch(sessionProvider).value;
    final feed = ref.watch(feedProvider((tab: _tab, q: '')));
    return [
      const _Moments(),
      const Gap(14),
      Row(
        children: [
          SizedBox(
            width: 220,
            child: Segmented(
              tabs: const ['For you', 'Following'],
              index: _tab == 'foryou' ? 0 : 1,
              onChanged: (i) => setState(() => _tab = i == 0 ? 'foryou' : 'following'),
            ),
          ),
          const Spacer(),
          if (signedIn && (me?.isDentist ?? false))
            RoundIconButton(
              'plus',
              label: 'New post',
              onTap: () {
                if (requireVerified(context, me, 'post on Explore')) composePost(context);
              },
            ),
        ],
      ),
      const Gap(14),
      ...feed.when(
        skipLoadingOnReload: true,
        loading: () => [const SkeletonList(count: 2, height: 380)],
        error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(feedProvider))],
        data: (f) {
          final posts = objs(f['posts']);
          return [
            if (posts.isEmpty)
              const StateView(
                icon: 'compass',
                title: 'Nothing here yet',
                body: 'Follow dentists and clinics to see their posts.',
              ),
            for (final (i, p) in posts.indexed)
              Reveal(
                key: ValueKey('r-${p['id']}-$_tab'),
                index: i < 3 ? i : 0,
                dy: 30,
                child: PostCard(p, key: ValueKey('${p['id']}-${(p['creator'] as J)['following']}')),
              ),
            if (posts.isNotEmpty)
              Text(
                'Posts are by verified dentists${Config.demo ? ', clinics and students' : ' and clinics'}. Nothing is sponsored. Not medical advice.',
                style: T.small,
              ),
          ];
        },
      ),
    ];
  }

  List<Widget> _discover() {
    final topics = ref.watch(topicsProvider).value ?? const <J>[];
    return [
      TextField(
        controller: _search,
        textInputAction: TextInputAction.search,
        onSubmitted: (v) => setState(() => _q = v.trim()),
        decoration: const InputDecoration(
          hintText: 'Search a treatment, a problem or a dentist',
          prefixIcon: Padding(
            padding: EdgeInsets.all(12),
            child: FmdIcon('search', size: 18, color: T.muted),
          ),
        ),
      ),
      const Gap(16),
      if (_q.isEmpty) ...[
        Text('What would you like to know about?', style: T.h3),
        const Gap(12),
        for (final (i, t) in topics.indexed)
          Reveal(
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: CardBox(
                onTap: () => setState(() {
                  _q = t['tag'] as String;
                  _search.text = '#$_q';
                }),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t['title'] as String, style: T.h3),
                      const Gap(2),
                      Text(t['line'] as String, style: T.small),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ] else ...[
        Align(
          alignment: Alignment.centerLeft,
          child: LinkText(
            '‹ All topics',
            onTap: () => setState(() {
              _q = '';
              _search.clear();
            }),
          ),
        ),
        ...ref
            .watch(feedProvider((tab: 'foryou', q: _q)))
            .when(
              loading: () => [const SkeletonList(count: 1, height: 300)],
              error: (e, _) => [ErrorView(e)],
              data: (f) => [
                if (objs(f['posts']).isEmpty) const StateView(icon: 'search', title: 'No posts about that yet'),
                for (final (i, p) in objs(f['posts']).indexed)
                  Reveal(
                    index: i < 3 ? i : 0,
                    child: PostCard(p, key: ValueKey('s-${p['id']}')),
                  ),
              ],
            ),
      ],
    ];
  }
}

/// Pick a photo, then write the caption (only verified dentists and clinic owners can post).
Future<void> composePost(BuildContext context) async {
  final photo = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 80,
  );
  if (photo == null || !context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _Composer(path: photo.path, name: photo.name),
  );
}

class _Composer extends ConsumerStatefulWidget {
  const _Composer({required this.path, required this.name});
  final String path, name;
  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  final _caption = TextEditingController();
  bool _consent = false;
  String? _error;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    if (_caption.text.trim().isEmpty) return setState(() => _error = 'Write a caption');
    if (!_consent) return setState(() => _error = 'Confirm that no patient can be identified.');
    try {
      final live = await ref
          .read(exploreRepoProvider)
          .publish(caption: _caption.text.trim(), path: widget.path, filename: widget.name);
      if (!mounted) return;
      toast(context, live ? 'Your post is live.' : 'Sent to FMD for review. It shows in Explore once approved.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('New post', style: T.cardTitle),
          const Gap(12),
          Field(
            label: 'Caption',
            controller: _caption,
            maxLength: 600,
            maxLines: 4,
            hint: 'Use #tags so people can find it',
          ),
          Text('No prices, offers, contact details, before-and-after photos or patient reviews.', style: T.small),
          CheckRow(
            value: _consent,
            onChanged: (v) => setState(() => _consent = v),
            label: const Text('I may share this photo, and no patient can be identified in this post'),
          ),
          const Gap(8),
          ErrorBox(_error),
          Btn('Publish', busyLabel: 'Publishing…', onPressed: _publish),
        ],
      ),
    ),
  );
}

/// Moments from the last day, as a rail of rings: they pop in one after another, and an unseen one wears a gradient.
class _Moments extends ConsumerWidget {
  const _Moments();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rings = ref.watch(momentsProvider).value;
    return CardBox(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Moments', style: T.h3)),
              Text('From the last 24 hours', style: T.small),
            ],
          ),
          const Gap(12),
          SizedBox(
            height: 96,
            child: rings == null
                ? const Skeleton(height: 80)
                : ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final (i, r) in rings.indexed)
                        Reveal(
                          index: i,
                          dy: 0,
                          scale: 0.7,
                          child: Semantics(
                            button: true,
                            label: 'Moments from ${(r['creator'] as J)['name']}',
                            excludeSemantics: true,
                            child: PressScale(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () async {
                                  HapticFeedback.selectionClick();
                                  await Navigator.of(context, rootNavigator: true).push(
                                    PageRouteBuilder<void>(
                                      transitionDuration: const Duration(milliseconds: 320),
                                      reverseTransitionDuration: const Duration(milliseconds: 240),
                                      pageBuilder: (_, _, _) => MomentViewer(r),
                                      transitionsBuilder: (_, a, _, child) {
                                        final t = CurvedAnimation(parent: a, curve: fmdEase);
                                        return FadeTransition(
                                          opacity: t,
                                          child: ScaleTransition(
                                            scale: Tween(begin: .92, end: 1.0).animate(t),
                                            child: child,
                                          ),
                                        );
                                      },
                                    ),
                                  );
                                  if (ref.read(sessionProvider).value != null) {
                                    await ref.read(exploreRepoProvider).seen((r['creator'] as J)['id'] as String);
                                    ref.invalidate(momentsProvider);
                                  }
                                },
                                child: SizedBox(
                                  width: 80,
                                  child: Column(
                                    children: [
                                      AnimatedContainer(
                                        duration: const Duration(milliseconds: 400),
                                        width: 68,
                                        height: 68,
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: r['seen'] == true
                                              ? null
                                              : const SweepGradient(
                                                  colors: [T.accent, Color(0xFFB06CFF), Color(0xFFFF7AB6), T.accent],
                                                ),
                                          color: r['seen'] == true ? T.border : null,
                                        ),
                                        child: Container(
                                          padding: const EdgeInsets.all(2),
                                          decoration: const BoxDecoration(shape: BoxShape.circle, color: T.bg),
                                          child: CircleAvatar(
                                            backgroundImage: exploreImage(
                                              ((r['creator'] as J)['photo'] as String?) ??
                                                  objs(r['items']).first['image'] as String,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const Gap(6),
                                      Text(
                                        (r['creator'] as J)['handle'] as String,
                                        style: T.small.copyWith(color: r['seen'] == true ? T.muted : T.fg),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Full screen moment: tap the right side to move on, the left to go back.
class MomentViewer extends StatefulWidget {
  const MomentViewer(this.ring, {super.key});
  final J ring;
  @override
  State<MomentViewer> createState() => _MomentViewerState();
}

class _MomentViewerState extends State<MomentViewer> with SingleTickerProviderStateMixin {
  static const _each = Duration(seconds: 5);
  late final AnimationController _bar = AnimationController(vsync: this, duration: _each);
  int _i = 0;

  List<J> get _items => objs(widget.ring['items']);

  @override
  void initState() {
    super.initState();
    _bar.addStatusListener((st) {
      if (st == AnimationStatus.completed) _go(1);
    });
    _bar.forward();
  }

  @override
  void dispose() {
    _bar.dispose();
    super.dispose();
  }

  void _go(int by) {
    if (by > 0 && _i == _items.length - 1) {
      Navigator.pop(context);
      return;
    }
    setState(() => _i = (_i + by).clamp(0, _items.length - 1));
    _bar.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final creator = widget.ring['creator'] as J;
    final item = items[_i];
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: GestureDetector(
          onTapUp: (d) => _go(d.localPosition.dx > MediaQuery.sizeOf(context).width / 3 ? 1 : -1),
          onLongPressStart: (_) => _bar.stop(),
          onLongPressEnd: (_) => _bar.forward(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: Image(
                  key: ValueKey(_i),
                  image: exploreImage(item['image'] as String),
                  fit: BoxFit.contain,
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
              Positioned(
                top: 8,
                left: 10,
                right: 10,
                child: Column(
                  children: [
                    Row(
                      children: [
                        for (var k = 0; k < items.length; k++)
                          Expanded(
                            child: Container(
                              height: 3,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                              alignment: Alignment.centerLeft,
                              child: k < _i
                                  ? Container(color: Colors.white)
                                  : k == _i
                                  ? AnimatedBuilder(
                                      animation: _bar,
                                      builder: (_, _) => FractionallySizedBox(
                                        widthFactor: _bar.value,
                                        child: Container(color: Colors.white),
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                    const Gap(10),
                    Row(
                      children: [
                        CreatorAvatar(creator, size: 36),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${creator['name']} · ${fmtAgoShort(DateTime.parse(item['at'] as String))}',
                            style: T.label,
                          ),
                        ),
                        RoundIconButton('x', label: 'Close', onTap: () => Navigator.pop(context)),
                      ],
                    ),
                  ],
                ),
              ),
              Positioned(
                bottom: 24,
                left: 20,
                right: 20,
                child: Column(
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      child: Text(
                        item['caption'] as String,
                        key: ValueKey(_i),
                        textAlign: TextAlign.center,
                        style: T.h3,
                      ),
                    ),
                    if (creator['book'] != null) ...[
                      const Gap(12),
                      Btn.small(
                        'Book',
                        kind: BtnKind.primary,
                        onPressed: () {
                          Navigator.pop(context);
                          GoRouter.of(context).push('/book/${creator['book']}');
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
