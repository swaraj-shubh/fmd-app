part of 'demo_backend.dart';

/// The full app on the real backend: one adapter that sends every request to the right place, so the screens are the
/// demo's, unchanged.
///
/// 1. What the backend serves goes to it as is (sign-in, account, Find, verification, notifications).
/// 2. Booking, visits, bills and clinic files are real too, but the server words them differently: they are translated
///    here into the shapes the screens read (`docs/apis-phase2.md` …).
///    Explore's posts, likes, comments, saves and follows are translated the same way in `union_explore.dart`.
/// 3. What the backend has no API for yet ([onPhone]) is answered on the phone from data/, for the signed-in person.
///    Nobody else sees it. Never in a production build (`Config.full`). When the backend gets one, delete its line here.
///    The sample dentists behind those posts and jobs ([isSample]) aren't on the server either, so their profiles and
///    visits stay on the phone too, tagged Demo.
class UnionBackend implements HttpClientAdapter {
  UnionBackend(this.real, this.demo) {
    _samples = {...demo.data.cards.keys, ...demo.data.profiles.keys};
  }
  final HttpClientAdapter real;
  final DemoBackend demo;

  @override
  void close({bool force = false}) => real.close(force: force);

  J? _topicLabels; // Explore's topics, read once

  static Set<String> _samples = const {};
  static bool isSample(String publicId) => _samples.contains(publicId);

  static bool onPhone(List<String> seg) => switch (seg) {
    ['explore' || 'jobs' || 'scholar' || 'company' || 'assistant', ...] => true,
    ['me', 'edge' || 'membership' || 'chats' || 'following' || 'saved-dentists' || 'cover' || 'shares', ...] => true,
    ['me', 'notifications', 'preferences'] => true,
    _ => false,
  };

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    final path = o.uri.path.replaceFirst(RegExp(r'^/api/v1'), '');
    final seg = path.split('/').where((s) => s.isNotEmpty).toList();
    final m = o.method.toUpperCase();
    try {
      final q = {for (final e in o.uri.queryParameters.entries) e.key: e.value};
      final b = demo._body(o);
      if (await _explore(o, m, seg, q, b) case final r?) return r;
      if (onPhone(seg)) return await _phone(o, seg);
      switch ((m, seg)) {
        case ('GET', ['providers', final id, ...]) when isSample(id):
        case ('POST', ['me', 'appointments']) when isSample('${b['public_id']}'):
        case (_, ['me', 'appointments', final id, ...]) when !_uuid.hasMatch(id):
          return await _phone(o, seg);
        case ('GET', ['providers']):
          return _json(await _search(o, q));
        case ('GET', ['reference', 'areas']):
          return _json(await _areas(o));
        case ('GET', ['providers', final id, 'venues']):
          return _json(await _venues(o, id));
        case ('GET', ['providers', final id, 'slots']):
          return _json({'days': await _days(o, id)});
        case ('GET', ['providers', final id, 'clinic']):
          return _json(await _firstClinic(o, id));
        case ('GET', ['me', 'appointments']):
          return _json(
            [...await _visits(o), ...objs(await _phoneJson(o, seg))]
              ..sort((a, b) => '${a['date']}${a['time']}'.compareTo('${b['date']}${b['time']}')),
          );
        case ('GET', ['me', 'appointments', final id]):
          return _json(await _visit(o, id));
        case ('POST', ['me', 'appointments']):
          return _json(await _book(o, b), 201);
        case ('POST', ['me', 'appointments', final id, 'cancel']):
          await _call(o, 'POST', '/me/appointments/$id/cancel');
          return _json(await _visit(o, id));
        case ('PATCH', ['me', 'appointments', final id]):
          return _json(await _edit(o, id, b));
        case ('POST', ['me', 'appointments', final id, 'reschedule']):
          return _json(await _move(o, id, b));
        case ('GET', ['me', 'payments']):
          final both = await Future.wait([_bills(o), _paidFees(o)]);
          return _json(
            [
              for (final (c, x) in both[0])
                if ((x['paid_paise'] as int) > 0) _paymentRow(c, x),
              for (final (a, p) in both[1]) _feeRow(a, p),
              for (final r in objs(await _phoneJson(o, seg)))
                if (!_isServerOrder(r['order_id'])) r,
            ]..sort((a, b) => '${b['paid_at']}'.compareTo('${a['paid_at']}')),
          );
        case ('GET', ['me', 'payments', final id]) when _uuid.hasMatch(id):
          if ((await _bills(o)).where((x) => x.$2['id'] == id).firstOrNull case (final c, final b)) {
            return _json(_receipt(c, b));
          }
          final fee = (await _paidFees(o)).where((x) => x.$2['id'] == id).firstOrNull;
          if (fee == null) _notFound('We could not find that payment.');
          return _json(await _feeReceipt(o, fee.$1, fee.$2));
        case ('POST', ['me', 'payments', 'orders']) when _uuid.hasMatch('${b['ref_id']}'):
          return _json(await _order(o, '${b['kind']}', '${b['ref_id']}'), 201);
        case ('POST', ['me', 'payments', 'verify']) when _isServerOrder(b['razorpay_order_id']):
          return _json(await _confirm(o, b));
        case (_, ['me', 'payments', ...]):
          return await _phone(o, seg);
        case ('GET', ['me', 'records']):
          return _json(
            [...await _clinicFiles(o), ...objs(await _phoneJson(o, seg))]
              ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String)),
          );
        case ('GET', ['me', 'records', final id]) when _uuid.hasMatch(id):
          final f = (await _clinicFiles(o)).where((r) => r['id'] == id).firstOrNull;
          if (f == null) _notFound('Record not found');
          return _json({...f, 'access': <J>[]});
        case ('GET', ['me', 'records', final id, 'file']) when _uuid.hasMatch(id):
          return await _send(o, 'GET', '/me/dental-records/documents/$id');
        case (_, ['me', 'records', ...]):
          return await _phone(o, seg);
      }
      if (m != 'GET' && (seg.firstOrNull == 'me' || seg.firstOrNull == 'auth')) _who = null;
      final r = await real.fetch(o, body, cancel);
      return _isMe(m, seg) && r.statusCode < 300 ? await _withExtras(r) : r;
    } on _Fail catch (e) {
      return _json({
        'error': {'code': e.code, 'message': e.message},
      }, e.status);
    } on _Answered catch (e) {
      return _json(e.body, e.status);
    }
  }

  // ───────────────────────────── talking to the server ─────────────────────────────

  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

  ResponseBody _json(Object? body, [int status = 200]) => ResponseBody.fromString(
    body == null ? '' : jsonEncode(body),
    status,
    headers: {
      'content-type': ['application/json'],
    },
  );

  /// Another request as the same person: [o] lends its base address, cookies and headers.
  Future<ResponseBody> _send(RequestOptions o, String m, String path, {J? query, J? body, FormData? form}) async {
    final bytes = form != null
        ? await form.readAsBytes()
        : body == null
        ? null
        : utf8.encode(jsonEncode(body));
    final headers = {...o.headers}
      ..removeWhere((k, _) => const ['content-type', 'content-length'].contains(k.toLowerCase()));
    if (bytes != null) {
      headers['content-type'] = form == null ? 'application/json' : 'multipart/form-data; boundary=${form.boundary}';
      headers['content-length'] = '${bytes.length}';
    }
    final r = RequestOptions(
      method: m,
      baseUrl: o.baseUrl,
      path: path,
      queryParameters: query ?? {},
      headers: headers,
      connectTimeout: o.connectTimeout,
      receiveTimeout: o.receiveTimeout,
    );
    return real.fetch(r, bytes == null ? null : Stream.value(bytes), null);
  }

  /// Its JSON; anything but success goes back to the app as the server said it (a 401 so the client can refresh).
  Future<dynamic> _call(RequestOptions o, String m, String path, {J? query, J? body, FormData? form}) async {
    final r = await _send(o, m, path, query: query, body: body, form: form);
    final text = await utf8.decodeStream(r.stream);
    final json = text.isEmpty ? null : jsonDecode(text);
    if (r.statusCode >= 300) throw _Answered(r.statusCode, json);
    return json;
  }

  // ───────────────────────────── answers from the phone ─────────────────────────────

  /// Who is signed in, for the access cookie it was read with.
  (String, Future<J>)? _who;

  Future<J?> _me(RequestOptions o) async {
    final cookie = demo._cookie(o, 'fmd_access');
    if (cookie == null) return null;
    if (_who case (final c, final me) when c == cookie) return me;
    final me = _call(o, 'GET', '/auth/me').then((me) => _mirror(me as J));
    _who = (cookie, me); // requests side by side share one answer
    try {
      return await me;
    } catch (_) {
      _who = null;
      rethrow;
    }
  }

  /// The real account as the on-phone answers know it: what only they keep (cover, membership) stays.
  J _mirror(J me) {
    var a = demo._accounts.where((a) => a['id'] == me['id']).firstOrNull;
    if (a == null) demo._accounts.add(a = <String, dynamic>{});
    return a..addAll({
      for (final MapEntry(:key, :value) in me.entries)
        if (key != 'workspaces') key: value,
    });
  }

  Future<ResponseBody> _phone(RequestOptions o, List<String> seg) async {
    final me = await _me(o);
    // Dentists saved or followed here are real ones: the on-phone answers need their names.
    if (me != null) {
      final ids = seg.length > 2 && const ['saved-dentists', 'creators'].contains(seg[1])
          ? [seg[2]]
          : const ['saved-dentists', 'following'].contains(seg.last)
          ? [
              ...demo._listFor('saved_dentists', me['id'] as String),
              ...demo._listFor('following', me['id'] as String),
            ].cast<String>()
          : const <String>[];
      await Future.wait([for (final id in ids) _remember(o, id)]);
    }
    if (me != null) o.extra['fmd_account'] = me['id'];
    return demo.fetch(o, null, null);
  }

  Future<Object?> _phoneJson(RequestOptions o, List<String> seg) async =>
      jsonDecode(await utf8.decodeStream((await _phone(o, seg)).stream));

  Future<void> _remember(RequestOptions o, String id) async {
    if (!id.startsWith('FMD-D-') || demo.data.cards.containsKey(id)) return;
    try {
      demo.data.cards[id] = await _call(o, 'GET', '/providers/$id') as J;
    } on _Answered {
      // no longer listed: it just isn't shown
    }
  }

  static bool _isMe(String m, List<String> seg) => switch ((m, seg)) {
    ('GET', ['auth', 'me']) || ('PATCH', ['me']) || (_, ['me', 'photo']) when m != 'GET' || seg[0] == 'auth' => true,
    _ => false,
  };

  /// The account as the server sent it, plus the cover and membership kept on the phone.
  Future<ResponseBody> _withExtras(ResponseBody r) async {
    final me = jsonDecode(await utf8.decodeStream(r.stream)) as J;
    final a = _mirror(me);
    return _json({...me, 'cover': a['cover'], 'membership': a['membership']}, r.statusCode);
  }

  // ───────────────────────────── finding a time ─────────────────────────────

  static DateTime _india([DateTime? t]) => (t ?? DateTime.now()).toUtc().add(const Duration(hours: 5, minutes: 30));
  static String _date(DateTime t) => t.toIso8601String().substring(0, 10);
  static String _time(DateTime t) => t.toIso8601String().substring(11, 16);

  Future<List<J>> _availability(RequestOptions o, String id) async => objs(
    ((await _call(o, 'GET', '/providers/$id/availability', query: {'start': _date(_india()), 'days': '7'}))
        as J)['times'],
  );

  Future<J> _clinic(RequestOptions o, String id) async => await _call(o, 'GET', '/public/clinics/$id') as J;

  static String _address(J c) =>
      [c['address_line1'], c['address_line2'], c['landmark']].whereType<String>().where((s) => s.isNotEmpty).join(', ');
  static int? _fee(J c) =>
      objs(c['treatments']).where((t) => t['code'] == 'consultation').firstOrNull?['fee_min'] as int?;

  /// {'1': [[open, close], …], …} from the server's rows (weekday 0 = Monday, HH:mm:ss).
  static J _hours(List<J> rows, String from, String to) {
    final h = <String, dynamic>{for (var d = 1; d <= 7; d++) '$d': null};
    for (final r in rows) {
      ((h['${(r['weekday'] as int) + 1}'] ??= <dynamic>[]) as List).add([
        for (final k in [from, to]) (r[k] as String).substring(0, 5),
      ]);
    }
    return h;
  }

  J _venue(J c, List<J>? weekly) => {
    'id': c['id'],
    'name': c['name'],
    'area': c['locality'] ?? '',
    'address': _address(c),
    'city': c['city'],
    'distance_km': null,
    'fee': _fee(c),
    'pay_online': c['pay_online'] == true,
    'tags': [for (final f in objs(c['facilities'])) f['name']],
    'timing': demo._timing(
      weekly == null || weekly.isEmpty ? _hours(objs(c['hours']), 'opens', 'closes') : _hours(weekly, 'starts', 'ends'),
    ),
  };

  Future<List<J>> _venues(RequestOptions o, String id) async {
    final d = await _call(o, 'GET', '/providers/$id') as J;
    final clinics = objs(d['clinics']);
    if (clinics.isEmpty) return [];
    final times = await _availability(o, id);
    return Future.wait([
      for (final c in clinics)
        () async {
          final t = times.where((t) => (t['clinic'] as J)['id'] == c['id']).firstOrNull;
          return _venue(await _clinic(o, c['id'] as String), t == null ? null : objs(t['weekly']));
        }(),
    ]);
  }

  /// A week of free times, per clinic. The server lists only free ones, so none are shown as full.
  Future<List<J>> _days(RequestOptions o, String id) async {
    final times = await _availability(o, id);
    final venues = await Future.wait([
      for (final t in times) _clinic(o, (t['clinic'] as J)['id'] as String).then((c) => _venue(c, objs(t['weekly']))),
    ]);
    final days = <String, List<J>>{};
    for (final (i, t) in times.indexed) {
      final byDay = <String, List<J>>{};
      for (final s in strs(t['slots'])) {
        final at = _india(DateTime.parse(s));
        (byDay[_date(at)] ??= []).add({'time': _time(at), 'state': 'open'});
      }
      byDay.forEach((d, slots) => (days[d] ??= []).add({...venues[i], 'slots': slots}));
    }
    return [
      for (final d in days.keys.toList()..sort())
        {
          'date': d,
          'slots': {
            for (final v in days[d]!)
              for (final s in objs(v['slots'])) s['time'] as String,
          }.toList()..sort(),
          'venues': days[d],
        },
    ];
  }

  Future<J> _firstClinic(RequestOptions o, String id) async {
    final d = await _call(o, 'GET', '/providers/$id') as J;
    final first = objs(d['clinics']).firstOrNull;
    if (first == null) _notFound('No clinic listed');
    final c = await _clinic(o, first['id'] as String);
    final h = _hours(objs(c['hours']), 'opens', 'closes');
    return {
      'name': c['name'],
      'address': _address(c),
      'area': c['locality'] ?? '',
      'city': c['city'],
      'pincode': c['postal_code'] ?? '',
      'hours': {
        for (final MapEntry(:key, :value) in h.entries)
          key: value == null ? null : (value as List).expand((x) => x as List).toList(),
      },
    };
  }

  /// Search, with each dentist's next free time. The server can't filter by area or by "free today", so those two read
  /// every page.
  // ponytail: at most 10 pages, and next times only for dentists with a clinic; move both to the server when it grows.
  Future<J> _search(RequestOptions o, Map<String, String> q) async {
    final area = q['area'] ?? '', today = q['available'] == 'today';
    final base = {...q}
      ..remove('area')
      ..remove('available');
    final page = await _call(o, 'GET', '/providers', query: {...base}) as J;
    if (area.isEmpty && !today) {
      return {
        ...page,
        'items': await Future.wait([for (final c in objs(page['items'])) _withNext(o, c)]),
      };
    }
    final near = [
      for (final c in await _allCards(o, base))
        if (c['clinic'] is J && (area.isEmpty || _areaOf(c['clinic'] as J) == area)) c,
    ];
    final day = _date(_india());
    final kept = [
      for (final c in await Future.wait([for (final c in near) _withNext(o, c)]))
        if (!today || (c['next_slot'] as J?)?['date'] == day) c,
    ];
    final n = int.tryParse(q['page'] ?? '1') ?? 1;
    return {
      ...page,
      'items': kept.skip((n - 1) * 20).take(20).toList(),
      'total': kept.length,
      'page': n,
      'pages': (kept.length / 20).ceil(),
    };
  }

  Future<List<J>> _allCards(RequestOptions o, Map<String, String> q) async {
    final first = await _call(o, 'GET', '/providers', query: {...q, 'page': '1'}) as J;
    final rest = await Future.wait([
      for (var p = 2; p <= min(first['pages'] as int, 10); p++)
        _call(o, 'GET', '/providers', query: {...q, 'page': '$p'}),
    ]);
    return [...objs(first['items']), for (final r in rest) ...objs((r as J)['items'])];
  }

  static String _areaOf(J clinic) => (clinic['locality'] ?? clinic['city']) as String;

  Future<List<String>> _areas(RequestOptions o) async => {
    for (final c in await _allCards(o, {}))
      if (c['clinic'] is J) _areaOf(c['clinic'] as J),
  }.toList()..sort();

  Future<J> _withNext(RequestOptions o, J card) async {
    if (card['clinic'] == null) return card;
    try {
      final slots = [for (final t in await _availability(o, card['public_id'] as String)) ...strs(t['slots'])]..sort();
      if (slots.isEmpty) return card;
      final at = _india(DateTime.parse(slots.first));
      return {
        ...card,
        'next_slot': {'date': _date(at), 'time': _time(at)},
      };
    } on _Answered {
      return card; // the card is still right without it
    }
  }

  // ───────────────────────────── visits ─────────────────────────────

  static const _forVisit = 'Visit for: ';
  static const _reasons = {'cleaning': 'Teeth cleaning', 'followup': 'Follow-up visit', 'treatment': 'Treatment visit'};

  /// Everything clinics hold for this person's mobile. An unverified mobile (403) has none.
  Future<List<J>> _held(RequestOptions o) async {
    try {
      return objs((await _call(o, 'GET', '/me/dental-records') as J)['records']);
    } on _Answered catch (e) {
      if (e.status == 403) return const [];
      rethrow;
    }
  }

  Future<List<(J, J)>> _bills(RequestOptions o) async => [
    for (final c in await _held(o))
      for (final b in objs(c['bills'])) (c, b),
  ];

  /// Visits asked for in the app, then those the clinic's desk booked.
  Future<List<J>> _visits(RequestOptions o) async {
    final both = await Future.wait<dynamic>([_call(o, 'GET', '/me/appointments'), _held(o)]);
    final held = objs(both[1]);
    final asked = objs(both[0]);
    final ids = {for (final a in asked) a['id']};
    final rows = <(J, String)>[
      for (final a in asked) (a, (a['clinic'] as J)['id'] as String),
      for (final c in held)
        for (final v in objs(c['visits']))
          if (!ids.contains(v['id']))
            ({...v, 'can_cancel': false, 'clinic': c['clinic'], 'at_desk': true}, c['clinic_id'] as String),
    ];
    final clinics = <String, J?>{};
    await Future.wait([
      for (final id in {for (final r in rows) r.$2})
        () async {
          try {
            clinics[id] = await _clinic(o, id);
          } on _Answered {
            clinics[id] = null; // no longer listed
          }
        }(),
    ]);
    final bills = {
      for (final c in held)
        for (final b in objs(c['bills']))
          if (b['appointment_id'] != null) b['appointment_id']: {...b, 'pay_online': c['pay_online']},
    };
    return [for (final (a, id) in rows) _visitRead(a, clinics[id], bills[a['id']])]
      ..sort((a, b) => '${a['date']}${a['time']}'.compareTo('${b['date']}${b['time']}'));
  }

  Future<J> _visit(RequestOptions o, String id) async =>
      (await _visits(o)).firstWhere((a) => a['id'] == id, orElse: () => _notFound('Appointment not found'));

  J _visitRead(J a, J? clinic, J? bill) {
    final at = _india(DateTime.parse(a['starts_at'] as String));
    final held = a['clinic'] as J;
    var note = a['note'] as String?;
    var reason = a['at_desk'] == true ? a['treatment'] as String? ?? 'Visit' : 'consultation';
    for (final MapEntry(:key, :value) in _reasons.entries) {
      if (note?.startsWith('$_forVisit$value') ?? false) {
        reason = key;
        note = note!.substring('$_forVisit$value'.length).replaceFirst(RegExp(r'^\.\s*'), '');
      }
    }
    final fee = clinic == null ? null : _fee(clinic);
    final paid = a['payment'] as J?;
    final percent = paid?['refund_percent'] as int? ?? 0;
    return {
      'id': a['id'],
      // A server without the change route names the dentist only; the clinic's page has their public id.
      'public_id':
          a['dentist_id'] ??
          objs(clinic?['dentists']).where((d) => d['name'] == a['dentist_name']).firstOrNull?['public_id'] ??
          '',
      'dentist_name': a['dentist_name'],
      'date': _date(at),
      'time': _time(at),
      'reason': reason,
      'note': note == null || note.isEmpty ? null : note,
      'clinic_name': held['name'],
      'clinic_area': clinic?['locality'] ?? held['city'],
      'clinic_address': held['address'],
      'status': a['status'] == 'booked' ? 'confirmed' : a['status'],
      'booking_ref': 'FMD-A-${(a['id'] as String).replaceAll('-', '').substring(26).toUpperCase()}',
      'fee': paid == null ? fee ?? 0 : _rupees(paid['amount_paise'] as int),
      'events': [
        if (a['created_at'] != null) {'at': a['created_at'], 'kind': 'requested', 'note': null},
        if (a['confirmed_at'] != null)
          {'at': a['confirmed_at'], 'kind': 'confirmed', 'note': 'Confirmed by the clinic'},
        if (a['cancelled_at'] != null) {'at': a['cancelled_at'], 'kind': 'cancelled', 'note': a['cancel_reason']},
        if (paid?['paid_at'] != null)
          {
            'at': paid!['paid_at'],
            'kind': 'paid',
            'note': '₹${_rupees(paid['amount_paise'] as int)} paid by ${_payMethod(paid['method'])}',
          },
      ]..sort((x, y) => DateTime.parse(x['at'] as String).compareTo(DateTime.parse(y['at'] as String))),
      'created_at': a['created_at'],
      // The bill includes the consultation, unless that was paid ahead.
      'payment': paid?['paid_at'] != null
          ? _feePaid(a, paid!)
          : bill == null
          ? {'status': 'pay_at_clinic', 'amount': fee ?? 0, 'can_pay': paid?['can_pay'] == true}
          : null,
      if (paid?['paid_at'] != null)
        'policy': {
          'percent': percent,
          'text': switch (percent) {
            100 => 'Free cancellation: full refund',
            0 => 'Within 4 hours: no refund',
            _ => 'Within 24 hours: $percent% is refunded',
          },
          'refund_amount': _rupees((paid!['amount_paise'] as int) * percent ~/ 100).toInt(),
        },
      'bill': bill == null ? null : _billRead(bill),
      'can_edit': a['can_cancel'] == true && a['created_at'] != null, // only the newer server can change a note
      'can_cancel': a['can_cancel'],
    };
  }

  static num _rupees(int paise) => paise % 100 == 0 ? paise ~/ 100 : paise / 100;

  /// What makes up a bill: the lines as charged, then what changed the total. They add up to total less credit notes.
  static List<J> _billLines(J b) => [
    for (final l in objs(b['lines']))
      {'name': l['description'], 'amount': _rupees((l['unit_fee_paise'] as int) * (l['qty'] as int))},
    for (final (name, paise) in [
      ('Discount', -(b['discount_paise'] as int)),
      ('GST', b['gst_paise'] as int),
      ('Credit note', -(b['credited_paise'] as int)),
    ])
      if (paise != 0) {'name': name, 'amount': _rupees(paise)},
  ];

  /// Money the clinic kept: paid, less what it handed back.
  static int _kept(J b) => (b['paid_paise'] as int) - (b['refunded_paise'] as int);

  J _billRead(J b) => {
    'items': [
      ..._billLines(b),
      if ((b['balance_paise'] as int) > 0 && _kept(b) != 0) {'name': 'Already paid', 'amount': _rupees(-_kept(b))},
    ],
    'subtotal': _rupees(b['subtotal_paise'] as int),
    'credit': 0,
    'total': _rupees(
      (b['balance_paise'] as int) > 0
          ? b['balance_paise'] as int
          : (b['total_paise'] as int) - (b['credited_paise'] as int),
    ),
    'status': (b['balance_paise'] as int) > 0 ? 'unpaid' : 'paid',
    'order_id': b['id'],
    'method': _mode(b),
    'note': b['note'] ?? '',
    'can_pay': b['pay_online'] == true,
  };

  static const _payMethods = {
    'upi': 'UPI',
    'card': 'Card',
    'netbanking': 'Netbanking',
    'wallet': 'Wallet',
    'emi': 'EMI',
  };
  static String _payMethod(Object? m) => _payMethods[m] ?? 'online payment';

  static String _feeStatus(J p) => switch (p['refunded_paise'] as int) {
    0 => 'paid',
    final r when r >= (p['amount_paise'] as int) => 'refunded',
    _ => 'partially_refunded',
  };

  J? _feeRefund(J a, J p) {
    final back = p['refunded_paise'] as int;
    if (back == 0) return null;
    return {
      'id': p['id'],
      'amount': _rupees(back).toInt(),
      'percent': (back * 100 / (p['amount_paise'] as int)).round(),
      'status': 'processed',
      'reason': 'Visit cancelled',
      'created_at': a['cancelled_at'] ?? p['paid_at'],
      'eta': 'It reaches you the way you paid (${_payMethod(p['method'])}) in 5 to 7 working days.',
    };
  }

  J _feePaid(J a, J p) => {
    'status': _feeStatus(p),
    'amount': _rupees(p['amount_paise'] as int),
    'order_id': p['id'],
    'payment_id': p['payment_id'],
    'method': _payMethod(p['method']),
    'paid_at': p['paid_at'],
    'refund': _feeRefund(a, p),
    'can_pay': false,
  };

  static const _modes = {
    'upi': 'UPI',
    'card': 'Card',
    'cash': 'Cash',
    'bank': 'Bank transfer',
    'insurance': 'Insurance',
    'emi': 'EMI',
    'advance': 'Advance',
  };
  static String? _mode(J bill) {
    final mode = objs(bill['payments']).lastOrNull?['mode'] as String?;
    return _modes[mode] ?? mode;
  }

  J _paymentRow(J c, J b) => {
    'order_id': b['id'],
    'receipt_no': objs(b['payments']).lastOrNull?['receipt_number'] ?? b['invoice_number'],
    'kind': 'treatment',
    'description': 'Treatment bill · ${(c['clinic'] as J)['name']}',
    'amount': _rupees(b['paid_paise'] as int),
    'status': (b['refunded_paise'] as int) > 0 ? 'partially_refunded' : 'paid',
    'method_label': _mode(b),
    'paid_at': objs(b['payments']).lastOrNull?['received_at'],
    'refunded': _rupees(b['refunded_paise'] as int),
  };

  J _receipt(J c, J b) => {
    ..._paymentRow(c, b),
    'ref_id': b['appointment_id'] ?? b['id'],
    'payment_id': objs(b['payments']).lastOrNull?['reference'],
    'breakdown': [
      for (final i in _billLines(b)) {'label': i['name'], 'amount': i['amount']},
      if ((b['refunded_paise'] as int) > 0) {'label': 'Handed back', 'amount': _rupees(b['refunded_paise'] as int)},
      if ((b['balance_paise'] as int) > 0) {'label': 'Still to pay', 'amount': -_rupees(b['balance_paise'] as int)},
    ],
    'method': objs(b['payments']).lastOrNull?['mode'],
    'created_at': b['created_at'],
    'refunds': <J>[],
    'emi': null,
    'meta': {'clinic': (c['clinic'] as J)['name']},
    'billed_to': {'name': b['patient_name'], 'phone': b['patient_phone'] ?? ''},
    'emi_offer': {'min_amount': 0, 'eligible': false, 'plans': <J>[]},
  };

  // ───────────────────────────── paying online ─────────────────────────────

  /// Visits whose consultation fee was paid online, with that payment.
  Future<List<(J, J)>> _paidFees(RequestOptions o) async => [
    for (final a in objs(await _call(o, 'GET', '/me/appointments')))
      if (a['payment'] case final J p when p['paid_at'] != null) (a, p),
  ];

  J _feeRow(J a, J p) => {
    'order_id': p['id'],
    'receipt_no': p['receipt_number'],
    'kind': 'consultation',
    'description': 'Consultation with ${rules.drName('${a['dentist_name']}')}',
    'amount': _rupees(p['amount_paise'] as int),
    'status': _feeStatus(p),
    'method_label': _payMethod(p['method']),
    'paid_at': p['paid_at'],
    'refunded': _rupees(p['refunded_paise'] as int),
  };

  Future<J> _feeReceipt(RequestOptions o, J a, J p) async {
    final at = _india(DateTime.parse(a['starts_at'] as String));
    return {
      ..._feeRow(a, p),
      'ref_id': a['id'],
      'payment_id': p['payment_id'],
      'breakdown': [
        {'label': 'Consultation fee', 'amount': _rupees(p['amount_paise'] as int)},
      ],
      'method': p['method'],
      'created_at': p['paid_at'],
      'refunds': [?_feeRefund(a, p)],
      'emi': null,
      'meta': {
        'dentist': a['dentist_name'],
        'clinic': (a['clinic'] as J)['name'],
        'date': _date(at),
        'time': _time(at),
      },
      'billed_to': {'name': a['patient_name'], 'phone': (await _me(o))?['phone'] ?? ''},
      'emi_offer': {'min_amount': 0, 'eligible': false, 'plans': <J>[]},
    };
  }

  /// The server's stand-in for Razorpay (its `log` provider, development only): no money moves, and it trusts
  /// payments signed with this published secret. A server with real Razorpay keys sends another key.
  static const _testKey = 'rzp_test_log', _testSecret = 'log-checkout-secret';

  bool _isServerOrder(Object? id) => demo._orders.any((x) => x['order_id'] == id && x['server_payment'] != null);

  /// The server makes the order and decides the amount; the demo's checkout screens then run on it.
  Future<J> _order(RequestOptions o, String kind, String ref) async {
    final visit = (await _visits(o)).where((a) => a['id'] == ref).firstOrNull;
    if (visit == null) _notFound('Appointment not found');
    final bill = visit['bill'] as J?;
    if (kind == 'treatment' && bill == null) _notFound('There is no bill to pay.');
    final co = await _call(
      o,
      'POST',
      kind == 'treatment' ? '/me/bills/${bill!['order_id']}/pay' : '/me/appointments/$ref/pay',
      body: {},
    ) as J;
    // Never a pretend payment against a real key. ponytail: real money needs Razorpay's own checkout (their Flutter
    // plugin) opened here with key, account_id and order_id; add it when the partner keys exist.
    if (co['key'] != _testKey) _conflict('Paying in the app opens with the next update. Please pay at the clinic.');
    final me = (await _me(o))!;
    demo._orderList.removeWhere((x) => (x as J)['ref_id'] == ref && x['kind'] == kind && x['status'] == 'created');
    final order = <String, dynamic>{
      'order_id': co['order_id'],
      'server_payment': co['online_payment_id'],
      'user_id': me['id'],
      'kind': kind,
      'ref_id': ref,
      'description': kind == 'treatment'
          ? 'Treatment bill · ${co['clinic_name']}'
          : 'Consultation with ${rules.drName('${visit['dentist_name']}')}',
      'amount': _rupees(co['amount_paise'] as int),
      'currency': 'INR',
      'breakdown': [
        if (kind == 'treatment')
          for (final i in objs(bill!['items'])) {'label': i['name'], 'amount': i['amount']}
        else ...[
          {'label': 'Consultation fee', 'amount': _rupees(co['amount_paise'] as int)},
          {'label': 'FMD booking fee', 'amount': 0},
        ],
      ],
      'status': 'created',
      'created_at': demo._now(),
      'attempts': <dynamic>[],
      'refunds': <dynamic>[],
      'meta': {
        'dentist': visit['dentist_name'],
        'clinic': visit['clinic_name'],
        'date': visit['date'],
        'time': visit['time'],
      },
      'billed_to': {'name': me['full_name'], 'phone': me['phone'] ?? ''},
    };
    demo._orderList.add(order);
    return demo._orderRead(order);
  }

  /// The checkout's proof goes to the server, and only its answer makes the order paid.
  Future<J> _confirm(RequestOptions o, J b) async {
    final id = '${b['razorpay_order_id']}', proof = '${b['razorpay_payment_id']}';
    final order = demo._orders.firstWhere((x) => x['order_id'] == id);
    final a = objs(order['attempts']).where((a) => a['payment_id'] == proof).firstOrNull;
    if (a == null || b['razorpay_signature'] != demo._sign(id, proof)) {
      _bad('Payment verification failed: the signature does not match. You have not been charged.');
    }
    // The test server reads the method from the payment's id.
    final pay = 'pay_${a['method']}_${proof.split('-').last}';
    final r = await _call(
      o,
      'POST',
      '/me/payments/${order['server_payment']}/confirm',
      body: {
        'order_id': id,
        'payment_id': pay,
        'signature': Hmac(sha256, utf8.encode(_testSecret)).convert(utf8.encode('$id|$pay')).toString(),
      },
    ) as J;
    if (r['status'] != 'paid') _conflict("This payment isn't confirmed yet. Check again in a minute.");
    a['status'] = 'captured';
    order.addAll({
      'status': 'paid',
      'payment_id': pay,
      'method': a['method'],
      'method_label': a['label'],
      'emi': a['emi'],
      'paid_at': demo._now(),
    });
    if (order['kind'] == 'treatment') {
      final bill = [
        for (final (_, x) in await _bills(o))
          if (x['id'] == r['bill_id']) x,
      ].firstOrNull;
      order['receipt_no'] = objs(bill?['payments']).lastOrNull?['receipt_number'];
    } else {
      final fee = [
        for (final (v, p) in await _paidFees(o))
          if (v['id'] == order['ref_id']) p,
      ].firstOrNull;
      order['receipt_no'] = fee?['receipt_number'];
    }
    return demo._orderRead(order);
  }

  // ───────────────────────────── asking and moving ─────────────────────────────

  Future<J> _ask(RequestOptions o, {required String clinic, required J body}) async =>
      await _call(o, 'POST', '/public/clinics/$clinic/appointment-requests', body: body) as J;

  /// The server has a note but no visit type for patients: the type leads the note.
  static String _noteFor(Object? reason, Object? note) {
    final purpose = _reasons[reason], said = '${note ?? ''}'.trim();
    return [if (purpose != null) '$_forVisit$purpose', if (said.isNotEmpty) said].join('. ');
  }

  Future<J> _edit(RequestOptions o, String id, J b) async {
    final was = await _visit(o, id);
    final now = {...was, ...b};
    await _call(o, 'PATCH', '/me/appointments/$id', body: {'note': _noteFor(now['reason'], now['note'])});
    return _visit(o, id);
  }

  Future<J> _book(RequestOptions o, J b) async {
    final clinic = b['clinic_id'] as String?;
    if (clinic == null) _bad('Pick a clinic and a time.');
    final text = _noteFor(b['reason'], b['note']);
    final a = await _ask(
      o,
      clinic: clinic,
      body: {
        'dentist_id': b['public_id'],
        'starts_at': '${b['date']}T${b['time']}:00+05:30',
        if (text.isNotEmpty) 'note': text,
        'consent': true, // the review step says what the clinic gets
      },
    );
    return _visit(o, a['id'] as String);
  }

  /// The server moves a visit within its clinic. To another clinic (or on a server without that route yet): ask for the
  /// new time first, and let the old one go only once that is held.
  Future<J> _move(RequestOptions o, String id, J b) async {
    final old = objs(await _call(o, 'GET', '/me/appointments')).where((a) => a['id'] == id).firstOrNull;
    if (old == null) _notFound('Appointment not found');
    if (old['can_cancel'] != true) _conflict("This visit can't be changed here any more. Call the clinic.");
    final clinic = (b['clinic_id'] ?? (old['clinic'] as J)['id']) as String;
    final startsAt = '${b['date']}T${b['time']}:00+05:30';
    if (old['created_at'] != null && clinic == (old['clinic'] as J)['id']) {
      await _call(o, 'PATCH', '/me/appointments/$id', body: {'starts_at': startsAt});
      return _visit(o, id);
    }
    final seen = await _visit(o, id);
    final next = await _ask(
      o,
      clinic: clinic,
      body: {
        'dentist_id': seen['public_id'],
        'starts_at': startsAt,
        if (old['note'] != null) 'note': old['note'],
        'consent': true,
      },
    );
    await _call(o, 'POST', '/me/appointments/$id/cancel');
    return _visit(o, next['id'] as String);
  }

  // ───────────────────────────── records ─────────────────────────────

  static const _fileTypes = {
    'xray': 'xray',
    'photo': 'photo',
    'report': 'report',
    'lab_report': 'report',
    'prescription': 'prescription',
    'consent': 'other',
    'referral': 'report',
  };

  /// X-rays, reports and photos clinics have shared.
  Future<List<J>> _clinicFiles(RequestOptions o) async => [
    for (final c in await _held(o))
      for (final d in objs(c['documents']))
        {
          'id': d['id'],
          'title': d['title'],
          'type': _fileTypes[d['kind']] ?? 'other',
          'date': d['taken_on'] ?? (d['created_at'] as String).substring(0, 10),
          'clinic': (c['clinic'] as J)['name'],
          'dentist': null,
          'note': null,
          'source': 'clinic',
          'mime': d['content_type'],
          'size': 0,
          'shared': false,
        },
  ];
}

/// The server's own refusal, passed on as it is.
class _Answered implements Exception {
  _Answered(this.status, this.body);
  final int status;
  final Object? body;
}
