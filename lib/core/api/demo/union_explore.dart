part of 'demo_backend.dart';

/// Explore on the server's feed (`/public/feed`, `/content/*`): posts, likes, saves, comments, follows and posting are
/// real. Moments and clips have no backend, and the sample dentists behind them aren't on the server, so those stay on
/// the phone; so does everything here while the server's feed is off (`CONTENT_ENABLED`, a 404).
extension UnionExplore on UnionBackend {
  /// The answer from the server, or null for what the phone answers.
  Future<ResponseBody?> _explore(RequestOptions o, String m, List<String> seg, Map<String, String> q, J b) async {
    switch ((m, seg)) {
      case ('GET', ['explore', 'feed']) when !_isPhoneCreator(q['by']):
        return _orPhone(() async => _json(await _feed(o, q)));
      case ('GET', ['explore', 'topics']):
        return _orPhone(
          () async => _json([
            for (final MapEntry(:key, :value) in (await _topics(o)).entries)
              {'title': value, 'line': _topicLines[key] ?? '', 'tag': _tagOf(key)},
          ]),
        );
      case ('GET', ['explore', 'creators', final id]) when !_isPhoneCreator(id):
        return _orPhone(() async {
          final a = await _feedProfile(o, id);
          if (a == null) return _json({'id': id, 'following': false, 'posts': 0, 'followers': 0});
          return _json({
            ..._creatorOf(a, a['following'] == true),
            'posts': a['post_count'],
            'followers': a['followers_count'],
          });
        });
      case ('POST', ['explore', 'creators', final id, 'follow']) when !_isPhoneCreator(id):
        return _orPhone(() async {
          final a = await _feedProfile(o, id);
          if (a == null) _notFound('You can follow them once their profile is public.');
          await _call(o, a['following'] == true ? 'DELETE' : 'PUT', '/content/actors/${a['handle']}/follow');
          return _json(null, 204);
        });
      case ('GET', ['me', 'following']):
        return _orPhone(
          () async => _json([
            for (final a in objs(await _call(o, 'GET', '/content/me/following'))) _creatorOf(a, true),
            for (final c in objs(await _phoneJson(o, seg)))
              if (_isPhoneCreator(c['id'] as String)) c,
          ]),
        );
      case ('POST', ['explore', 'posts']):
        return _orPhone(() async => _json(await _savePost(o, null), 201));
      case ('POST', ['explore', 'posts', final id]) when UnionBackend._uuid.hasMatch(id):
        return _json(await _savePost(o, id));
      case ('GET', ['explore', 'actors']):
        return _orPhone(
          () async => _json([
            for (final a in objs(await _call(o, 'GET', '/content/me/actors')))
              {'id': a['id'], 'name': a['name'], 'ok': a['can_publish'], 'why': a['blocked_reason']},
          ]),
        );
      case ('POST', ['explore', 'check']):
        return _orPhone(() async => _json(await _call(o, 'POST', '/content/check', body: b)));
      case ('GET', ['explore', 'posts', final id, 'comments']) when UnionBackend._uuid.hasMatch(id):
        return _json(await _comments(o, id));
      case ('POST', ['explore', 'posts', final id, 'comments']) when UnionBackend._uuid.hasMatch(id):
        // On your own post you answer as its author (the dentist or the clinic), if you may publish for them.
        final as = b['as'] == null
            ? null
            : objs(await _call(o, 'GET', '/content/me/actors'))
                  .where((a) => a['id'] == b['as'] && a['can_publish'] == true)
                  .firstOrNull;
        await _call(
          o,
          'POST',
          '/content/posts/$id/comments',
          body: {'body': b['text'], 'parent_id': ?b['parent'], 'as_actor': ?as?['id']},
        );
        return _json({'ok': true}, 201);
      case ('POST', ['explore', 'comments', final id, final what && ('like' || 'pinned' || 'hidden')])
          when UnionBackend._uuid.hasMatch(id):
        await _call(o, b['on'] == true ? 'PUT' : 'DELETE', '/content/comments/$id/$what');
        return _json(null, 204);
      case ('POST', ['explore', 'posts', final id, final what && ('like' || 'keep')])
          when UnionBackend._uuid.hasMatch(id):
        await _call(o, b['on'] == true ? 'PUT' : 'DELETE', '/content/posts/$id/${what == 'like' ? 'like' : 'save'}');
        return _json(null, 204);
      case ('DELETE', ['explore', final what && ('posts' || 'comments'), final id])
          when UnionBackend._uuid.hasMatch(id):
        await _call(o, 'DELETE', '/content/$what/$id');
        return _json(null, 204);
      case ('GET', ['explore', 'report-reasons']):
        return _orPhone(() async => _json(await _call(o, 'GET', '/public/content/report-reasons')));
      case ('POST', ['explore', 'reports']) when UnionBackend._uuid.hasMatch('${b['post_id'] ?? b['comment_id']}'):
        await _call(o, 'POST', '/content/reports', body: b);
        return _json(null, 204);
    }
    return null;
  }

  /// [f], or null (the phone answers) when the server's feed is switched off.
  Future<ResponseBody?> _orPhone(Future<ResponseBody> Function() f) async {
    try {
      return await f();
    } on _Answered catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// A sample creator (`c-kids`) or a sample dentist's FMD id. Real ones are an FMD id or a clinic's UUID.
  static bool _isPhoneCreator(String? id) =>
      id != null &&
      id.isNotEmpty &&
      (UnionBackend.isSample(id) || !(id.startsWith('FMD-D-') || UnionBackend._uuid.hasMatch(id)));

  Future<J?> _feedProfile(RequestOptions o, String id) async =>
      await _call(o, 'GET', '/public/${id.startsWith('FMD-D-') ? 'dentists' : 'clinics'}/$id/feed-profile') as J?;

  /// Code → label.
  Future<J> _topics(RequestOptions o) async => _topicLabels ??= {
    for (final t in objs(await _call(o, 'GET', '/public/content/topics'))) t['code'] as String: t['label'],
  };

  static String _tagOf(String code) => code.replaceAll('_', '');

  static const _topicLines = {
    'daily_care': 'Habits that keep teeth for life',
    'kids': 'First visits, milk teeth and habits',
    'braces': 'Straightening teeth, at any age',
    'gums': 'Bleeding, swollen or receding gums',
    'root_canal': 'Saving a tooth that is badly decayed or infected',
    'implants': 'Replacing missing teeth',
    'wisdom_teeth': 'When they hurt, and what helps',
    'whitening': 'What works, what is safe',
    'oral_cancer': 'Early signs, and quitting tobacco',
    'emergencies': 'What to do before you reach a dentist',
    'pregnancy': 'Looking after your teeth while expecting',
    'diet': 'What you eat and drink, and your teeth',
    'myths': 'Common beliefs, checked',
    'clinic_news': 'What happens behind the scenes',
    'for_dentists': 'For the profession',
  };

  J _creatorOf(J card, bool following) {
    final id = (card['profile_link'] as String).split('/').last;
    return {
      'id': id,
      'handle': card['handle'],
      'name': card['name'],
      'line': card['subtitle'],
      'book': card['kind'] == 'dentist' ? id : null,
      'photo': card['avatar_url'],
      'following': following,
      'chat': false, // chats have no backend: a real person would never get the message
    };
  }

  /// Every item of a paged list.
  // ponytail: the first 5 pages (100 posts), as the screens have no "load more"; add paging to them when it grows.
  Future<List<J>> _pages(RequestOptions o, String path, [J query = const {}]) async {
    final all = <J>[];
    String? cursor;
    for (var i = 0; i < 5; i++) {
      final page = await _call(o, 'GET', path, query: {...query, 'cursor': ?cursor}) as J;
      all.addAll(objs(page['items']));
      cursor = page['next_cursor'] as String?;
      if (cursor == null) break;
    }
    return all;
  }

  Future<J> _feed(RequestOptions o, Map<String, String> q) async {
    final signedIn = demo._cookie(o, 'fmd_access') != null;
    final topics = await _topics(o);
    final text = (q['q'] ?? '').trim().toLowerCase().replaceAll('#', '');
    final topic = topics.keys.where((c) => _tagOf(c) == text).firstOrNull;
    final by = q['by'] ?? '';
    var posts = <J>[];
    if (by.isNotEmpty) {
      final a = await _feedProfile(o, by);
      if (a != null) posts = await _postsAt(o, '/public/actors/${a['handle']}/posts');
    } else if (q['tab'] == 'mine') {
      posts = await _myPosts(o);
    } else {
      posts = await switch (q['tab']) {
        'saved' => _postsAt(o, '/content/me/saved'),
        'following' => _postsAt(o, '/public/feed', {'tab': 'following'}),
        _ => _postsAt(o, '/public/feed', {'tab': 'foryou', 'topic': ?topic}),
      };
    }
    if (text.isNotEmpty && topic == null) {
      // The server finds a hashtag in every post; words and names are looked up in what was read.
      final tagged = RegExp(r'^\S{1,40}$').hasMatch(text)
          ? await _postsAt(o, '/public/feed', {'tab': 'foryou', 'tag': text})
          : const <J>[];
      posts = {
        for (final p in tagged) p['id']: p,
        for (final p in posts)
          if ('${p['caption']} ${(p['author'] as J)['name']}'.toLowerCase().contains(text) ||
              strs(p['hashtags']).any((t) => t.contains(text)))
            p['id']: p,
      }.values.toList();
    }
    final following = !signedIn || posts.isEmpty
        ? const <Object?>{}
        : {for (final a in objs(await _call(o, 'GET', '/content/me/following'))) a['id']};
    return {
      'posts': [
        for (final p in posts) _postOf(p, topics, following.contains((p['author'] as J)['id']), signedIn: signedIn),
      ],
      'can_post': ((await _me(o))?['dentist_profile'] as J?)?['verification_status'] == 'verified',
    };
  }

  /// The posts of a feed, once each: one that was posted and reposted can come back on a later page.
  Future<List<J>> _postsAt(RequestOptions o, String path, [J query = const {}]) async {
    final posts = <Object?, J>{};
    for (final i in await _pages(o, path, query)) {
      final p = i['post'] as J;
      posts.putIfAbsent(
        p['id'],
        () => {...p, 'reposted_by': (i['reposted_by'] as J?)?['name'], 'repost_note': i['repost_note']},
      );
    }
    return posts.values.toList();
  }

  /// Your posts and your clinics', newest first, with those FMD is reviewing or has refused. Only the live ones'
  /// pictures are public, so the others' come along as data.
  Future<List<J>> _myPosts(RequestOptions o) async {
    final actors = objs(await _call(o, 'GET', '/content/me/actors'));
    final all = await Future.wait([
      for (final a in actors) _call(o, 'GET', '/content/posts', query: {'as_actor': a['id']}).then(objs),
    ]);
    String when(J p) => '${p['published_at'] ?? p['submitted_at']}';
    final posts = all.expand((l) => l).where((p) => p['status'] != 'draft' && objs(p['media']).isNotEmpty).toList()
      ..sort((a, b) => when(b).compareTo(when(a)));
    return [
      for (final p in posts)
        if (p['status'] == 'published')
          p
        else
          {
            ...p,
            'media': [
              for (final x in objs(p['media'])) {...x, 'url': await _inline(o, x['id'] as String)},
            ],
          },
    ];
  }

  Future<String> _inline(RequestOptions o, String media) async {
    final r = await _send(o, 'GET', '/public/media/$media/small');
    final bytes = [await for (final c in r.stream) ...c];
    return 'data:image/webp;base64,${base64Encode(bytes)}';
  }

  static final _endTags = RegExp(r'(\s*#\w+)+\s*$', unicode: true);

  static const _statusLabels = {
    'in_review': 'Waiting for FMD review',
    'rejected': 'Not published',
    'hidden': 'Taken down by FMD',
    'removed': 'Taken down by FMD',
  };

  J _postOf(J p, J topics, bool following, {required bool signedIn}) {
    final codes = strs(p['topics']);
    final tags = strs(p['hashtags']);
    final viewer = p['viewer'] as J;
    return {
      'id': p['id'],
      'creator': _creatorOf(p['author'] as J, following),
      'images': [for (final x in objs(p['media'])) x['url']],
      'photos': [
        for (final x in objs(p['media'])) {'id': x['id'], 'alt': x['alt_text']},
      ],
      'label': _statusLabels[p['status']] ?? topics[codes.firstOrNull],
      'caption': (p['caption'] as String).replaceFirst(_endTags, ''), // the tags have a line of their own
      'tags': tags.isNotEmpty ? tags : codes.map(_tagOf).toList(),
      'at': p['published_at'] ?? p['submitted_at'],
      'likes': p['like_count'],
      'liked': viewer['liked'],
      'kept': viewer['saved'],
      'comment_count': p['comment_count'],
      'mine': viewer['can_manage'] == true,
      if (viewer['can_manage'] == true) ...{
        'status': p['status'],
        'text': p['caption'],
        'author': (p['author'] as J)['id'],
        'reason': ?p['moderation_reason'],
      },
      // Why comments are closed. Signed out it is only "Sign in to comment.": the box asks for that itself.
      if (signedIn && viewer['can_comment'] == false) 'comment_block': viewer['comment_block'],
      'reposted_by': ?p['reposted_by'],
      if (p['reposted_by'] != null && p['repost_note'] != '') 'repost_note': ?p['repost_note'],
    };
  }

  /// Comments with their replies under them, as one list.
  Future<List<J>> _comments(RequestOptions o, String post) async {
    final top = await _pages(o, '/public/posts/$post/comments');
    final replies = await Future.wait([
      for (final c in top)
        (c['reply_count'] as int) == 0
            ? Future.value(const <J>[])
            : _call(o, 'GET', '/public/comments/${c['id']}/replies').then(objs),
    ]);
    return [
      for (final (i, c) in top.indexed)
        for (final x in [c, ...replies[i]])
          {
            'id': x['id'],
            'name': (x['author'] as J?)?['name'] ?? 'FMD member',
            'text': x['body'], // null: deleted, and kept for the replies under it
            'reply': x != c,
            'likes': x['like_count'],
            'liked': (x['viewer'] as J)['liked'],
            'pinned': x['pinned'],
            'hidden': x['status'] == 'hidden',
            'by_author': x['is_post_author'],
            'mine': (x['viewer'] as J)['can_delete'],
            'moderate': (x['viewer'] as J)['can_moderate'],
          },
    ];
  }

  /// A new post ([id] null), or changes to one. The form has `caption`, `photos` (JSON, in order: a kept one's `id` or a
  /// new one's `file` number, and its `alt`) and the new files. Once a post is submitted the server lets only the words
  /// change; a draft or a refused post is submitted here. The server checks the wording and may send it to FMD first.
  Future<J> _savePost(RequestOptions o, String? id) async {
    final form = o.data as FormData;
    final fields = {for (final f in form.fields) f.key: f.value};
    final caption = (fields['caption'] ?? '').trim();
    final photos = objs(jsonDecode(fields['photos'] ?? '[]'));
    if (photos.isEmpty) _invalid('Add a photo');
    String? actor;
    if (id == null) {
      final all = objs(await _call(o, 'GET', '/content/me/actors'));
      final me =
          all.where((a) => a['id'] == fields['as']).firstOrNull ??
          all.where((a) => a['can_publish'] == true).firstOrNull ??
          all.firstOrNull;
      if (me?['can_publish'] != true) {
        _forbid('${me?['blocked_reason'] ?? 'Only verified dentists and clinics can post on FMD.'}');
      }
      actor = me!['id'] as String;
    }
    final post =
        (id == null
                ? await _call(o, 'POST', '/content/posts', body: {'as_actor': actor})
                : await _call(o, 'GET', '/content/posts/$id'))
            as J;
    final path = '/content/posts/${post['id']}';
    final open = const ['draft', 'rejected'].contains(post['status']);
    final had = {for (final m in objs(post['media'])) m['id'] as String: m['alt_text']};
    var now = post;
    try {
      // Sending the same words again would have FMD check a live post again.
      if (caption != post['caption']) {
        final topics = await _topics(o);
        final tags = {for (final t in RegExp(r'#(\w+)', unicode: true).allMatches(caption)) t[1]!.toLowerCase()};
        now = await _call(
          o,
          'PATCH',
          path,
          body: {
            'caption': caption,
            'topics': {
              ...strs(post['topics']),
              for (final c in topics.keys)
                if (tags.contains(_tagOf(c))) c,
            }.take(3).toList(),
          },
        ) as J;
      }
      if (open) {
        final kept = {for (final p in photos) p['id']};
        for (final m in had.keys) {
          if (!kept.contains(m)) await _call(o, 'DELETE', '$path/media/$m');
        }
        final order = had.keys.where(kept.contains).toList();
        for (final p in photos) {
          if (p['id'] != null) continue;
          final file = form.files[p['file'] as int].value.clone();
          final sent =
              await _call(o, 'POST', '$path/media', form: FormData.fromMap({'file': file, 'alt_text': p['alt']})) as J;
          p['id'] = objs(sent['media']).map((m) => m['id'] as String).firstWhere((m) => !order.contains(m));
          order.add(p['id'] as String);
        }
        final want = [for (final p in photos) p['id'] as String];
        if (want.join() != order.join()) await _call(o, 'PUT', '$path/media-order', body: {'ids': want});
      }
      for (final p in photos) {
        if (had.containsKey(p['id']) && had[p['id']] != p['alt']) {
          now = await _call(o, 'PATCH', '$path/media/${p['id']}', body: {'alt_text': p['alt']}) as J;
        }
      }
      if (open) now = await _call(o, 'POST', '$path/submit', body: {'no_patient_attested': true}) as J;
      return {'status': now['status']};
    } catch (_) {
      if (id == null) {
        try {
          await _call(o, 'DELETE', path); // a refused new post leaves no draft behind
        } catch (_) {} // the first problem is the one to show
      }
      rethrow;
    }
  }
}
