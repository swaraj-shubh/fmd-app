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
        return _orPhone(() async => _json(await _publish(o), 201));
      case ('GET', ['explore', 'posts', final id, 'comments']) when UnionBackend._uuid.hasMatch(id):
        return _json(await _comments(o, id));
      case ('POST', ['explore', 'posts', final id, 'comments']) when UnionBackend._uuid.hasMatch(id):
        await _call(o, 'POST', '/content/posts/$id/comments', body: {'body': b['text']});
        return _json({'ok': true}, 201);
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

  /// The signed-in dentist on the feed, or null.
  Future<J?> _myActor(RequestOptions o) async =>
      objs(await _call(o, 'GET', '/content/me/actors')).where((a) => a['kind'] == 'dentist').firstOrNull;

  /// Your posts, with those FMD is still reviewing. Their pictures aren't public yet, so they come along as data.
  Future<List<J>> _myPosts(RequestOptions o) async {
    final me = await _myActor(o);
    if (me == null) return const [];
    final posts = objs(await _call(o, 'GET', '/content/posts', query: {'as_actor': me['id']}));
    return [
      for (final p in posts)
        if (p['status'] == 'published')
          p
        else if (p['status'] == 'in_review')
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

  J _postOf(J p, J topics, bool following, {required bool signedIn}) {
    final codes = strs(p['topics']);
    final tags = strs(p['hashtags']);
    final viewer = p['viewer'] as J;
    return {
      'id': p['id'],
      'creator': _creatorOf(p['author'] as J, following),
      'images': [for (final x in objs(p['media'])) x['url']],
      'label': p['status'] == 'in_review' ? 'Waiting for FMD review' : topics[codes.firstOrNull],
      'caption': (p['caption'] as String).replaceFirst(_endTags, ''), // the tags have a line of their own
      'tags': tags.isNotEmpty ? tags : codes.map(_tagOf).toList(),
      'at': p['published_at'] ?? p['submitted_at'],
      'likes': p['like_count'],
      'liked': viewer['liked'],
      'kept': viewer['saved'],
      'comment_count': p['comment_count'],
      'mine': viewer['can_manage'] == true,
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
          if (x['body'] != null)
            {
              'id': x['id'],
              'name': (x['author'] as J?)?['name'] ?? 'FMD member',
              'text': x['body'],
              'mine': (x['viewer'] as J)['can_delete'] == true,
            },
    ];
  }

  /// Draft, caption, photo, submit. The server checks the wording and may send the post to FMD first; a refused one
  /// leaves no draft behind.
  Future<J> _publish(RequestOptions o) async {
    final form = o.data as FormData;
    final caption = ({for (final f in form.fields) f.key: f.value}['caption'] ?? '').trim();
    final me = await _myActor(o);
    if (me == null || me['can_publish'] != true) {
      _forbid('${me?['blocked_reason'] ?? 'Only verified dentists can post on FMD.'}');
    }
    final file = form.files.firstOrNull?.value;
    if (file == null) _invalid('Add a photo');
    final topics = await _topics(o);
    final tags = {for (final t in RegExp(r'#(\w+)', unicode: true).allMatches(caption)) t[1]!.toLowerCase()};
    final path =
        '/content/posts/${(await _call(o, 'POST', '/content/posts', body: {'as_actor': me['id']}) as J)['id']}';
    try {
      await _call(
        o,
        'PATCH',
        path,
        body: {
          'caption': caption,
          'topics': [
            for (final c in topics.keys)
              if (tags.contains(_tagOf(c))) c,
          ].take(3).toList(),
        },
      );
      await _call(o, 'POST', '$path/media', form: FormData.fromMap({'file': file.clone()}));
      final post = await _call(o, 'POST', '$path/submit', body: {'no_patient_attested': true}) as J;
      return {'status': post['status']};
    } catch (_) {
      try {
        await _call(o, 'DELETE', path);
      } catch (_) {} // the first problem is the one to show
      rethrow;
    }
  }
}
