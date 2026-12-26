part of 'demo_backend.dart';

// Phase 6 (no backend yet, docs/apis-phase6.md): Explore, chats and FMD AI with scripted replies.
// Rules (07-roadmap.md): only verified dentists, clinic owners and students post, patients never; FMD AI never
// diagnoses or gives doses; urgent symptoms get "see a dentist today"; chats say "Not medical advice";
// nothing is paid or sponsored.

/// The server's own reasons (`/public/content/report-reasons`).
const _reportReasons = {
  'patient_identifiable': (
    'A patient can be identified',
    'A face, name, X-ray or anything that shows who a patient is.',
  ),
  'before_after': ('Before/after or treatment result', 'Results shown to attract patients.'),
  'misleading': ('Misleading health claim', 'Wrong or unproven information, or a cure claim.'),
  'advertising': ('Advertising or offer', 'Prices, discounts, free camps, contact details.'),
  'harassment': ('Harassment or hate', 'Abuse aimed at a person or group.'),
  'spam': ('Spam', 'Repeated, irrelevant or fake content.'),
  'intimate': ('Intimate or sexual image', 'Shared without consent, or a deepfake.'),
  'copyright': ('Copyright', "Someone else's photo, video or text."),
  'other': ('Something else', "Tell us what's wrong."),
};

extension DemoExplore on DemoBackend {
  J get _social =>
      (_s['social'] ??= <String, dynamic>{
            'liked': <String, dynamic>{},
            'kept': <String, dynamic>{},
            'following': <String, dynamic>{
              'demo-patient': <dynamic>['c-kids', 'c-implant', 'c-endo'],
            },
            'seen': <String, dynamic>{},
            'comments': <String, dynamic>{},
            'posts': <dynamic>[],
            'chats': <String, dynamic>{},
            'ai': <String, dynamic>{},
          })
          as J;

  List<dynamic> _listFor(String table, String key) =>
      (((_social[table] ??= <String, dynamic>{}) as J)[key] ??= <dynamic>[]) as List<dynamic>;

  /// Post → its reposts: `{as, note}`.
  List<J> _reposts(String post) => objs(_listFor('reposts', post));

  /// Post → who was asked to join it, and their answer. Dr. Thomas has asked Dr. Karthik, so there is one to answer.
  J _partners(String post) =>
      ((_social['collabs'] ??= <String, dynamic>{
                'n5': <String, dynamic>{'demo-dentist': 'invited'},
              })
              as J)[post] ??=
          <String, dynamic>{};

  /// What a profile shows: their posts, those they joined, and their reposts, for the ids [who] accepts.
  List<J> _shownBy(bool Function(String id) who) => [
    for (final p in _allPosts())
      if (who(p['creator_id'] as String) ||
          _partners(p['id'] as String).entries.any((e) => e.value == 'accepted' && who(e.key)))
        p
      else if (_reposts(p['id'] as String).where((r) => who(r['as'] as String)).firstOrNull case final r?)
        {...p, 'reposted_by': _creator(r['as'] as String)['name'], if (r['note'] != '') 'repost_note': r['note']},
  ];

  String _ago(num hours) => DateTime.now().toUtc().subtract(Duration(minutes: (hours * 60).round())).toIso8601String();

  J _creator(String id, [J? me]) {
    final c = objs(data.explore['creators']).where((c) => c['id'] == id).firstOrNull;
    final card = _cards()[id];
    final base =
        c ??
        {
          'id': id,
          'handle': id,
          'name': card?['name'] ?? _accountName(id),
          'line': 'Dentist',
          'book': card == null ? null : id,
        };
    return {...base, 'following': me != null && _listFor('following', me['id'] as String).contains(id)};
  }

  /// Only dentists whose registration is verified may post.
  bool _canPost(J me) => (me['dentist_profile'] as J?)?['verification_status'] == 'verified';

  List<J> _allPosts() => [
    ...objs(_social['posts']).reversed,
    for (final p in objs(data.explore['posts'])) {...p, 'at': _ago(p['hours_ago'] as num)},
  ];

  J _postRead(J p, J? me) {
    final id = p['id'] as String;
    final uid = me?['id'] as String?;
    final liked = uid != null && _listFor('liked', id).contains(uid);
    final partners = _partners(id);
    final joined = [
      for (final e in partners.entries)
        if (e.value == 'accepted') e.key,
    ];
    final reposts = _reposts(id);
    return {
      'id': id,
      'creator': _creator(p['creator_id'] as String, me),
      'images': [for (final i in strs(p['images'])) i.startsWith('data:') ? i : 'asset:data/explore/$i.webp'],
      'label': p['label'],
      'caption': p['caption'],
      'tags': p['tags'],
      'at': p['at'],
      'likes': (p['likes'] as int? ?? 0) + _listFor('liked', id).length,
      'liked': liked,
      'kept': uid != null && _listFor('kept', uid).contains(id),
      'comment_count': objs(p['comments']).length + _listFor('comments', id).length,
      'photos': [
        for (final (i, _) in strs(p['images']).indexed)
          {'id': '$i', 'alt': (p['alts'] as List?)?.elementAtOrNull(i) ?? ''},
      ],
      'mine': uid != null && p['creator_id'] == uid,
      if (uid != null && p['creator_id'] == uid) ...{
        'status': 'published',
        'text': p['caption'],
        'author': uid,
        'invites': [
          for (final e in partners.entries)
            {'handle': _creator(e.key)['handle'], 'name': _creator(e.key)['name'], 'status': e.value},
        ],
      },
      if (joined.isNotEmpty) 'with': [for (final a in joined) _creator(a)['name']],
      if (reposts.isNotEmpty) 'reposts': reposts.length,
      if (me != null && _canPost(me) && p['creator_id'] != uid && !joined.contains(uid))
        'repost_as': [
          {'id': uid, 'name': me['full_name'], 'on': reposts.any((r) => r['as'] == uid)},
        ],
      if (joined.contains(uid)) 'collab': uid,
      'reposted_by': ?p['reposted_by'],
      'repost_note': ?p['repost_note'],
    };
  }

  /// Public reading (visitors can browse); liking, commenting, following and posting need sign-in.
  Future<_Res> _exploreRoutes(String m, List<String> seg, J b, Map<String, String> q, RequestOptions o) async {
    J? me;
    try {
      me = _auth(o);
    } on _Fail {
      if (m != 'GET' || _cookie(o, 'fmd_refresh') != null) rethrow;
    }
    final what = seg.firstOrNull;
    if (m == 'GET' && what == 'feed') {
      var posts = _allPosts();
      if (q['tab'] == 'following') {
        final following = me == null ? const [] : _listFor('following', me['id'] as String);
        posts = posts.where((p) => following.contains(p['creator_id'])).toList();
      }
      final by = q['by'] ?? '';
      if (by.isNotEmpty) {
        // One dentist's (or account's) posts, for their profile.
        posts = _shownBy((id) => id == by || _creator(id)['book'] == by);
      }
      if (q['tab'] == 'saved' || q['tab'] == 'mine') {
        final u = me ?? _unauth('Not authenticated');
        if (q['tab'] == 'mine') {
          posts = _shownBy((id) => id == u['id']);
        } else {
          final kept = _listFor('kept', u['id'] as String);
          posts = posts.where((p) => kept.contains(p['id'])).toList();
        }
      }
      final text = (q['q'] ?? '').trim().toLowerCase().replaceAll('#', '');
      if (text.isNotEmpty) {
        posts = posts
            .where(
              (p) =>
                  strs(p['tags']).any((t) => t.contains(text)) ||
                  (p['caption'] as String).toLowerCase().contains(text) ||
                  (_creator(p['creator_id'] as String)['name'] as String).toLowerCase().contains(text),
            )
            .toList();
      }
      return _Res(200, {
        'posts': [for (final p in posts) _postRead(p, me)],
        'can_post': me != null && _canPost(me),
      });
    }
    if (m == 'GET' && what == 'creators' && seg.length == 2) {
      // A dentist's profile numbers: id is the creator id or the dentist's FMD id.
      final c = objs(data.explore['creators']).where((c) => c['id'] == seg[1] || c['book'] == seg[1]).firstOrNull;
      final id = c?['id'] as String? ?? seg[1];
      final theirs = _allPosts().where((p) => p['creator_id'] == id).length;
      final followers = _social['following'] as J;
      return _Res(200, {
        ..._creator(id, me),
        'posts': theirs,
        'followers': followers.values.where((l) => (l as List).contains(id)).length,
      });
    }
    if (m == 'GET' && what == 'topics') return _Res(200, data.explore['topics']);
    if (m == 'GET' && what == 'clips') {
      final by = q['by'] ?? '';
      return _Res(200, [
        for (final c in objs(data.explore['clips']))
          if (by.isEmpty ||
              c['creator_id'] == by ||
              (c['creator_id'] != null && _creator(c['creator_id'] as String)['book'] == by))
            {
              ...c,
              // Reels by a verified dentist link to them; the FMD explainers have no person behind them.
              'by': c['creator_id'] == null
                  ? {'id': 'fmd', 'name': 'FMD', 'handle': 'fmd', 'line': 'FindMyDentist', 'book': null, 'photo': null}
                  : _creator(c['creator_id'] as String, me),
              'video': 'data/reels/${c['id']}.mp4',
              'poster': 'asset:data/reels/${c['id']}.jpg',
              'likes': (c['likes'] as int) + _listFor('liked', c['id'] as String).length,
              'liked': me != null && _listFor('liked', c['id'] as String).contains(me['id']),
            },
      ]);
    }
    if (m == 'GET' && what == 'moments') {
      final seen = me == null ? const [] : _listFor('seen', me['id'] as String);
      final rings = <String, List<J>>{};
      for (final x in objs(data.explore['moments'])) {
        (rings[x['creator_id'] as String] ??= []).add({
          'image': 'asset:data/explore/${x['image']}.webp',
          'caption': x['caption'],
          'at': _ago(x['hours_ago'] as num),
        });
      }
      return _Res(200, [
        for (final e in rings.entries) {'creator': _creator(e.key, me), 'items': e.value, 'seen': seen.contains(e.key)},
      ]);
    }
    if (what == 'posts' && seg.length == 3 && seg[2] == 'comments' && m == 'GET') {
      final p = _allPosts().where((p) => p['id'] == seg[1]).firstOrNull;
      if (p == null) _notFound('Post not found');
      final uid = me?['id'];
      final author = uid != null && p['creator_id'] == uid;
      final all = [
        for (final (i, c) in [...objs(p['comments']), ...objs(_listFor('comments', seg[1]))].indexed)
          {...c, 'id': c['id'] ?? '${seg[1]}-comment$i'},
      ].where((c) => c['hidden'] != true || author || (uid != null && c['user_id'] == uid)).toList();
      final top = all.where((c) => c['parent'] == null);
      return _Res(200, [
        for (final t in [...top.where((c) => c['pinned'] == true), ...top.where((c) => c['pinned'] != true)])
          for (final c in [t, ...all.where((c) => c['parent'] == t['id'])])
            {
              'id': c['id'],
              'name': c['name'],
              'text': c['text'],
              'reply': c != t,
              'likes': _listFor('liked', c['id'] as String).length,
              'liked': _listFor('liked', c['id'] as String).contains(uid),
              'pinned': c['pinned'] == true,
              'hidden': c['hidden'] == true,
              'by_author': c['user_id'] == p['creator_id'],
              'mine': uid != null && c['user_id'] == uid && c['text'] != null,
              'moderate': author,
            },
      ]);
    }
    if (m == 'GET' && what == 'invites') {
      return _Res(200, [
        if (me != null && _canPost(me))
          for (final p in _allPosts())
            if (_partners(p['id'] as String)[me['id']] == 'invited')
              {
                'post': _postRead(p, me),
                'as': {'id': me['id'], 'name': me['full_name']},
                'by': _creator(p['creator_id'] as String)['name'],
              },
      ]);
    }
    if (m == 'GET' && what == 'actors') {
      final dentist = me?['dentist_profile'] != null;
      return _Res(200, [
        if (dentist)
          {
            'id': me!['id'],
            'name': me['full_name'],
            'ok': _canPost(me),
            'why': _canPost(me) ? null : 'Your registration must be verified by FMD before you can post.',
          },
      ]);
    }
    if (m == 'GET' && what == 'report-reasons') {
      return _Res(200, [
        for (final MapEntry(:key, value: (label, hint)) in _reportReasons.entries)
          {'code': key, 'label': label, 'hint': hint},
      ]);
    }

    // Everything below changes something.
    final user = me ?? _unauth('Not authenticated');
    final uid = user['id'] as String;
    _Res toggle(String table, String key, String value) {
      final list = _listFor(table, key);
      list.contains(value) ? list.remove(value) : list.add(value);
      return _Res(204);
    }

    if (m == 'POST' && what == 'moments' && seg.length == 3 && seg[2] == 'seen') {
      final list = _listFor('seen', uid);
      if (!list.contains(seg[1])) list.add(seg[1]);
      return _Res(204);
    }
    if (m == 'POST' && what == 'reports') {
      if (!_reportReasons.containsKey(b['reason'])) _invalid("Choose what's wrong.");
      final list = _listFor('reported', uid);
      final id = b['post_id'] ?? b['comment_id'];
      if (list.contains(id)) _conflict("You've already reported this. FMD will look at it.");
      list.add(id);
      return _Res(204);
    }
    if (m == 'DELETE' && seg.length == 2) {
      final lists = what == 'posts'
          ? [_social['posts'] as List]
          : what == 'comments'
          ? (_social['comments'] as J).values.cast<List<dynamic>>()
          : const <List<dynamic>>[];
      for (final l in lists) {
        final answered = objs(l).where((x) => x['id'] == seg[1] && x['user_id'] == uid).firstOrNull;
        if (answered != null && l.any((x) => (x as J)['parent'] == seg[1])) {
          answered['text'] = null; // stays for the replies under it
          return _Res(204);
        }
        final n = l.length;
        l.removeWhere((x) => x['id'] == seg[1] && (x['creator_id'] ?? x['user_id']) == uid);
        if (l.length < n) return _Res(204);
      }
      _notFound('Not found');
    }
    if (m == 'POST' && what == 'creators' && seg.length == 3 && seg[2] == 'follow') {
      return toggle('following', uid, seg[1]);
    }
    if (m == 'POST' && what == 'clips' && seg.length == 3 && seg[2] == 'like') return toggle('liked', seg[1], uid);
    if (m == 'POST' && what == 'posts' && seg.length == 3) {
      if (!_allPosts().any((p) => p['id'] == seg[1])) _notFound('Post not found');
      if (seg[2] == 'like') return toggle('liked', seg[1], uid);
      if (seg[2] == 'keep') return toggle('kept', uid, seg[1]);
      if (seg[2] == 'repost') {
        if (!_canPost(user)) _forbid('You can repost once your profile is verified and public.');
        final list = _listFor('reposts', seg[1])..removeWhere((r) => (r as J)['as'] == uid);
        if (b['on'] == true) list.add(<String, dynamic>{'as': uid, 'note': '${b['note'] ?? ''}'.trim()});
        return _Res(204);
      }
      if (seg[2] == 'collab') {
        final asked = _partners(seg[1]);
        if (asked[uid] != (b['answer'] == 'leave' ? 'accepted' : 'invited')) {
          _notFound("This invitation isn't available.");
        }
        asked[uid] = switch (b['answer']) {
          'accept' => 'accepted',
          'decline' => 'declined',
          _ => 'removed',
        };
        return _Res(204);
      }
      if (seg[2] == 'comments') {
        final text = '${b['text'] ?? ''}'.trim();
        if (text.isEmpty || text.length > 500) _invalid('Write a comment of up to 500 characters');
        final list = _listFor('comments', seg[1]);
        final parent = objs(list).where((c) => c['id'] == b['parent']).firstOrNull;
        list.add(<String, dynamic>{
          'id': _id('comment'),
          'parent': ?(parent?['parent'] ?? b['parent']), // one level of replies
          'user_id': uid,
          'name': user['full_name'],
          'text': text,
        });
        return _Res(201, {'ok': true});
      }
    }
    if (m == 'POST' && what == 'comments' && seg.length == 3) {
      if (seg[2] == 'like') return toggle('liked', seg[1], uid);
      for (final MapEntry(key: post, value: list) in (_social['comments'] as J).entries) {
        final c = objs(list).where((c) => c['id'] == seg[1]).firstOrNull;
        if (c == null) continue;
        if (_allPosts().firstWhere((p) => p['id'] == post)['creator_id'] != uid) {
          _forbid("Only the post's author can do this.");
        }
        if (seg[2] == 'pinned' && b['on'] == true) {
          for (final x in objs(list)) {
            x['pinned'] = false; // one at a time
          }
        }
        c[seg[2]] = b['on'] == true;
        if (c['hidden'] == true) c['pinned'] = false;
        return _Res(204);
      }
      _notFound('Not found');
    }
    if (m == 'POST' && what == 'check') return _Res(200, const <J>[]);
    if (m == 'POST' && what == 'posts' && seg.length <= 2) {
      if (!_canPost(user)) _forbid('Complete your verification first: only verified dentists can post on FMD.');
      final old = seg.length == 1
          ? null
          : objs(_social['posts']).where((p) => p['id'] == seg[1] && p['creator_id'] == uid).firstOrNull ??
                _notFound('Not found');
      final form = o.data as FormData;
      final fields = {for (final f in form.fields) f.key: f.value};
      final caption = (fields['caption'] ?? '').trim();
      if (caption.isEmpty || caption.length > 2200) _invalid('Write a caption of up to 2200 characters');
      final photos = objs(jsonDecode(fields['photos'] ?? '[]'));
      if (photos.isEmpty || photos.length > 10) _invalid('Add 1 to 10 photos');
      if (form.files.any((f) => f.value.length > _maxRecordBytes)) _bad('A photo is over 5 MB. Try a smaller one.');
      final invited = <String, dynamic>{};
      for (final h in (fields['with'] ?? '').split(',').where((h) => h.isNotEmpty)) {
        final who = [for (final c in objs(data.explore['creators'])) c['id'] as String]
            .where((id) => _creator(id)['handle'] == h)
            .firstOrNull;
        if (who == null) _invalid('No dentist or clinic called @$h on FMD.');
        if (who == uid) _invalid("You can't invite yourself.");
        invited[who] = 'invited';
      }
      final said = <String, dynamic>{
        'images': [
          for (final p in photos)
            p['id'] != null
                ? strs(old!['images'])[int.parse(p['id'] as String)]
                : 'data:image/jpeg;base64,${base64Encode(await _readAll(form.files[p['file'] as int].value))}',
        ],
        'alts': [for (final p in photos) p['alt']],
        'caption': caption,
        'tags': [for (final t in RegExp(r'#(\w+)').allMatches(caption)) t[1]!.toLowerCase()],
      };
      if (old != null) {
        old.addAll(said);
      } else {
        final id = _id('post');
        _partners(id).addAll(invited);
        (_social['posts'] as List).add(<String, dynamic>{
          ...said,
          'id': id,
          'creator_id': uid,
          'likes': 0,
          'comments': <dynamic>[],
          'at': _now(),
          'label': null,
        });
      }
      return _Res(old == null ? 201 : 200, {'status': 'published'});
    }
    _notFound('Not Found');
  }

  // ───────────────────────────── chats ─────────────────────────────

  List<dynamic> _chats(String userId) =>
      ((_social['chats'] as J)[userId] ??= <dynamic>[
            if (userId == data.explore['chat_owner'])
              for (final c in objs(data.explore['chats']))
                <String, dynamic>{
                  'id': c['id'],
                  'with_name': c['with_name'],
                  'creator_id': c['creator_id'],
                  'unread': c['unread'],
                  'messages': <dynamic>[
                    for (final x in objs(c['messages']))
                      <String, dynamic>{'mine': x['mine'], 'text': x['text'], 'at': _ago(x['hours_ago'] as num)},
                  ],
                },
          ])
          as List<dynamic>;

  _Res _chatRoutes(String m, List<String> seg, J b, J me) {
    final chats = _chats(me['id'] as String);
    if (m == 'GET' && seg.isEmpty) {
      final list = objs(chats).toList()
        ..sort(
          (a, b) => (objs(b['messages']).lastOrNull?['at'] as String? ?? '').compareTo(
            objs(a['messages']).lastOrNull?['at'] as String? ?? '',
          ),
        );
      return _Res(200, [
        for (final c in list) {...c}..['last'] = objs(c['messages']).lastOrNull,
      ]);
    }
    if (m == 'POST' && seg.isEmpty && b['employer_id'] != null) {
      // Messaging the employer of a job: a thread of its own, opened from the job page.
      final key = 'employer:${b['employer_id']}';
      var chat = objs(chats).where((x) => x['creator_id'] == key).firstOrNull;
      if (chat == null) {
        chat = <String, dynamic>{
          'id': _id('chat'),
          'with_name': '${b['name'] ?? 'Employer'}',
          'creator_id': key,
          'unread': 0,
          'messages': <dynamic>[],
        };
        chats.add(chat);
      }
      return _Res(200, chat);
    }
    if (m == 'POST' && seg.isEmpty) {
      final c = _creator('${b['creator_id']}');
      if (!objs(data.explore['creators']).any((x) => x['id'] == c['id'])) _notFound('Not found');
      var chat = objs(chats).where((x) => x['creator_id'] == c['id']).firstOrNull;
      if (chat == null) {
        chat = <String, dynamic>{
          'id': _id('chat'),
          'with_name': c['name'],
          'creator_id': c['id'],
          'unread': 0,
          'messages': <dynamic>[],
        };
        chats.add(chat);
      }
      return _Res(200, chat);
    }
    final chat = objs(chats).where((c) => c['id'] == seg.firstOrNull).firstOrNull;
    if (chat == null) _notFound('Chat not found');
    if (m == 'GET') {
      chat['unread'] = 0;
      return _Res(200, chat);
    }
    if (m == 'POST' && seg.length == 2 && seg[1] == 'messages') {
      final text = '${b['text'] ?? ''}'.trim();
      if (text.isEmpty || text.length > 1000) _invalid('Write a message of up to 1000 characters');
      (chat['messages'] as List)
        ..add(<String, dynamic>{'mine': true, 'text': text, 'at': _now()})
        // Demo only: a canned answer, so the thread can be tried.
        ..add(<String, dynamic>{
          'mine': false,
          'text': isUrgent(text)
              ? 'If this is urgent, please call the clinic now, or go to the nearest emergency department.'
              : "Thanks for your message. We'll get back to you during clinic hours. (Demo reply)",
          'at': _now(),
        });
      return _Res(201, chat);
    }
    _notFound('Not Found');
  }

  // ───────────────────────────── FMD AI ─────────────────────────────

  _Res _assistantRoutes(String m, List<String> seg, J b, J me) {
    final uid = me['id'] as String;
    final all = ((_social['ai'] as J)[uid] ??= <dynamic>[]) as List<dynamic>;
    if (seg.firstOrNull == 'tools') return _toolRoutes(m, seg.skip(1).toList(), b, uid);
    final prefs = (_social['ai_prefs'] ??= <String, dynamic>{}) as J;
    bool historyOn() => (prefs[uid] as bool?) ?? true; // "Save my FMD AI conversations"; on for demo accounts

    if (m == 'GET' && seg.length == 1 && seg[0] == 'conversations') {
      if (!historyOn()) return _Res(200, <dynamic>[]);
      return _Res(200, objs(all)..sort((a, b) => '${b['updated_at']}'.compareTo('${a['updated_at']}')));
    }
    if (m == 'DELETE' && seg.firstOrNull == 'conversations') {
      all.removeWhere((c) => seg.length == 1 || (c as Map)['id'] == seg[1]);
      return _Res(204);
    }
    if (seg.length == 1 && seg[0] == 'history' && (m == 'GET' || m == 'PUT')) {
      if (m == 'PUT') prefs[uid] = b['on'] == true;
      return _Res(200, {'on': historyOn()});
    }
    if (m == 'POST' && seg.length == 1 && seg[0] == 'feedback') {
      for (final c in objs(all).where((c) => c['id'] == b['conversation_id'])) {
        for (final msg in objs(c['messages']).where((x) => x['id'] == b['message_id'])) {
          msg['helpful'] = b['helpful'] as bool?;
        }
      }
      return _Res(204);
    }
    if (m == 'POST' && seg.length == 1 && seg[0] == 'messages') {
      final text = '${b['text'] ?? ''}'.trim();
      final files = objs(b['attachments']);
      if (text.isEmpty && files.isEmpty) _invalid('Type a question, or attach a file.');
      if (text.length > 2000) _invalid('Write up to 2000 characters');
      for (final f in files) {
        if (!const ['application/pdf', 'image/jpeg', 'image/png', 'image/webp'].contains(f['type'])) {
          _invalid('Attach a PDF, JPG, PNG or WebP.');
        }
        if (((f['size'] as num?) ?? 0) > 20 * 1024 * 1024) _invalid('Attach a file under 20 MB.');
      }
      final now = DateTime.now().toUtc().toIso8601String();
      final user = <String, dynamic>{
        'id': _id('m'),
        'role': 'user',
        'text': text,
        'at': now,
        if (files.isNotEmpty) 'attachments': files,
      };
      final reply = <String, dynamic>{
        ...assistantReply(
          text.isEmpty ? 'about this file' : text,
          lang: '${b['language'] ?? 'en'}',
          attachments: files,
        ),
        'id': _id('m'),
        'at': now,
        'helpful': null,
      };
      final stored = historyOn();
      var c = objs(all).where((c) => c['id'] == b['conversation_id']).firstOrNull;
      final title = (text.isEmpty ? '${files[0]['name']}' : text);
      if (stored) {
        if (c == null) {
          c = <String, dynamic>{
            'id': _id('c'),
            'title': title.length > 60 ? title.substring(0, 60) : title,
            'messages': <dynamic>[],
          };
          all.add(c);
          if (all.length > 20) all.removeAt(0);
        }
        (c['messages'] as List).addAll([user, reply]);
        c['updated_at'] = now;
      }
      return _Res(200, {
        'conversation_id': c?['id'] ?? b['conversation_id'] ?? _id('c'),
        'title': c?['title'] ?? title,
        'stored': stored,
        'user': user,
        'reply': reply,
      });
    }
    _notFound('Not Found');
  }
}

// Saved dentists (the bookmark on a profile): your own list, never shown to anyone else.
extension DemoSaved on DemoBackend {
  _Res _savedRoutes(String m, List<String> seg, J me) {
    final list = _listFor('saved_dentists', me['id'] as String);
    if (m == 'GET' && seg.isEmpty) {
      final cards = _cards();
      return _Res(200, [
        for (final id in list)
          if (cards[id] != null)
            {'public_id': id, 'name': cards[id]!['name'], 'specialties': cards[id]!['specialties']},
      ]);
    }
    if (m == 'POST' && seg.length == 1) {
      if (!_cards().containsKey(seg[0])) _notFound('Dentist not found');
      list.contains(seg[0]) ? list.remove(seg[0]) : list.add(seg[0]);
      return _Res(200, {'saved': list.contains(seg[0])});
    }
    _notFound('Not Found');
  }
}
