import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/config.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/format.dart';
import '../../../core/models/json.dart';
import '../../../core/state.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/report_sheet.dart';
import '../../../core/widgets/ui.dart';
import '../data/explore_repository.dart';
import 'composer.dart';
import 'together.dart';

/// A picture on the server, or the demo's `asset:` and `data:` URLs.
ImageProvider exploreImage(String url) => url.startsWith('asset:')
    ? AssetImage(url.substring(6))
    : url.startsWith('data:')
    ? MemoryImage(base64Decode(url.substring(url.indexOf(',') + 1)))
    : CachedNetworkImageProvider(Config.absolute(url));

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

/// A dentist's or clinic's face: their profile photo when there is one, otherwise their initials.
class CreatorAvatar extends StatelessWidget {
  const CreatorAvatar(this.creator, {super.key, this.size = 44, this.ring = false});
  final J creator;
  final double size;
  final bool ring;
  @override
  Widget build(BuildContext context) {
    final photo = creator['photo'] as String?;
    if (photo == null) return Monogram(creator['name'] as String, size: size, ring: ring);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .32),
          border: ring ? Border.all(color: T.accent, width: 2) : null,
          image: DecorationImage(image: exploreImage(photo), fit: BoxFit.cover, alignment: Alignment.topCenter),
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

/// Report a post or a comment ([what], as [ExploreRepository.report] takes it) to FMD.
Future<void> _report(BuildContext context, WidgetRef ref, String title, J what) async {
  if (!requireSignIn(context, ref)) return;
  final repo = ref.read(exploreRepoProvider);
  final reasons = await repo.reportReasons();
  if (!context.mounted) return;
  await showReportSheet(
    context,
    title: title,
    reasons: [
      for (final r in reasons) (code: r['code'] as String, label: r['label'] as String, hint: r['hint'] as String),
    ],
    onSend: (reason, note) => repo.report(what, reason, note),
    thanks: 'FMD will look at it. Who reported it stays private.',
  );
}

/// One post, laid out as the website's: header with Book, pictures, actions, appreciations, caption, tags.
class PostCard extends ConsumerStatefulWidget {
  const PostCard(this.post, {super.key, this.onChanged});
  final J post;

  /// After an edit or a deletion: [post] is out of date.
  final VoidCallback? onChanged;
  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard> {
  late bool _liked = widget.post['liked'] == true;
  late bool _kept = widget.post['kept'] == true;
  late int _likes = widget.post['likes'] as int;
  late int _comments = widget.post['comment_count'] as int;
  int _page = 0;
  int _burst = 0;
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

  void _openProfile() {
    final book = _creator['book'] as String?;
    if (book != null) context.push('/dentists/$book');
  }

  /// The sheet's list also keeps the count here right, as comments come and go in it.
  Future<void> _openComments() async {
    final sub = ref.listenManual(commentsProvider(_id), (_, list) {
      if (!mounted || !list.hasValue) return;
      setState(() => _comments = list.requireValue.where((c) => c['text'] != null).length);
    });
    await showComments(context, widget.post);
    sub.close();
  }

  Future<void> _menu(String choice) async {
    final repo = ref.read(exploreRepoProvider);
    if (!requireSignIn(context, ref)) return;
    try {
      switch (choice) {
        case 'report':
          await _report(context, ref, 'Report this post', {'post_id': _id});
        case 'follow':
          await repo.follow(_creator['id'] as String);
        case 'message':
          final chat = await repo.openChat(_creator['id'] as String);
          if (mounted) context.push('/chat/$chat');
        case 'edit':
          if (await editPost(context, widget.post)) widget.onChanged?.call();
        case 'repost':
          if (await showRepost(context, widget.post)) widget.onChanged?.call();
        case 'leave':
          final ok = await confirm(
            context,
            title: 'Leave this post?',
            body: 'It comes off your profile and your name comes off it. This can\'t be undone.',
            ok: 'Leave',
            danger: true,
          );
          if (!ok) return;
          await repo.collab(_id, widget.post['collab'] as String, 'leave');
          if (!mounted) return;
          toast(context, 'You left the post.');
          widget.onChanged?.call();
        case 'delete':
          final ok = await confirm(
            context,
            title: 'Delete this post?',
            body: 'Its photos, likes and comments go too. This can\'t be undone.',
            ok: 'Delete',
            danger: true,
          );
          if (!ok) return;
          await repo.deletePost(_id);
          if (!mounted) return;
          toast(context, 'Post deleted.');
          widget.onChanged?.call();
      }
    } catch (e) {
      if (mounted) toast(context, ApiError.from(e).message);
    }
  }

  void _like() => _toggle(() => ref.read(exploreRepoProvider).like(_id, _liked), () {
    _liked = !_liked;
    _likes += _liked ? 1 : -1;
  });

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    final images = strs(p['images']);
    final name = _creator['name'] as String;
    final handle = _creator['handle'] as String;
    final mine = p['mine'] == true;
    final status = p['status'] ?? 'published';
    final photos = objs(p['photos']);
    final partners = strs(p['with']);
    final repostAs = objs(p['repost_as']);
    final reposts = p['reposts'] as int? ?? 0;
    final repost = [
      if (repostAs.isNotEmpty)
        PopupMenuItem(value: 'repost', child: Text(repostAs.every((a) => a['on'] == true) ? 'Undo repost' : 'Repost')),
    ];
    String about(int i) {
      final alt = '${photos.elementAtOrNull(i)?['alt'] ?? ''}';
      return alt.isEmpty ? 'Photo posted by $name' : alt;
    }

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
          if (p['reposted_by'] != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FmdIcon('refresh', size: 14, color: T.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      ['Reposted by ${p['reposted_by']}', ?p['repost_note']].join(' · '),
                      style: T.small,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            child: Row(
              children: [
                GestureDetector(onTap: _openProfile, child: CreatorAvatar(_creator)),
                const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    onTap: _openProfile,
                    behavior: HitTestBehavior.opaque,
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
                            Text(' · ${fmtAgoShort(DateTime.parse(p['at'] as String))}', style: T.small),
                          ],
                        ),
                        Text(
                          '${_creator['line']} · ${fmtAgoShort(DateTime.parse(p['at'] as String))}',
                          style: T.small,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (partners.isNotEmpty)
                          Text(
                            'With ${partners.join(', ')}',
                            style: T.small,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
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
                  onSelected: _menu,
                  itemBuilder: (_) => mine
                      ? [
                          ...repost,
                          if (status != 'hidden' && status != 'removed')
                            PopupMenuItem(
                              value: 'edit',
                              child: Text(status == 'rejected' ? 'Edit and send again' : 'Edit post'),
                            ),
                          const PopupMenuItem(value: 'delete', child: Text('Delete post')),
                        ]
                      : [
                          ...repost,
                          if (p['collab'] != null) const PopupMenuItem(value: 'leave', child: Text('Leave this post')),
                          PopupMenuItem(
                            value: 'follow',
                            child: Text(_creator['following'] == true ? 'Unfollow' : 'Follow'),
                          ),
                          if (_creator['book'] != null && _creator['chat'] != false)
                            const PopupMenuItem(value: 'message', child: Text('Message')),
                          const PopupMenuItem(value: 'report', child: Text('Report')),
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
                  onDoubleTap: () {
                    HapticFeedback.lightImpact();
                    if (!requireSignIn(context, ref)) return;
                    setState(() => _burst++);
                    if (!_liked) _like();
                  },
                  child: PageView(
                    onPageChanged: (i) => setState(() => _page = i),
                    children: [
                      for (final (i, url) in images.indexed)
                        Image(image: exploreImage(url), fit: BoxFit.cover, semanticLabel: about(i)),
                    ],
                  ),
                ),
                HeartBurst(_burst),
                if (images.length > 1)
                  Positioned(
                    bottom: 12,
                    left: 0,
                    right: 0,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < images.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 260),
                            curve: fmdEase,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == _page ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: i == _page ? Colors.white : Colors.white54,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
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
          if (p['reason'] != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Notice("FMD's note: ${p['reason']}", color: T.warning),
            ),
          if (status == 'published')
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: _liked ? 'Remove appreciation' : 'Appreciate',
                    onPressed: _like,
                    icon: Pop(
                      on: _liked,
                      child: FmdIcon('heart', size: 24, color: _liked ? T.error : T.fg),
                    ),
                  ),
                  IconButton(tooltip: 'Comments', onPressed: _openComments, icon: const FmdIcon('chat', size: 23)),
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
                    onPressed: () =>
                        _toggle(() => ref.read(exploreRepoProvider).keep(_id, _kept), () => _kept = !_kept),
                    icon: Pop(
                      on: _kept,
                      child: FmdIcon(_kept ? 'keep' : 'tooth', size: 23, color: _kept ? T.accent : T.fg),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(14, status == 'published' ? 0 : 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (status == 'published')
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, .4), end: Offset.zero).animate(a),
                        child: c,
                      ),
                    ),
                    layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                    child: Text(
                      [
                        '$_likes appreciation${_likes == 1 ? '' : 's'}',
                        if (reposts > 0) '$reposts repost${reposts == 1 ? '' : 's'}',
                      ].join(' · '),
                      key: ValueKey(_likes),
                      style: T.h3,
                    ),
                  ),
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
                if (_comments > 0)
                  LinkText(
                    _comments == 1 ? 'View 1 comment' : 'View all $_comments comments',
                    style: T.bodyMuted,
                    onTap: _openComments,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showComments(BuildContext context, J post) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _Comments(post),
);

class _Comments extends ConsumerStatefulWidget {
  const _Comments(this.post);
  final J post;
  @override
  ConsumerState<_Comments> createState() => _CommentsState();
}

class _CommentsState extends ConsumerState<_Comments> {
  final _c = TextEditingController();
  late final _id = widget.post['id'] as String;
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  J? _answering; // the comment being replied to

  Future<void> _try(Future<void> Function(ExploreRepository repo) f) async {
    try {
      await f(ref.read(exploreRepoProvider));
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  Future<void> _send() async {
    if (!requireSignIn(context, ref) || _c.text.trim().isEmpty) return;
    await _try((repo) async {
      await repo.comment(
        _id,
        _c.text.trim(),
        parent: _answering?['id'] as String?,
        as: (widget.post['author'] ?? widget.post['collab']) as String?,
      );
      if (!mounted) return;
      _c.clear();
      _answering = null;
    });
  }

  Future<void> _menu(String choice, J comment) {
    final id = comment['id'] as String;
    return _try((repo) async {
      switch (choice) {
        case 'report':
          await _report(context, ref, 'Report this comment', {'comment_id': id});
        case 'delete':
          if (await confirm(context, title: 'Delete your comment?', ok: 'Delete', danger: true)) {
            await repo.deleteComment(_id, id);
          }
        case 'pinned' || 'hidden':
          await repo.markComment(_id, id, choice, comment[choice] != true);
      }
    });
  }

  Widget _comment(J c, {required bool open}) {
    final deleted = c['text'] == null, liked = c['liked'] == true, likes = c['likes'] as int? ?? 0;
    final name = c['name'] as String;
    if (deleted) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text('Comment deleted', style: T.bodyMuted),
      );
    }
    return Padding(
      key: ValueKey(c['id']),
      padding: EdgeInsets.only(left: c['reply'] == true ? 46 : 0, top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Monogram(name, size: c['reply'] == true ? 28 : 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(name, style: T.label),
                    if (c['by_author'] == true) const Pill('Author'),
                    if (c['pinned'] == true) const Pill('Pinned', color: T.ok),
                    if (c['hidden'] == true) const Pill('Hidden from others', color: T.warning),
                  ],
                ),
                Text(c['text'] as String, style: T.body),
                Row(
                  children: [
                    IconButton(
                      padding: EdgeInsets.zero,
                      alignment: Alignment.centerLeft, // under the words
                      tooltip: liked ? 'Unlike this comment' : 'Like this comment',
                      onPressed: c['hidden'] == true
                          ? null
                          : () {
                              if (!requireSignIn(context, ref)) return;
                              _try((repo) => repo.markComment(_id, c['id'] as String, 'like', !liked));
                            },
                      icon: FmdIcon('heart', size: 16, color: liked ? T.error : T.muted),
                    ),
                    if (likes > 0) Text('$likes', style: T.small),
                    if (open)
                      TextButton(
                        onPressed: () => setState(() => _answering = c),
                        child: Text('Reply', style: T.small),
                      ),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'More about this comment',
            color: T.surface2,
            icon: const FmdIcon('more', size: 18, color: T.muted),
            onSelected: (v) => _menu(v, c),
            itemBuilder: (_) => [
              if (c['moderate'] == true && c['reply'] != true && c['hidden'] != true)
                PopupMenuItem(value: 'pinned', child: Text(c['pinned'] == true ? 'Unpin' : 'Pin to the top')),
              if (c['moderate'] == true && c['mine'] != true)
                PopupMenuItem(value: 'hidden', child: Text(c['hidden'] == true ? 'Show again' : 'Hide from others')),
              c['mine'] == true
                  ? const PopupMenuItem(value: 'delete', child: Text('Delete'))
                  : const PopupMenuItem(value: 'report', child: Text('Report')),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(commentsProvider(_id));
    final closed = widget.post['comment_block'] as String?;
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
                  : ListView(shrinkWrap: true, children: [for (final c in all) _comment(c, open: closed == null)]),
            ),
          ),
          ErrorBox(_error),
          if (_answering != null)
            Row(
              children: [
                Expanded(child: Text('Replying to ${_answering!['name']}', style: T.small)),
                IconButton(
                  tooltip: 'Stop replying',
                  onPressed: () => setState(() => _answering = null),
                  icon: const FmdIcon('x', size: 16, color: T.muted),
                ),
              ],
            ),
          if (closed != null)
            Container(
              width: double.infinity, // the sheet is as wide as what's in it
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(closed, style: T.bodyMuted),
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _c,
                    maxLength: 500,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: _answering == null ? 'Add a comment' : 'Write a reply',
                    ),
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
      for (final (i, p) in posts.indexed)
        Reveal(
          index: i % 6,
          scale: 0.9,
          dy: 14,
          child: Semantics(
            button: true,
            label: [
              'Open post: ${p['caption']}',
              if ((p['status'] ?? 'published') != 'published') p['label'],
              if (p['reposted_by'] != null) 'Reposted by ${p['reposted_by']}',
            ].join('. '),
            excludeSemantics: true,
            child: InkWell(
              onTap: () => showModalBottomSheet<void>(
                context: context,
                useRootNavigator: true,
                isScrollControlled: true,
                useSafeArea: true,
                showDragHandle: true,
                builder: (sheet) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 24),
                  child: PostCard(p, onChanged: () => Navigator.pop(sheet)),
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image(image: exploreImage(strs(p['images']).first), fit: BoxFit.cover, excludeFromSemantics: true),
                  if ((p['status'] ?? 'published') != 'published')
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        color: const Color(0xCC000000),
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                        child: Text(
                          p['label'] as String,
                          textAlign: TextAlign.center,
                          style: T.small.copyWith(color: T.warning, fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  if (p['reposted_by'] != null)
                    const Positioned(top: 6, left: 6, child: FmdIcon('refresh', size: 16, color: Colors.white)),
                  if (strs(p['images']).length > 1)
                    const Positioned(top: 6, right: 6, child: FmdIcon('grid', size: 16, color: Colors.white)),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

/// A profile's reels as a grid of posters with the like count; a tap opens them full screen.
class ReelTiles extends StatelessWidget {
  const ReelTiles(this.clips, {super.key, required this.onOpen});
  final List<J> clips;
  final ValueChanged<int> onOpen;
  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: 3,
    mainAxisSpacing: 3,
    crossAxisSpacing: 3,
    childAspectRatio: 9 / 14,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    children: [
      for (final (i, c) in clips.indexed)
        Reveal(
          index: i % 6,
          scale: 0.9,
          dy: 14,
          child: Semantics(
            button: true,
            label: 'Play reel: ${c['title']}',
            excludeSemantics: true,
            child: PressScale(
              child: GestureDetector(
                onTap: () => onOpen(i),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image(image: exploreImage(c['poster'] as String), fit: BoxFit.cover, excludeFromSemantics: true),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.center,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0xB3000000)],
                        ),
                      ),
                    ),
                    const Positioned(top: 6, right: 6, child: FmdIcon('videos', size: 16, color: Colors.white)),
                    Positioned(
                      left: 6,
                      bottom: 6,
                      right: 6,
                      child: Row(
                        children: [
                          const FmdIcon('play', size: 12, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            '${c['likes']}',
                            style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
