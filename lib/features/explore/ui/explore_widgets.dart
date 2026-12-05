import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/format.dart';
import '../../../core/models/json.dart';
import '../../../core/state.dart';
import '../../../core/widgets/ui.dart';
import '../data/explore_repository.dart';

/// The demo's `asset:` and `data:` image URLs.
ImageProvider exploreImage(String url) => url.startsWith('asset:')
    ? AssetImage(url.substring(6))
    : MemoryImage(base64Decode(url.substring(url.indexOf(',') + 1)));

/// A creator's initials on a soft tile, as on the website.
class Monogram extends StatelessWidget {
  const Monogram(this.name, {super.key, this.size = 44, this.ring = false});
  final String name;
  final double size;
  final bool ring;
  @override
  Widget build(BuildContext context) {
    final words = name.replaceFirst(RegExp(r'^Dr\.?\s+'), '').split(RegExp(r'\s+'));
    final initials = words.take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFE8EEFF),
          borderRadius: BorderRadius.circular(size * .32),
          border: ring ? Border.all(color: T.accent, width: 2) : null,
        ),
        child: Text(
          initials,
          style: TextStyle(color: const Color(0xFF1D3A8A), fontWeight: FontWeight.w800, fontSize: size * .34),
        ),
      ),
    );
  }
}

/// True when signed in; otherwise offers to log in.
bool requireSignIn(BuildContext context, WidgetRef ref) {
  if (ref.read(sessionProvider).value != null) return true;
  toast(context, 'Log in to do that.');
  context.push('/login');
  return false;
}

/// One post, laid out as the website's: header with Book, pictures, actions, appreciations, caption, tags.
class PostCard extends ConsumerStatefulWidget {
  const PostCard(this.post, {super.key});
  final J post;
  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard> {
  late bool _liked = widget.post['liked'] == true;
  late bool _kept = widget.post['kept'] == true;
  late int _likes = widget.post['likes'] as int;
  int _page = 0;
  bool _more = false;

  String get _id => widget.post['id'] as String;
  J get _creator => widget.post['creator'] as J;

  Future<void> _toggle(Future<void> Function() call, VoidCallback apply) async {
    if (!requireSignIn(context, ref)) return;
    setState(apply);
    try {
      await call();
    } catch (e) {
      if (!mounted) return;
      setState(apply); // undo
      toast(context, ApiError.from(e).message);
    }
  }

  void _like() => _toggle(() => ref.read(exploreRepoProvider).like(_id), () {
    _liked = !_liked;
    _likes += _liked ? 1 : -1;
  });

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    final images = strs(p['images']);
    final name = _creator['name'] as String;
    final handle = _creator['handle'] as String;
    final comments = p['comment_count'] as int;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: T.surface,
        borderRadius: BorderRadius.circular(T.radius),
        border: Border.all(color: T.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            child: Row(
              children: [
                Monogram(name),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(name, style: T.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                          const SizedBox(width: 5),
                          const FmdIcon('tooth', size: 14, color: T.accent, label: 'Verified'),
                          Text(' · ${fmtAgo(DateTime.parse(p['at'] as String))}', style: T.small),
                        ],
                      ),
                      Text(_creator['line'] as String, style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                if (_creator['book'] != null)
                  Btn.small(
                    'Book',
                    kind: BtnKind.primary,
                    onPressed: () {
                      if (requireSignIn(context, ref)) context.push('/book/${_creator['book']}');
                    },
                  ),
                PopupMenuButton<String>(
                  tooltip: 'More',
                  color: T.surface2,
                  icon: const FmdIcon('more', size: 20),
                  onSelected: (v) async {
                    if (v == 'follow') {
                      if (requireSignIn(context, ref)) {
                        await ref.read(exploreRepoProvider).follow(_creator['id'] as String);
                      }
                    } else if (v == 'message') {
                      if (!requireSignIn(context, ref)) return;
                      final chat = await ref.read(exploreRepoProvider).openChat(_creator['id'] as String);
                      if (context.mounted) context.push('/chat/$chat');
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'follow', child: Text(_creator['following'] == true ? 'Unfollow' : 'Follow')),
                    if (_creator['book'] != null) const PopupMenuItem(value: 'message', child: Text('Message')),
                  ],
                ),
              ],
            ),
          ),
          AspectRatio(
            aspectRatio: 4 / 5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  onDoubleTap: () => _liked ? null : _like(),
                  child: PageView(
                    onPageChanged: (i) => setState(() => _page = i),
                    children: [
                      for (final url in images)
                        Image(image: exploreImage(url), fit: BoxFit.cover, semanticLabel: 'Photo posted by $name'),
                    ],
                  ),
                ),
                if (p['label'] != null)
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
                      child: Text(
                        p['label'] as String,
                        style: const TextStyle(color: Color(0xFF1D4ED8), fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                if (images.length > 1)
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0x99000000),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${_page + 1} / ${images.length}',
                        style: const TextStyle(color: Colors.white, fontSize: 11.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: _liked ? 'Remove appreciation' : 'Appreciate',
                  onPressed: _like,
                  icon: FmdIcon('heart', size: 24, color: _liked ? T.error : T.fg),
                ),
                IconButton(
                  tooltip: 'Comments',
                  onPressed: () => showComments(context, _id),
                  icon: const FmdIcon('chat', size: 23),
                ),
                IconButton(
                  tooltip: 'Pass on',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: '$name on FMD: ${p['caption']}'));
                    toast(context, 'Copied. Paste it anywhere to pass it on.');
                  },
                  icon: const FmdIcon('forward', size: 23),
                ),
                TextButton.icon(
                  onPressed: () {
                    ref.read(aiDraftProvider.notifier).set('Tell me about ${strs(p['tags']).firstOrNull ?? 'this'}');
                    context.go('/assistant');
                  },
                  style: TextButton.styleFrom(backgroundColor: T.soft, foregroundColor: T.accent),
                  icon: const FmdIcon('spark', size: 14, color: T.accent),
                  label: const Text('Ask FMD AI', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
                const Spacer(),
                IconButton(
                  tooltip: _kept ? 'Remove from kept' : 'Keep',
                  onPressed: () => _toggle(() => ref.read(exploreRepoProvider).keep(_id), () => _kept = !_kept),
                  icon: FmdIcon(_kept ? 'keep' : 'tooth', size: 23, color: _kept ? T.accent : T.fg),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$_likes appreciation${_likes == 1 ? '' : 's'}', style: T.h3),
                const Gap(5),
                GestureDetector(
                  onTap: () => setState(() => _more = true),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$handle ',
                          style: T.body.copyWith(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(text: p['caption'] as String, style: T.body),
                      ],
                    ),
                    maxLines: _more ? null : 2,
                    overflow: _more ? TextOverflow.visible : TextOverflow.ellipsis,
                  ),
                ),
                const Gap(6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in strs(p['tags'])) Text('#$t', style: T.bodyMuted.copyWith(color: T.accent)),
                  ],
                ),
                if (comments > 0)
                  LinkText('View all $comments comments', style: T.bodyMuted, onTap: () => showComments(context, _id)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showComments(BuildContext context, String post) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _Comments(post),
);

class _Comments extends ConsumerStatefulWidget {
  const _Comments(this.post);
  final String post;
  @override
  ConsumerState<_Comments> createState() => _CommentsState();
}

class _CommentsState extends ConsumerState<_Comments> {
  final _c = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!requireSignIn(context, ref) || _c.text.trim().isEmpty) return;
    try {
      await ref.read(exploreRepoProvider).comment(widget.post, _c.text.trim());
      _c.clear();
      setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(commentsProvider(widget.post));
    return Padding(
      padding: EdgeInsets.fromLTRB(T.pad, 0, T.pad, 12 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Comments', style: T.cardTitle),
          const Gap(10),
          Flexible(
            child: list.when(
              loading: () => const SkeletonList(count: 2, height: 40),
              error: (e, _) => ErrorView(e),
              data: (all) => all.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text('No comments yet.', style: T.bodyMuted),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final c in all)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Monogram(c['name'] as String, size: 36),
                            title: Text(c['name'] as String, style: T.label),
                            subtitle: Text(c['text'] as String, style: T.body),
                          ),
                      ],
                    ),
            ),
          ),
          ErrorBox(_error),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _c,
                  maxLength: 500,
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(counterText: '', hintText: 'Add a comment'),
                ),
              ),
              const SizedBox(width: 8),
              RoundIconButton('send', label: 'Post comment', onTap: _send),
            ],
          ),
        ],
      ),
    );
  }
}

/// A profile's posts as a grid of square pictures (the website's grid); a tap opens the post.
class PostTiles extends StatelessWidget {
  const PostTiles(this.posts, {super.key});
  final List<J> posts;
  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: 3,
    mainAxisSpacing: 3,
    crossAxisSpacing: 3,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    children: [
      for (final p in posts)
        Semantics(
          button: true,
          label: 'Open post: ${p['caption']}',
          excludeSemantics: true,
          child: InkWell(
            onTap: () => showModalBottomSheet<void>(
              context: context,
              useRootNavigator: true,
              isScrollControlled: true,
              useSafeArea: true,
              showDragHandle: true,
              builder: (_) =>
                  SingleChildScrollView(padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 24), child: PostCard(p)),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image(image: exploreImage(strs(p['images']).first), fit: BoxFit.cover, excludeFromSemantics: true),
                if (strs(p['images']).length > 1)
                  const Positioned(top: 6, right: 6, child: FmdIcon('grid', size: 16, color: Colors.white)),
              ],
            ),
          ),
        ),
    ],
  );
}
