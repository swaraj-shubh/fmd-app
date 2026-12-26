// Phase 6: Explore, chats and FMD AI, in the app's own wording (docs/apis-phase6.md). On the real backend `UnionBackend`
// turns posts, likes, comments, saves and follows into the server's feed; moments, clips, chats and FMD AI have no
// backend yet and are answered on the phone. Not in production builds.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/json.dart';
import '../../../core/state.dart';

/// A photo in a post: one the server has ([id]), or a new one on the phone ([path]).
typedef PostPhoto = ({String? id, String? path, String alt});

typedef FeedQuery = ({String tab, String q});

final feedProvider = FutureProvider.autoDispose.family<J, FeedQuery>((ref, f) {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return ref.read(apiProvider).get<J>('/explore/feed', query: {'tab': f.tab, 'q': f.q});
});

Future<List<J>> _list(Ref ref, String path) async => objs(await ref.read(apiProvider).get<List<dynamic>>(path));

final momentsProvider = FutureProvider.autoDispose<List<J>>((ref) => _list(ref, '/explore/moments'));
final topicsProvider = FutureProvider.autoDispose<List<J>>((ref) => _list(ref, '/explore/topics'));

/// Reels: everyone's (`by` empty), or one dentist's (their id or FMD id).
final clipsProvider = FutureProvider.autoDispose.family<List<J>, String>((ref, by) async {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return objs(await ref.read(apiProvider).get<List<dynamic>>('/explore/clips', query: {'by': by}));
});
final commentsProvider = FutureProvider.autoDispose.family<List<J>, String>(
  (ref, id) => _list(ref, '/explore/posts/$id/comments'),
);
final chatsProvider = FutureProvider.autoDispose<List<J>>((ref) {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return _list(ref, '/me/chats');
});
final chatProvider = FutureProvider.autoDispose.family<J, String>(
  (ref, id) => ref.read(apiProvider).get<J>('/me/chats/$id'),
);

/// A dentist's (or account's) posts, for their profile.
final postsByProvider = FutureProvider.autoDispose.family<List<J>, String>((ref, by) async {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return objs((await ref.read(apiProvider).get<J>('/explore/feed', query: {'by': by}))['posts']);
});

/// Your own posts, or the ones you saved (the Me tab).
final myPostsProvider = FutureProvider.autoDispose.family<List<J>, String>((ref, tab) async {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return objs((await ref.read(apiProvider).get<J>('/explore/feed', query: {'tab': tab}))['posts']);
});

/// Posts someone wants you (or your clinic) on: `{post, as: {id, name}, by}`.
final collabInvitesProvider = FutureProvider.autoDispose<List<J>>((ref) {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return _list(ref, '/explore/invites');
});

/// A creator's counts and whether you follow them (the id is the creator's or the dentist's FMD id).
final creatorProvider = FutureProvider.autoDispose.family<J, String>((ref, id) {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return ref.read(apiProvider).get<J>('/explore/creators/$id');
});

/// Dentists and clinics you follow.
final followingProvider = FutureProvider.autoDispose<List<J>>((ref) {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return _list(ref, '/me/following');
});

final savedDentistsProvider = FutureProvider.autoDispose<List<J>>((ref) {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return _list(ref, '/me/saved-dentists');
});

final exploreRepoProvider = Provider((ref) => ExploreRepository(ref));

class ExploreRepository {
  ExploreRepository(this._ref);
  final Ref _ref;

  Future<void> _post(String path, [Object? body]) => _ref.read(apiProvider).post<dynamic>(path, body);

  /// [on]: liked (or kept) from now on; the server is told which, so a double tap can't turn into the opposite.
  Future<void> like(String post, bool on) => _post('/explore/posts/$post/like', {'on': on});
  Future<void> keep(String post, bool on) async {
    await _post('/explore/posts/$post/keep', {'on': on});
    _ref.invalidate(myPostsProvider); // the Me tab stays open behind this one
  }

  Future<void> likeClip(String clip) => _post('/explore/clips/$clip/like');
  Future<void> seen(String creator) => _post('/explore/moments/$creator/seen');

  Future<void> follow(String creator) async {
    await _post('/explore/creators/$creator/follow');
    _ref
      ..invalidate(feedProvider)
      ..invalidate(followingProvider)
      ..invalidate(creatorProvider);
  }

  /// Your cover picture (a data URL), or null to remove it.
  Future<void> setCover(String? dataUrl) async {
    await _ref.read(apiProvider).patch<dynamic>('/me/cover', {'image': dataUrl});
    await _ref.read(sessionProvider.notifier).reload();
  }

  Future<void> saveDentist(String publicId) async {
    await _post('/me/saved-dentists/$publicId');
    _ref.invalidate(savedDentistsProvider);
  }

  /// [parent]: the comment this answers. [as]: the post's author, when that is you.
  Future<void> comment(String post, String text, {String? parent, String? as}) async {
    await _post('/explore/posts/$post/comments', {'text': text, 'parent': ?parent, 'as': ?as});
    _ref.invalidate(commentsProvider(post));
  }

  /// [what]: `like`, or as the post's author `pinned` or `hidden`.
  Future<void> markComment(String post, String comment, String what, bool on) async {
    await _post('/explore/comments/$comment/$what', {'on': on});
    _ref.invalidate(commentsProvider(post));
  }

  Future<void> deleteComment(String post, String comment) async {
    await _ref.read(apiProvider).delete<dynamic>('/explore/comments/$comment');
    _ref.invalidate(commentsProvider(post));
  }

  /// For good: the server erases the photos and the text.
  Future<void> deletePost(String post) async {
    await _ref.read(apiProvider).delete<dynamic>('/explore/posts/$post');
    _postsChanged();
  }

  /// Put [post] on the profile of [as] (you or your clinic) with a [note], or take it off again.
  Future<void> repost(String post, String as, bool on, [String note = '']) async {
    await _post('/explore/posts/$post/repost', {'as': as, 'on': on, 'note': note});
    _postsChanged();
  }

  /// [answer]: `accept` or `decline` an invite, or `leave` later.
  Future<void> collab(String post, String as, String answer) async {
    await _post('/explore/posts/$post/collab', {'as': as, 'answer': answer});
    _ref.invalidate(collabInvitesProvider);
    _postsChanged();
  }

  void _postsChanged() => _ref
    ..invalidate(feedProvider)
    ..invalidate(myPostsProvider)
    ..invalidate(postsByProvider)
    ..invalidate(creatorProvider);

  Future<List<J>> reportReasons() async =>
      objs(await _ref.read(apiProvider).get<List<dynamic>>('/explore/report-reasons'));

  /// [what]: `{'post_id': …}` or `{'comment_id': …}`.
  Future<void> report(J what, String reason, String note) =>
      _post('/explore/reports', {...what, 'reason': reason, 'message': note});

  /// Who you can post as: `{id, name, ok, why}`, [why] when not.
  Future<List<J>> actors() async => objs(await _ref.read(apiProvider).get<List<dynamic>>('/explore/actors'));

  /// What would stop this wording (`level: block`) or send it to FMD first (`warn`), with a `message` each.
  Future<List<J>> check(String text) async =>
      objs(await _ref.read(apiProvider).post<List<dynamic>>('/explore/check', {'text': text}));

  /// A new post, or changes to [post]. True when it is live; false when FMD reviews it first.
  /// [collaborators]: the @names to invite, all of them; null leaves them as they are.
  Future<bool> savePost({
    String? post,
    String? actor,
    required String caption,
    required List<PostPhoto> photos,
    Iterable<String>? collaborators,
  }) async {
    final files = [for (final p in photos) ?p.path];
    final r = await _ref
        .read(apiProvider)
        .post<J>(
          '/explore/posts${post == null ? '' : '/$post'}',
          FormData()
            ..fields.addAll([
              MapEntry('caption', caption),
              if (actor != null) MapEntry('as', actor),
              if (collaborators != null) MapEntry('with', collaborators.join(',')),
              MapEntry(
                'photos',
                jsonEncode([
                  for (final p in photos)
                    {'id': ?p.id, if (p.path != null) 'file': files.indexOf(p.path!), 'alt': p.alt.trim()},
                ]),
              ),
            ])
            ..files.addAll([for (final f in files) MapEntry('file', MultipartFile.fromFileSync(f))]),
        );
    _postsChanged();
    return r['status'] == 'published';
  }

  Future<String> openChat(String creator) async =>
      (await _ref.read(apiProvider).post<J>('/me/chats', {'creator_id': creator}))['id'] as String;

  Future<void> send(String chat, String text) async {
    await _post('/me/chats/$chat/messages', {'text': text});
    _ref
      ..invalidate(chatProvider(chat))
      ..invalidate(chatsProvider);
  }

  /// POST /assistant/messages → {conversation_id, title, stored, user, reply}. Nothing is kept unless "Save my chats" is on.
  Future<J> ask(
    String text,
    String? conversation, {
    String language = 'en',
    List<Map<String, dynamic>> attachments = const [],
  }) => _ref.read(apiProvider).post<J>('/assistant/messages', {
    'text': text,
    'conversation_id': conversation,
    'language': language,
    if (attachments.isNotEmpty) 'attachments': attachments,
  });
}

/// A question handed to FMD AI from elsewhere ("Ask FMD AI" on a post).
final aiDraftProvider = NotifierProvider<AiDraft, String?>(AiDraft.new);

class AiDraft extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? text) => state = text;
}
