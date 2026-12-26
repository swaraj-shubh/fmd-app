// Explore on a real backend: what the screens call, through UnionBackend, as the demo patient and the demo dentist of
// server/scripts/seed_demo.py. Leaves nothing behind. Needs CONTENT_ENABLED=true and a few posts.
// Run: FMD_API_BASE and FMD_DEMO_PASSWORD (PASSWORD in that script) as dart-defines, tag `live`.
@Tags(['live'])
library;

import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/app/config.dart';
import 'package:fmd_app/core/api/api_client.dart';
import 'package:fmd_app/core/api/api_error.dart';
import 'package:fmd_app/core/api/demo/demo_backend.dart';
import 'package:fmd_app/core/api/demo/demo_data.dart';
import 'package:fmd_app/core/models/json.dart';
import 'package:fmd_app/core/state.dart';
import 'package:fmd_app/features/auth/data/auth_repository.dart';
import 'package:fmd_app/features/explore/data/explore_repository.dart';

const _base = String.fromEnvironment('FMD_API_BASE');
const _password = String.fromEnvironment('FMD_DEMO_PASSWORD');

void main() {
  final skip = _password.isEmpty ? 'needs FMD_DEMO_PASSWORD' : null;

  Future<ProviderContainer> app([String? phone]) async {
    final data = await DemoData.load((p) => File(p).readAsString());
    final demo = DemoBackend(data, await DemoDb.open(data), latency: Duration.zero);
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        apiProvider.overrideWithValue(
          ApiClient(
            baseUrl: _base,
            jar: CookieJar(),
            userAgent: 'FMD/test',
            adapter: UnionBackend(IOHttpClientAdapter(), demo),
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    if (phone != null) {
      await c.read(authRepoProvider).loginWithPassword(phone, _password);
      await c.read(sessionProvider.notifier).reload();
    }
    return c;
  }

  Future<List<J>> feed(ProviderContainer c, {String tab = 'foryou', String q = '', String by = ''}) async =>
      objs((await c.read(apiProvider).get<J>('/explore/feed', query: {'tab': tab, 'q': q, 'by': by}))['posts']);
  Future<J> one(ProviderContainer c, String id) async => (await feed(c)).firstWhere((p) => p['id'] == id);

  test('a visitor reads, a patient likes, keeps, follows and comments', skip: skip, () async {
    final visitor = await app();
    final all = await feed(visitor);
    expect(all.length, greaterThan(20)); // more than one page
    expect(
      (await Dio().get<List<int>>(
        Config.absolute(strs(all.first['images']).first),
        options: Options(responseType: ResponseType.bytes),
      )).data,
      isNotEmpty,
    );
    await expectLater(
      visitor.read(exploreRepoProvider).like(all.first['id'] as String, true),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 401)),
    );
    final topics = objs(await visitor.read(apiProvider).get<List<dynamic>>('/explore/topics'));
    expect(topics, hasLength(15));
    expect(topics.every((t) => t['line'] != ''), isTrue);
    expect(await feed(visitor, q: 'gums'), isNotEmpty);
    expect(await feed(visitor, q: 'flossing'), isNotEmpty);

    final c = await app('+919000000104');
    final repo = c.read(exploreRepoProvider);
    final p = (await feed(c))
        .firstWhere((p) => p['liked'] == false && p['kept'] == false && (p['creator'] as J)['following'] == false);
    final id = p['id'] as String, creator = p['creator'] as J, by = creator['id'] as String;

    await repo.like(id, true);
    await repo.like(id, true); // twice is still once
    await repo.keep(id, true);
    await repo.follow(by);
    var now = await one(c, id);
    expect((now['likes'], now['liked'], now['kept']), ((p['likes'] as int) + 1, true, true));
    expect((now['creator'] as J)['following'], isTrue);
    expect((await feed(c, tab: 'saved')).map((x) => x['id']), contains(id));
    expect((await feed(c, tab: 'following')).map((x) => x['id']), contains(id));
    expect((await feed(c, by: by)).map((x) => x['id']), contains(id));
    final profile = await c.read(apiProvider).get<J>('/explore/creators/$by');
    expect((profile['following'], profile['posts'] as int > 0), (true, true));
    expect(objs(await c.read(apiProvider).get<List<dynamic>>('/me/following')).map((x) => x['id']), contains(by));

    await repo.comment(id, 'App check');
    final said = objs(await c.read(apiProvider).get<List<dynamic>>('/explore/posts/$id/comments'));
    final mine = said.lastWhere((x) => x['mine'] == true);
    expect((mine['name'], mine['text']), ('Rahul G.', 'App check'));
    await expectLater(repo.comment(id, 'Call me on 9000000104'), throwsA(isA<ApiError>()));

    await repo.deleteComment(id, mine['id'] as String);
    final left = objs(await c.read(apiProvider).get<List<dynamic>>('/explore/posts/$id/comments'));
    expect(left, hasLength(said.length - 1));
    expect(await repo.reportReasons(), hasLength(9));
    if (said.length > 1) {
      final other = said.firstWhere((x) => x['mine'] != true);
      Future<J> read() async =>
          objs(await c.read(apiProvider).get<List<dynamic>>('/explore/posts/$id/comments'))
              .firstWhere((x) => x['id'] == other['id']);
      await repo.markComment(id, other['id'] as String, 'like', true);
      expect((await read())['likes'], (other['likes'] as int) + 1);
      await repo.markComment(id, other['id'] as String, 'like', false);
      expect((await read())['likes'], other['likes']);
    }
    // Refused by the server, so nothing is left behind for FMD to look at.
    await expectLater(repo.report({'post_id': id}, 'nonsense', ''), throwsA(isA<ApiError>()));
    await repo.like(id, false);
    await repo.keep(id, false);
    await repo.follow(by);
    now = await one(c, id);
    expect((now['likes'], now['liked'], now['kept']), (p['likes'], false, false));
    expect((now['creator'] as J)['following'], isFalse);
  });

  test('a verified dentist posts; prices are refused and patients cannot post', skip: skip, () async {
    const photo = 'data/explore/toothbrush.webp';
    Future<bool> publish(ProviderContainer c, String caption) =>
        c.read(exploreRepoProvider).savePost(caption: caption, photos: [(id: null, path: photo, alt: '')]);

    final c = await app('+919000000101');
    final before = await feed(c, tab: 'mine');
    await expectLater(
      publish(c, 'Cleaning for ₹500'),
      throwsA(isA<ApiError>().having((e) => e.message, 'message', contains('Prices'))),
    );
    expect(await feed(c, tab: 'mine'), hasLength(before.length));

    // "best in" is a word FMD looks at first: the post waits, and only its author sees it.
    final made = <String>[];
    for (final (caption, live) in [('App check #gums', true), ('App check, best in town', false)]) {
      expect(await publish(c, caption), live);
      final p = (await feed(c, tab: 'mine')).first;
      made.add(p['id'] as String);
      expect(p['mine'], isTrue);
      expect(p['comment_block'], live ? null : 'Comments open once the post is published.');
      expect(p['label'], live ? 'Gum care' : 'Waiting for FMD review');
      expect(strs(p['images']).single, startsWith(live ? '/api/v1/public/media/' : 'data:image/webp;base64,'));
      expect((await feed(c)).any((x) => x['id'] == p['id']), live);
    }
    for (final id in made) {
      await c.read(exploreRepoProvider).deletePost(id);
    }
    expect(await feed(c, tab: 'mine'), hasLength(before.length));

    await expectLater(
      publish(await app('+919000000104'), 'hi'),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)),
    );
  });

  test('two photos, edited; the author answers, pins and hides; the clinic posts too', skip: skip, () async {
    const a = 'data/explore/toothbrush.webp', b = 'data/explore/smile-1.webp';
    final c = await app('+919000000101');
    final repo = c.read(exploreRepoProvider);
    final patient = await app('+919000000104');
    final actors = (await repo.actors()).where((x) => x['ok'] == true).toList();
    expect(actors, hasLength(2)); // the dentist and the clinic
    expect((await repo.check('Cleaning for ₹500')).first['level'], 'block');
    expect(await repo.check('Brush twice a day'), isEmpty);

    final made = <String>[];
    try {
      expect(
        await repo.savePost(
          actor: actors.first['id'] as String,
          caption: 'App check two #gums',
          photos: [(id: null, path: a, alt: 'A brush'), (id: null, path: b, alt: '')],
        ),
        isTrue,
      );
      var p = (await feed(c, tab: 'mine')).first;
      final id = p['id'] as String;
      made.add(id);
      expect(objs(p['photos']).map((x) => x['alt']), ['A brush', '']);
      final photos = [for (final x in objs(p['photos'])) (id: x['id'] as String, path: null, alt: '${x['alt']}!')];
      expect(await repo.savePost(post: id, caption: 'App check, edited #gums', photos: photos), isTrue);
      p = await one(patient, id);
      expect((p['caption'], p['label'], p['mine']), ('App check, edited', 'Gum care', false));
      expect(objs(p['photos']).map((x) => x['alt']), ['A brush!', '!']);

      Future<List<J>> under(ProviderContainer who) async =>
          objs(await who.read(apiProvider).get<List<dynamic>>('/explore/posts/$id/comments'));
      await patient.read(exploreRepoProvider).comment(id, 'One');
      await patient.read(exploreRepoProvider).comment(id, 'Two');
      final [one_, two] = await under(c);
      await repo.comment(id, 'Answer', parent: one_['id'] as String, as: actors.first['id'] as String);
      await repo.markComment(id, two['id'] as String, 'pinned', true);
      expect(
        [for (final x in await under(patient)) (x['text'], x['reply'], x['pinned'], x['by_author'])],
        [('Two', false, true, false), ('One', false, false, false), ('Answer', true, false, true)],
      );
      await repo.markComment(id, two['id'] as String, 'hidden', true);
      expect((await under(await app())).map((x) => x['text']), ['One', 'Answer']);

      // The clinic's first posts may wait for FMD: either way they are among yours.
      await repo.savePost(
        actor: actors.last['id'] as String,
        caption: 'App check clinic',
        photos: [(id: null, path: a, alt: '')],
      );
      final clinics = (await feed(c, tab: 'mine')).first;
      made.add(clinics['id'] as String);
      expect((clinics['text'], (clinics['creator'] as J)['name']), ('App check clinic', actors.last['name']));
    } finally {
      for (final id in made) {
        await repo.deletePost(id);
      }
    }
  });

  test('a colleague is invited, joins and leaves; then reposts, with a note', skip: skip, () async {
    final author = await app('+919000000101');
    final colleague = await app('+919000000102');
    final patient = await app('+919000000104');
    final repo = author.read(exploreRepoProvider), theirs = colleague.read(exploreRepoProvider);
    final me = objs(await colleague.read(apiProvider).get<List<dynamic>>('/content/me/actors'))
        .firstWhere((a) => a['kind'] == 'dentist');
    final as = me['id'] as String, name = me['name'] as String;
    final profile = colleague.read(sessionProvider).value!.dentistProfile!.publicId;
    Future<bool> save(String who) => repo.savePost(
      caption: 'App check together #gums',
      photos: [(id: null, path: 'data/explore/toothbrush.webp', alt: '')],
      collaborators: [who],
    );
    Future<J?> onProfile(String id) async => (await feed(patient, by: profile)).where((p) => p['id'] == id).firstOrNull;

    await expectLater(
      save('no-such-name'),
      throwsA(isA<ApiError>().having((e) => e.message, 'message', contains('@no-such-name'))),
    );
    expect(await save(me['handle'] as String), isTrue);
    final mine = (await feed(author, tab: 'mine')).first;
    final id = mine['id'] as String;
    try {
      expect((mine['text'], objs(mine['invites']).single['status']), ('App check together #gums', 'invited'));
      final invite = objs(await colleague.read(apiProvider).get<List<dynamic>>('/explore/invites'))
          .singleWhere((i) => (i['post'] as J)['id'] == id);
      expect((invite['as'] as J)['id'], as);
      expect(await onProfile(id), isNull);

      await theirs.collab(id, as, 'accept');
      expect((await onProfile(id))!['with'], [name]);
      final joined = (await feed(colleague, tab: 'mine')).firstWhere((p) => p['id'] == id);
      expect((joined['collab'], joined['mine'], joined.containsKey('repost_as')), (as, false, false));
      await theirs.collab(id, as, 'leave');
      expect(await onProfile(id), isNull);

      expect((await one(patient, id)).containsKey('repost_as'), isFalse); // patients don't repost
      expect(objs((await one(author, id))['repost_as']).map((a) => a['id']), isNot(contains((mine['author']))));
      await expectLater(theirs.repost(id, as, true, 'Only ₹500'), throwsA(isA<ApiError>()));
      await theirs.repost(id, as, true, 'Worth a read');
      final reposted = (await onProfile(id))!;
      expect((reposted['reposted_by'], reposted['repost_note'], reposted['reposts']), (name, 'Worth a read', 1));
      expect(objs((await one(colleague, id))['repost_as']).firstWhere((a) => a['id'] == as)['on'], isTrue);
      await theirs.repost(id, as, false);
      expect(await onProfile(id), isNull);
    } finally {
      await repo.deletePost(id);
    }
  });
}
