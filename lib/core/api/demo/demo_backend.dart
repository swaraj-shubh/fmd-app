// A stand-in for main-websie/server, answering the endpoints in docs/apis.md with the backend's response
// shapes, rules, messages and status codes, from the demo data in data/. It plugs into the real ApiClient
// as its HTTP adapter, so cookies, refresh, error mapping and every repository run exactly as against the
// real API. Switch with FMD_DATA (lib/app/config.dart). FMD Admin endpoints are not served (web-only).
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../../models/json.dart';
import '../../rules/rules.dart' as rules;
import 'assistant_script.dart';
import 'demo_data.dart';

part 'demo_business.dart';
part 'demo_clinic_ops.dart';
part 'demo_edge.dart';
part 'demo_payments.dart';
part 'demo_explore.dart';
part 'demo_jobs.dart';
part 'demo_notifications.dart';
part 'demo_records.dart';
part 'demo_tools.dart';
part 'demo_venues.dart';
part 'union_backend.dart';
part 'union_explore.dart';

/// The demo's answer: status, JSON body (or raw bytes), cookies to set.
class _Res {
  _Res(this.status, [this.body, this.cookies = const []]);
  final int status;
  final Object? body;
  final List<String> cookies;
}

class _Fail implements Exception {
  _Fail(this.status, this.code, this.message);
  final int status;
  final String code, message;
}

Never _bad(String m) => throw _Fail(400, 'bad_request', m);
Never _unauth(String m) => throw _Fail(401, 'unauthorized', m);
Never _forbid(String m) => throw _Fail(403, 'forbidden', m);
Never _notFound(String m) => throw _Fail(404, 'not_found', m);
Never _conflict(String m) => throw _Fail(409, 'conflict', m);
Never _tooMany(String m) => throw _Fail(429, 'too_many_requests', m);

/// A 422 the way FastAPI words a model_validator error.
Never _invalid(String m) => throw _Fail(422, 'validation', m);

const _invalidOtp = 'That OTP is wrong or has expired. Request a new one.';
const _phoneTaken = 'An account with this mobile number already exists. Sign in instead.';
const _noAccount = 'No FMD account uses this mobile number. Register instead.';
const _badLogin = 'Incorrect mobile number, email or password';
const _emailTaken = 'This email is already in use by another account.';
const _locked = 'Your documents are with our team. You can change them if we ask.';
const _claimed =
    'This registration number is already verified or under review on another FMD account. '
    "If it's yours, contact FMD support and we'll look into it.";

class DemoBackend implements HttpClientAdapter {
  DemoBackend(this.data, this.db, {this.latency = const Duration(milliseconds: 350), this.asset});

  /// Reads a bundled binary file (seeded profile photos).
  final Future<Uint8List> Function(String path)? asset;

  final DemoData data;
  final DemoDb db;
  final Duration latency;
  final _rand = Random();

  Future<void> reset() => db.reset(data.seed);

  J get _s => db.state;
  List<J> get _accounts => objs(_s['accounts']);
  List<J> get _clinics => objs(_s['clinics']);
  J get _sessions => _s['sessions'] as J;
  String get _otp => _s['otp'] as String;
  String get _password => _s['password'] as String;
  String _now() => DateTime.now().toUtc().toIso8601String();
  String _today() => DateTime.now().toIso8601String().substring(0, 10);
  String _id(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(999)}';

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    await Future<void>.delayed(latency);
    final path = o.uri.path.replaceFirst(RegExp(r'^/api/v1'), '');
    _Res r;
    try {
      r = await _route(o.method.toUpperCase(), path, o);
      await db.save();
    } on _Fail catch (e) {
      r = _Res(
        e.status,
        e.code == 'validation'
            ? {
                'detail': [
                  {
                    'loc': ['body'],
                    'msg': 'Value error, ${e.message}',
                    'type': 'value_error',
                  },
                ],
              }
            : {
                'error': {'code': e.code, 'message': e.message},
              },
      );
    } catch (e, st) {
      // A bug in the demo itself: answer 500 like the server would. Debug builds only print it.
      assert(() {
        debugPrint('demo $path: ${e.runtimeType}\n$st');
        return true;
      }());
      r = _Res(500);
    }
    final headers = <String, List<String>>{if (r.cookies.isNotEmpty) 'set-cookie': r.cookies};
    if (r.body is Uint8List) {
      return ResponseBody.fromBytes(
        r.body! as Uint8List,
        r.status,
        headers: {
          ...headers,
          'content-type': ['image/jpeg'],
        },
      );
    }
    return ResponseBody.fromString(
      r.body == null ? '' : jsonEncode(r.body),
      r.status,
      headers: {
        ...headers,
        'content-type': ['application/json'],
      },
    );
  }

  // ───────────────────────────── request helpers ─────────────────────────────

  J _body(RequestOptions o) => o.data is Map ? Map<String, dynamic>.from(o.data as Map) : <String, dynamic>{};

  String? _cookie(RequestOptions o, String name) {
    final raw = '${o.headers['cookie'] ?? o.headers['Cookie'] ?? ''}';
    for (final part in raw.split(';')) {
      final kv = part.trim().split('=');
      if (kv.length == 2 && kv[0] == name) return kv[1];
    }
    return null;
  }

  /// The signed-in user for this request, or 401 "Not authenticated" (which makes the client refresh).
  J _auth(RequestOptions o) {
    // Set by [UnionBackend]: the real server signed this person in.
    if (o.extra['fmd_account'] case final String id) return _accounts.firstWhere((a) => a['id'] == id);
    final sid = _cookie(o, 'fmd_access');
    final sess = sid == null ? null : _sessions[sid] as J?;
    if (sess == null) _unauth('Not authenticated');
    sess['last_seen_at'] = _now();
    return _accounts.firstWhere((a) => a['id'] == sess['user_id'], orElse: () => _unauth('Not authenticated'));
  }

  List<String> _startSession(J user, String method, RequestOptions o) {
    _sessions.remove(_cookie(o, 'fmd_access')); // signing in again replaces this device's session
    final sid = _id('s');
    if (method != 'signup') {
      _notify(
        user['id'],
        'security',
        'New sign-in to your account',
        "If this wasn't you, change your password and sign out other devices.",
        '/account/settings?tab=security',
      );
    }
    _sessions[sid] = {
      'user_id': user['id'],
      'created_at': _now(),
      'last_seen_at': _now(),
      'auth_method': method,
      'ip': '203.0.113.10', // a documentation address
      'user_agent': '${o.headers['user-agent'] ?? ''}',
    };
    return _sessionCookies(sid);
  }

  List<String> _sessionCookies(String sid) => [
    'fmd_access=$sid; Path=/; Max-Age=840; HttpOnly',
    'fmd_refresh=r$sid; Path=/; Max-Age=5184000; HttpOnly',
  ];
  static const _clearCookies = ['fmd_access=; Path=/; Max-Age=0', 'fmd_refresh=; Path=/; Max-Age=0'];

  J? _byPhone(String phone) => _accounts.where((a) => a['phone'] == phone).firstOrNull;
  J? _byVerifiedEmail(String email) =>
      _accounts.where((a) => a['email'] == email && a['email_verified'] == true).firstOrNull;

  /// "98765 43210" / "+91 98765-43210" / "+44 7911 123456" → E.164, as the server's validate_phone
  /// (a valid number from one of the 50 accepted countries).
  String _phone(String raw) {
    if (rules.phoneProblem(raw) != null) {
      _invalid('Enter a valid mobile number. For a number outside India, start with + and the country code.');
    }
    return rules.toPhone(raw);
  }

  /// OTP send limit: once every 30 s per destination (otp_service.py).
  void _sendCode(String dest) {
    final sent = (_s['otps'] as J)[dest] as String?;
    if (sent != null && DateTime.now().difference(DateTime.parse(sent)).inSeconds < 30) {
      _tooMany('Please wait 30 seconds before requesting another OTP.');
    }
    (_s['otps'] as J)[dest] = _now();
  }

  void _checkCode(String? code) {
    if (code != _otp) _unauth(_invalidOtp);
  }

  String? _passwordProblem(String? p) {
    p ??= '';
    if (p.length < 8 || p.length > 128) return 'Password must be 8 to 128 characters.';
    final missing = [
      for (final (re, label) in [
        ('[a-z]', 'a lowercase letter'),
        ('[A-Z]', 'an uppercase letter'),
        ('[0-9]', 'a number'),
        ('[^A-Za-z0-9]', 'a special character'),
      ])
        if (!RegExp(re).hasMatch(p)) label,
    ];
    return missing.isEmpty ? null : 'Password must include ${missing.join(', ')}.';
  }

  // ───────────────────────────── photos ─────────────────────────────

  /// What the public API puts in photo_url. The app renders `asset:` and `data:` URLs locally
  /// (publicPhoto); the real API returns /providers/{id}/photo paths.
  String? _publicPhotoUrl(J a) {
    final photo = a['photo'] as String?;
    if (photo == null) return null;
    return a['photo_data'] != null ? 'data:image/jpeg;base64,${a['photo_data']}' : 'asset:data/photos/$photo.jpg';
  }

  Future<Uint8List?> _photoBytes(J a) async {
    if (a['photo'] == null) return null;
    if (a['photo_data'] != null) return base64Decode(a['photo_data'] as String);
    return asset?.call('data/photos/${a['photo']}.jpg');
  }

  // ───────────────────────────── read models ─────────────────────────────

  String _label(String kind, J item) {
    final code = item['code'] as String?;
    if (code != null) {
      final list = kind == 'practice_area' ? data.practiceAreas : data.treatmentNames;
      return list[code] ?? code;
    }
    return item['title'] as String? ?? '';
  }

  J _itemRead(String kind, J i) => {
    'id': i['id'],
    'kind': kind,
    'code': i['code'],
    'label': _label(kind, i),
    'title': i['title'],
    'organisation': i['organisation'],
    'city': i['city'],
    'start_year': i['start_year'],
    'end_year': i['end_year'],
    'hidden_reason': i['hidden_reason'],
  };

  ({int? years, int? specialist}) _experience(J dp) {
    if (dp['verification_status'] != 'verified' || dp['verified_registration_year'] == null) {
      return (years: null, specialist: null);
    }
    final y = DateTime.now().year;
    final mds = [
      for (final d in objs(dp['degrees']))
        if (d['degree'] == 'MDS') d['year'] as int,
    ];
    return (
      years: max(y - (dp['verified_registration_year'] as int), 0),
      specialist: mds.isEmpty ? null : max(y - mds.reduce(min), 0),
    );
  }

  J _dentistRead(J account) {
    final dp = account['dentist_profile'] as J;
    final exp = _experience(dp);
    final read = <String, dynamic>{
      ...dp,
      'council_name': dp['council'] == null ? null : data.councils[dp['council']] ?? dp['council'],
      'degrees': [
        for (final d in objs(dp['degrees']))
          {...d, 'specialty_name': d['specialty'] == null ? null : data.specialties[d['specialty']]},
      ],
      'experience_years': exp.years,
      'specialist_years': exp.specialist,
      'language_options': [for (final c in strs(dp['languages'])) data.languageOption(c)].whereType<J>().toList(),
      for (final (key, kind) in [
        ('practice_areas', 'practice_area'),
        ('treatments', 'treatment'),
        ('awards', 'award'),
        ('memberships', 'membership'),
        ('experience', 'experience'),
      ])
        key: [for (final i in objs(dp[key])) _itemRead(kind, i)],
    }..remove('verified_registration_year');
    final c = rules.completeness(read, account['photo'] != null && dp['photo_hidden_reason'] == null);
    read['completeness'] = {'percent': c.percent, 'missing': c.missing};
    return read;
  }

  J _me(J a) {
    if (a['dentist_profile'] != null) _advanceReview(a);
    return {
      for (final k in const [
        'id',
        'full_name',
        'phone',
        'email',
        'email_verified',
        'mfa_enabled',
        'date_of_birth',
        'year_of_birth',
        'gender',
        'address_line1',
        'address_line2',
        'landmark',
        'city',
        'state',
        'postal_code',
        'country',
        'emergency_contact_name',
        'emergency_contact_phone',
        'created_at',
      ])
        k: a[k],
      'state_name': a['country'] == 'IN' ? data.states[a['state']] ?? a['state'] : a['state'],
      'photo_url': a['photo'] == null ? null : '/api/v1/me/photo?v=${a['photo_v'] ?? a['photo']}',
      'mfa_method': a['mfa_enabled'] == true ? 'sms' : null,
      'mfa_methods': a['mfa_enabled'] == true ? ['sms'] : <String>[],
      'cover': a['cover'],
      'account_kind': a['account_kind'] ?? (a['dentist_profile'] != null ? 'dentist' : 'patient'),
      'membership': a['membership'],
      'company': a['company'],
      'student': a['student'],
      'dentist_profile': a['dentist_profile'] == null ? null : _dentistRead(a),
      'workspaces': [
        for (final c in _clinics)
          for (final m in objs(c['members']))
            if (m['user_id'] == a['id'] && m['status'] == 'active')
              {'clinic_id': c['id'], 'clinic_name': c['name'], 'role': m['role']},
      ],
    };
  }

  /// Demo stand-in for FMD Admin's review: a case submitted in the app moves to in review after 20 s
  /// and is approved after 60 s, as verification_service would after a staff decision.
  void _advanceReview(J a) {
    final c = a['case'] as J?;
    if (c == null || c['demo_auto'] != true || c['submitted_at'] == null) return;
    final age = DateTime.now().difference(DateTime.parse(c['submitted_at'] as String)).inSeconds;
    if (c['status'] == 'submitted' && age >= 20) c['status'] = 'in_review';
    if (c['status'] == 'in_review' && age >= 60) {
      _notify(a['id'], 'verification', 'You\'re verified', 'Patients can now see your registration badge.', '/verify');
      final dp = a['dentist_profile'] as J;
      c
        ..['status'] = 'approved'
        ..['decided_at'] = _now();
      for (final q in objs(c['qualifications'])) {
        q['verified'] = true;
        final degrees = objs(dp['degrees']);
        if (!degrees.any((d) => d['degree'] == q['degree'] && d['specialty'] == q['specialty'])) {
          (dp['degrees'] as List).add({
            'degree': q['degree'],
            'specialty': q['specialty'],
            'institute': q['university'],
            'year': q['year'],
          });
        }
        final name = q['specialty'] == null ? null : data.specialties[q['specialty']];
        if (name != null && !strs(dp['specialties']).contains(name)) (dp['specialties'] as List).add(name);
      }
      dp
        ..['verification_status'] = 'verified'
        ..['verified_at'] = _now()
        ..['listed_at'] = dp['listed_at'] ?? _now()
        ..['verified_registration_year'] = c['registration_year']
        ..['full_name_on_certificate'] = c['name_on_documents'] ?? a['full_name'];
    }
  }

  J _verificationState(J a) {
    _advanceReview(a);
    final dp = a['dentist_profile'] as J;
    final c = a['case'] as J?;
    final caseRead = c == null
        ? null
        : {
            ...c,
            'qualifications': [
              for (final q in objs(c['qualifications']))
                {...q, 'specialty_name': q['specialty'] == null ? null : data.specialties[q['specialty']]},
            ],
          };
    caseRead?.remove('demo_auto');
    final reqs = rules.requirements(dp, c, _today());
    return {
      'case': caseRead,
      'requirements': [
        for (final r in reqs) {'key': r.key, 'label': r.label, 'done': r.done},
      ],
      'can_edit': c != null && rules.editableStatuses.contains(c['status']),
      'can_submit': rules.canSubmit(dp, c, _today()),
      'identity_attempts_left': 3,
      'identity_test_mode': false,
      'identity_manual': true, // as production: KYC_PROVIDER=manual
    };
  }

  J _editableCase(J a) {
    final c = a['case'] as J?;
    if (c == null) _notFound('Start verification first.');
    if (!rules.editableStatuses.contains(c['status'])) _conflict(_locked);
    return c;
  }

  // ───────────────────────────── providers ─────────────────────────────

  /// Every listed dentist: the recorded directory plus demo accounts FMD has verified.
  Map<String, J> _cards() {
    final out = <String, J>{...data.cards};
    for (final a in _accounts) {
      final dp = a['dentist_profile'] as J?;
      if (dp == null || dp['verification_status'] != 'verified' || dp['suspended_reason'] != null) continue;
      final p = _publicProfile(a);
      out[dp['public_id'] as String] = {
        'public_id': p['public_id'],
        'name': p['name'],
        'photo_url': p['photo_url'],
        'council_name': p['council_name'],
        'degrees': {for (final d in objs(p['degrees'])) d['degree']}.toList(),
        'specialties': p['specialties'],
        'experience_years': p['experience_years'],
        'specialist_years': p['specialist_years'],
        'languages': p['languages'],
        'practice_areas': p['practice_areas'],
        'reasons': <String>[],
        'new_on_fmd': false,
      };
    }
    return out;
  }

  /// ProfileService.public_view: verified facts plus what the dentist wrote that FMD didn't hide.
  J _publicProfile(J a) {
    final r = _dentistRead(a);
    List<J> shown(String k) => [
      for (final i in objs(r[k]))
        if (i['hidden_reason'] == null) i,
    ];
    final hasPhoto = a['photo'] != null && r['photo_hidden_reason'] == null;
    return {
      'public_id': r['public_id'],
      'name': r['full_name_on_certificate'] ?? a['full_name'],
      'has_photo': hasPhoto,
      'photo_url': hasPhoto ? _publicPhotoUrl(a) : null,
      'council_name': r['council_name'],
      'registration_no': r['registration_no'],
      'registration_year': r['registration_year'],
      'degrees': r['degrees'],
      'specialties': r['specialties'],
      'experience_years': r['experience_years'],
      'specialist_years': r['specialist_years'],
      'about': r['about_hidden_reason'] == null ? r['about'] : null,
      'languages': [for (final l in objs(r['language_options'])) l['name']],
      'practice_areas': [for (final i in shown('practice_areas')) i['label']],
      'treatments': [for (final i in shown('treatments')) i['label']],
      'awards': shown('awards'),
      'memberships': shown('memberships'),
      'experience': shown('experience'),
    };
  }

  J _search(Map<String, String> q) {
    final text = (q['q'] ?? '').toLowerCase().trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
    final sort = q['sort'] ?? 'relevance';
    final page = int.tryParse(q['page'] ?? '1') ?? 1;
    final key = [text, q['specialty'] ?? '', q['treatment'] ?? '', q['language'] ?? '', sort, page].join('|');
    final cards = _cards();
    final recorded = data.searches[key];
    if (recorded != null) {
      return {
        ...recorded,
        'items': [
          for (final row in recorded['items'] as List) {...cards[row[0]]!, 'reasons': row[1]},
        ],
        'search_id': _id('search'),
      };
    }
    // Not recorded: match on what the card and profile say. Order: matches first, then the server's
    // tie-breaks (name, or experience). ponytail: no concern vocabulary or typo fixing here; the recorded
    // answers cover the real searches the prototype collected.
    final spec = q['specialty'] == null ? null : data.specialties[q['specialty']];
    final treat = q['treatment'] == null ? null : data.treatmentNames[q['treatment']];
    final lang = q['language'] == null ? null : data.languageOption(q['language']!)?['name'];
    final words = text.split(' ').where((w) => w.length > 1 && !const {'dr', 'dr.', 'best', 'near', 'me'}.contains(w));
    final hits = <(int, J)>[];
    for (final c in cards.values) {
      final p = data.profiles[c['public_id']] ?? {};
      if (spec != null && !strs(c['specialties']).contains(spec)) continue;
      if (treat != null && !strs(p['treatments']).contains(treat)) continue;
      if (lang != null && !strs(c['languages']).contains(lang)) continue;
      final hay = [
        c['name'],
        ...strs(c['specialties']),
        ...strs(c['practice_areas']),
        ...strs(p['treatments']),
        p['about'] ?? '',
      ].join(' ').toLowerCase();
      final score = words.where(hay.contains).length;
      if (words.isNotEmpty && score == 0) continue;
      hits.add((
        score,
        {
          ...c,
          'reasons': words.isEmpty
              ? <String>[]
              : [
                  for (final w in words)
                    if (hay.contains(w)) 'Matches “$w”',
                ].take(3).toList(),
        },
      ));
    }
    hits.sort(
      (a, b) => switch (sort) {
        'name' => (a.$2['name'] as String).compareTo(b.$2['name'] as String),
        'experience' => ((b.$2['experience_years'] as int?) ?? 0).compareTo((a.$2['experience_years'] as int?) ?? 0),
        _ => b.$1.compareTo(a.$1),
      },
    );
    final total = hits.length;
    final pages = max(1, (total / 20).ceil());
    final relax = <J>[];
    if (total == 0) {
      for (final drop in ['q', 'specialty', 'treatment', 'language']) {
        if ((q[drop] ?? '').isEmpty) continue;
        final n = (_search({...q, drop: '', 'page': '1'})['total'] as int);
        if (n > 0) relax.add({'drop': drop, 'total': n});
      }
    }
    return {
      'items': hits.skip((page - 1) * 20).take(20).map((h) => h.$2).toList(),
      'total': total,
      'page': page,
      'pages': pages,
      'interpreted_as': <String>[],
      'corrected_query': null,
      'relax': relax,
      'search_id': _id('search'),
    };
  }

  List<J> _suggest(String q) {
    final key = q.toLowerCase().trim().split(RegExp(r'\s+')).join(' ');
    final recorded = data.suggest[key.length > 60 ? key.substring(0, 60) : key];
    if (recorded != null) return recorded;
    final out = <J>[
      for (final MapEntry(:key, :value) in data.specialties.entries)
        if (value.toLowerCase().contains(key))
          {
            'kind': 'specialty',
            'label': value,
            'hint': null,
            'params': {'specialty': key},
            'public_id': null,
          },
      for (final MapEntry(:key, :value) in data.treatmentNames.entries)
        if (value.toLowerCase().contains(key))
          {
            'kind': 'treatment',
            'label': value,
            'hint': null,
            'params': {'treatment': key},
            'public_id': null,
          },
    ].take(6).toList();
    final dentists = _cards().values.where((c) => (c['name'] as String).toLowerCase().contains(key)).take(4);
    return [
      ...out,
      for (final c in dentists)
        {
          'kind': 'dentist',
          'label': c['name'],
          'hint': strs(c['specialties']).firstOrNull ?? 'Dentist',
          'params': <String, String>{},
          'public_id': c['public_id'],
        },
    ];
  }

  // ───────────────────────────── clinic location and timings (Phase 2) ─────────────────────────────

  /// ISO weekday ("1" Monday … "7" Sunday) → [open, close], or null when closed.
  static Map<String, dynamic> _defaultHours() => {
    for (var d = 1; d <= 6; d++) '$d': <String>['10:00', '19:00'],
    '7': null,
  };

  J _schedule(J clinic) =>
      clinic['schedule'] as J? ??
      {
        'address': clinic['id'] == 'smile-studio' ? 'No. 12, 12th Main, HAL 2nd Stage' : '',
        'area': clinic['id'] == 'smile-studio' ? 'Indiranagar' : '',
        'city': clinic['city'],
        'pincode': clinic['id'] == 'smile-studio' ? '560038' : '',
        'hours': _defaultHours(),
      };

  J _scheduleWrite(J b) {
    String text(String k, int max) {
      final v = '${b[k] ?? ''}'.trim();
      if (v.isEmpty) _invalid('Add the clinic $k');
      if (v.length > max) _invalid('$k is too long');
      return v;
    }

    final pin = text('pincode', 6);
    if (!RegExp(r'^[1-9][0-9]{5}$').hasMatch(pin)) _invalid('Enter a valid 6-digit PIN code.');
    final raw = (b['hours'] as Map?) ?? {};
    final hours = <String, dynamic>{};
    for (var d = 1; d <= 7; d++) {
      final h = raw['$d'] as List?;
      if (h == null) {
        hours['$d'] = null;
        continue;
      }
      if ('${h[0]}'.compareTo('${h[1]}') >= 0) _invalid('Closing time must be after opening time');
      hours['$d'] = <String>['${h[0]}', '${h[1]}'];
    }
    return {
      'address': text('address', 200),
      'area': text('area', 100),
      'city': text('city', 100),
      'pincode': pin,
      'hours': hours,
    };
  }

  /// A demo clinic the dentist belongs to, else the directory's clinic.
  J? _providerClinic(String publicId) {
    final account = _accounts.where((a) => (a['dentist_profile'] as J?)?['public_id'] == publicId).firstOrNull;
    if (account != null) {
      for (final c in _clinics) {
        if (objs(c['members'])
            .any((m) => m['user_id'] == account['id'] && m['status'] == 'active' && m['role'] != 'receptionist')) {
          return {'name': c['name'], ..._schedule(c)};
        }
      }
      return null;
    }
    final l = data.locations[publicId];
    return l == null ? null : {...l, 'hours': _defaultHours()};
  }

  /// GET /providers with Phase 2's extras: `area` and `available=today` filters (done here, on the
  /// "server": the app never filters), and clinic, next_slot and treatments on each card.
  J _searchWithVisits(Map<String, String> q) {
    final area = q['area'] ?? '';
    final today = q['available'] == 'today';
    final base = {...q}
      ..remove('area')
      ..remove('available');
    J decorate(J card) {
      final id = card['public_id'] as String;
      final clinic = _providerClinic(id);
      final days = _openDays(id);
      return {
        ...card,
        'clinic': clinic == null ? null : {'name': clinic['name'], 'area': clinic['area'], 'city': clinic['city']},
        'next_slot': days.isEmpty ? null : {'date': days.first['date'], 'time': (days.first['slots'] as List).first},
        'treatments': strs(data.profiles[id]?['treatments']).take(3).toList(),
      };
    }

    if (area.isEmpty && !today) {
      final r = _search(base);
      return {
        ...r,
        'items': [for (final c in objs(r['items'])) decorate(c)],
      };
    }
    final first = _search({...base, 'page': '1'});
    final all = [...objs(first['items'])];
    for (var p = 2; p <= (first['pages'] as int); p++) {
      all.addAll(objs(_search({...base, 'page': '$p'})['items']));
    }
    final date = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)).toIso8601String().substring(0, 10);
    final kept = [
      for (final c in all.map(decorate))
        if ((area.isEmpty || (c['clinic'] as Map?)?['area'] == area) &&
            (!today || (c['next_slot'] as Map?)?['date'] == date))
          c,
    ];
    final page = int.tryParse(q['page'] ?? '1') ?? 1;
    return {
      ...first,
      'items': kept.skip((page - 1) * 20).take(20).toList(),
      'total': kept.length,
      'page': page,
      'pages': max(1, (kept.length / 20).ceil()),
      'relax': <J>[],
    };
  }

  // ───────────────────────────── appointments (Phase 2) ─────────────────────────────

  List<dynamic> get _appointmentList => (_s['appointments'] ??= <dynamic>[]) as List<dynamic>;
  List<J> get _appointments => objs(_appointmentList);

  _Res _appointmentRoutes(String m, List<String> seg, J b, J me) {
    J read(J a) {
      // Demo stand-in for the clinic: a request is confirmed after 20 s (online visits wait for their payment).
      if (a['status'] == 'requested' &&
          _clinicOfDentist(a['public_id'] as String) == null &&
          DateTime.now().difference(DateTime.parse(a['created_at'] as String)).inSeconds >= 20 &&
          (a['pay_mode'] != 'online' || _orderFor('consultation', a['id']) != null)) {
        a['status'] = 'confirmed';
        _apptEvent(a, 'confirmed', 'Confirmed by the clinic');
      }
      return _apptView(a)..remove('user_id');
    }

    final mine = _appointments.where((a) => a['user_id'] == me['id']);
    if (m == 'GET' && seg.isEmpty) return _Res(200, [for (final a in mine) read(a)]);
    if (seg.length == 1 && (m == 'GET' || m == 'PATCH')) {
      final a = mine.where((a) => a['id'] == seg[0]).firstOrNull;
      if (a == null) _notFound('Appointment not found');
      if (m == 'PATCH') {
        if (!const ['requested', 'confirmed'].contains(a['status'])) {
          _conflict("This appointment can't be changed any more.");
        }
        final note = (b['note'] as String?)?.trim();
        if (note != null && note.length > 300) _invalid('Keep the note under 300 characters.');
        if (b.containsKey('reason') &&
            !const ['consultation', 'cleaning', 'followup', 'treatment'].contains(b['reason'])) {
          _invalid('Choose what the visit is for');
        }
        if (b.containsKey('note')) a['note'] = note == null || note.isEmpty ? null : note;
        if (b['reason'] != null) a['reason'] = b['reason'];
        _apptEvent(a, 'edited', 'You updated the visit details');
        _notifyBooking(a, 'A patient updated their visit details', 'Open the calendar to see them');
      }
      return _Res(200, read(a));
    }
    if (m == 'POST' && seg.isEmpty) {
      final id = '${b['public_id']}';
      final card = _cards()[id];
      if (card == null) _notFound('Dentist not found');
      if (!const ['consultation', 'cleaning', 'followup', 'treatment'].contains(b['reason'])) {
        _invalid('Choose what the visit is for');
      }
      if (!_slotOpen(id, '${b['date']}', '${b['time']}', b['clinic_id'] as String?)) {
        _conflict("That time isn't open any more. Please pick another.");
      }
      // Where: the clinic they picked, else the first clinic with that time.
      final where = _venues(id).firstWhere(
        (v) =>
            (b['clinic_id'] == null || v['id'] == b['clinic_id']) &&
            _slotOpen(id, '${b['date']}', '${b['time']}', '${v['id']}'),
      );
      final a = <String, dynamic>{
        'clinic_id': where['id'],
        'clinic_name': where['name'],
        'clinic_area': where['area'],
        'clinic_address': where['address'],
        'id': _id('appt'),
        'user_id': me['id'],
        'public_id': id,
        'dentist_name': card['name'],
        'date': b['date'],
        'time': b['time'],
        'reason': b['reason'],
        'note': b['note'],
        'status': 'requested',
        'pay_mode': b['pay'] == 'online' ? 'online' : 'clinic',
        'created_at': _now(),
      };
      _appointmentList.add(a);
      _notifyBooking(a, 'New appointment request', 'A patient asked for a time on FMD');
      return _Res(201, read(a));
    }
    if (m == 'POST' && seg.length == 2 && seg[1] == 'reschedule') {
      final a = mine.where((a) => a['id'] == seg[0]).firstOrNull;
      if (a == null) _notFound('Appointment not found');
      if (a['status'] == 'cancelled') _conflict('This appointment was cancelled. Book a new one.');
      final pid = a['public_id'] as String;
      if (!_slotOpen(pid, '${b['date']}', '${b['time']}', b['clinic_id'] as String?)) {
        _conflict("That time isn't open any more. Please pick another.");
      }
      final where = _venues(pid).firstWhere(
        (v) =>
            (b['clinic_id'] == null || v['id'] == b['clinic_id']) &&
            _slotOpen(pid, '${b['date']}', '${b['time']}', '${v['id']}'),
      );
      a.addAll({
        'date': b['date'],
        'time': b['time'],
        'clinic_id': where['id'],
        'clinic_name': where['name'],
        'clinic_area': where['area'],
        'clinic_address': where['address'],
        'status': 'requested',
        'created_at': _now(),
      });
      _notifyBooking(a, 'A patient moved their appointment', 'Please confirm the new time');
      return _Res(200, read(a));
    }
    if (m == 'POST' && seg.length == 2 && seg[1] == 'cancel') {
      final a = mine.where((a) => a['id'] == seg[0]).firstOrNull;
      if (a == null) _notFound('Appointment not found');
      if (a['status'] == 'cancelled') _conflict('This appointment is already cancelled.');
      if (!const ['requested', 'confirmed'].contains(a['status'])) {
        _conflict("This appointment can't be cancelled any more.");
      }
      _cancelAppointment(a);
      _notifyBooking(a, 'A patient cancelled', 'The time is free again');
      return _Res(200, read(a));
    }
    // Demo only: pretend the visit happened, so the dentist's bill (and paying it, even by EMI) can be tried at once.
    if (m == 'POST' && seg.length == 2 && seg[1] == 'complete') {
      final a = mine.where((a) => a['id'] == seg[0]).firstOrNull;
      if (a == null) _notFound('Appointment not found');
      return _Res(200, read(_completeVisit(a)));
    }
    _notFound('Not Found');
  }

  // ───────────────────────────── clinics ─────────────────────────────

  J _clinic(String id) => _clinics.firstWhere((c) => c['id'] == id, orElse: () => _notFound('Clinic not found'));

  J _member(J clinic, J user, {bool owner = false}) {
    final m = objs(clinic['members']).where((m) => m['user_id'] == user['id'] && m['status'] == 'active').firstOrNull;
    if (m == null) _notFound('Clinic not found');
    if (owner && m['role'] != 'owner') _forbid("Your role in this clinic doesn't allow this");
    return m;
  }

  J _clinicRead(J c) => {
    for (final k in const ['id', 'name', 'city', 'phone', 'email', 'gstin', 'timezone', 'status', 'created_at'])
      k: c[k],
  };

  J _clinicWrite(J b, {J? existing}) {
    String? text(String k, int maxLen, {bool required = false}) {
      final v = (b[k] as String?)?.trim();
      if (v == null || v.isEmpty) {
        if (required) _invalid('Field required: $k');
        return null;
      }
      if (v.length > maxLen) _invalid('$k is too long');
      return v;
    }

    final gstin = text('gstin', 15)?.toUpperCase();
    if (gstin != null && !RegExp(r'^[0-9]{2}[A-Z0-9]{13}$').hasMatch(gstin)) {
      _invalid("String should match pattern '^[0-9]{2}[A-Za-z0-9]{13}\$'");
    }
    if (gstin != null && _clinics.any((c) => c['gstin'] == gstin && c['id'] != existing?['id'])) {
      _conflict('This GSTIN is already registered to another clinic');
    }
    final email = text('email', 320)?.toLowerCase();
    if (email != null && rules.emailProblem(email) != null) _invalid('value is not a valid email address');
    return {
      'name': text('name', 200, required: existing == null) ?? existing?['name'],
      'city': text('city', 100, required: existing == null) ?? existing?['city'],
      'phone': b['phone'] == null ? existing!['phone'] : _phone(b['phone'] as String),
      'email': email,
      'gstin': gstin,
    };
  }

  J _invitePublic(J inv) => {
    for (final k in const ['id', 'email', 'role', 'expires_at', 'created_at']) k: inv[k],
  };

  ({J clinic, J invite})? _findInvite(String token) {
    for (final c in _clinics) {
      for (final i in objs(c['invitations'])) {
        if (i['token'] == token && DateTime.parse(i['expires_at'] as String).isAfter(DateTime.now())) {
          return (clinic: c, invite: i);
        }
      }
    }
    return null;
  }

  // ───────────────────────────── routes ─────────────────────────────

  Future<_Res> _route(String m, String p, RequestOptions o) async {
    final b = _body(o);
    final q = {for (final e in o.uri.queryParameters.entries) e.key: e.value};
    final seg = p.split('/').where((s) => s.isNotEmpty).toList();
    final route = '$m $p';

    // Health and auth
    if (route == 'GET /health') return _Res(200, {'status': 'ok'});
    if (route == 'POST /auth/otp') {
      final ident = '${b['identifier'] ?? b['phone'] ?? ''}'.trim();
      final purpose = b['purpose'] ?? 'signup';
      final email = ident.contains('@');
      final dest = email ? ident.toLowerCase() : _phone(ident);
      final user = email ? _byVerifiedEmail(dest) : _byPhone(dest);
      if (purpose == 'signup' && email) _bad('Sign up with your mobile number.');
      if (purpose == 'signup' && user != null) _conflict(_phoneTaken);
      if (purpose != 'signup' && user == null) _notFound(_noAccount);
      _sendCode(dest);
      return _Res(204);
    }
    if (route == 'POST /auth/otp/verify') {
      _checkCode(b['code'] as String?);
      final token = _id('proof');
      (_s['proofs'] as J)[token] = '${b['identifier']}'.trim().toLowerCase();
      return _Res(200, {'proof_token': token});
    }
    if (route == 'POST /auth/register') {
      final phone = _phone('${b['phone']}');
      final name = '${b['full_name'] ?? ''}'.trim();
      if (name.isEmpty || name.length > 200) _invalid('Enter your full name');
      if (_passwordProblem(b['password'] as String?) case final pw?) _invalid(pw);
      if (b['accept_terms'] != true || b['age_confirmed'] != true) _invalid('Input should be True');
      if (_byPhone(phone) != null) _conflict(_phoneTaken);
      _checkCode(b['otp'] as String?);
      final dentist = b['account_type'] == 'dentist';
      final user = <String, dynamic>{
        'id': _id('u'),
        'full_name': name,
        'phone': phone,
        'email': null,
        'email_verified': false,
        'mfa_enabled': false,
        'password': b['password'],
        'date_of_birth': null,
        'year_of_birth': null,
        'gender': null,
        'address_line1': null,
        'address_line2': null,
        'landmark': null,
        'city': null,
        'state': null,
        'postal_code': null,
        'country': 'IN',
        'emergency_contact_name': null,
        'emergency_contact_phone': null,
        'photo': null,
        'created_at': _now(),
        'dentist_profile': dentist ? _newDentistProfile() : null,
        'case': dentist ? _newCase() : null,
      };
      _accounts.add(user);
      return _Res(201, _me(user), _startSession(user, 'signup', o));
    }
    if (route == 'POST /auth/login/password') {
      final login = '${b['login'] ?? ''}'.trim();
      J? user;
      if (login.contains('@')) {
        user = _byVerifiedEmail(login.toLowerCase());
      } else {
        try {
          user = _byPhone(_phone(login));
        } on _Fail {
          user = null;
        }
      }
      if (user == null || b['password'] != (user['password'] ?? _password)) _unauth(_badLogin);
      if (user['mfa_enabled'] == true) {
        final token = '${_id('mfa')}-challenge-token';
        (_s['challenges'] as J)[token] = user['id'];
        return _Res(200, {'mfa_required': true, 'challenge_token': token});
      }
      return _Res(200, _me(user), _startSession(user, 'password', o));
    }
    if (route == 'POST /auth/mfa/verify') {
      final uid = (_s['challenges'] as J).remove(b['challenge_token']);
      if (uid == null || b['code'] != _otp) _unauth('That code is wrong or has expired. Please try logging in again.');
      final user = _accounts.firstWhere((a) => a['id'] == uid);
      return _Res(200, _me(user), _startSession(user, 'mfa', o));
    }
    if (route == 'POST /auth/login/otp') {
      final ident = '${b['identifier'] ?? ''}'.trim();
      final user = ident.contains('@') ? _byVerifiedEmail(ident.toLowerCase()) : _byPhone(_phone(ident));
      if (user == null) _notFound(_noAccount);
      _checkCode(b['code'] as String?);
      return _Res(200, _me(user), _startSession(user, 'otp', o));
    }
    if (route == 'POST /auth/password/reset' || route == 'POST /auth/login/proof') {
      final ident = (_s['proofs'] as J).remove(b['proof_token']) as String?;
      if (ident == null) _unauth('Your mobile verification expired. Please verify your number again.');
      final user = ident.contains('@') ? _byVerifiedEmail(ident) : _byPhone(_phone(ident));
      if (user == null) _notFound(_noAccount);
      if (route.endsWith('/login/proof')) return _Res(200, _me(user), _startSession(user, 'otp', o));
      if (_passwordProblem(b['new_password'] as String?) case final pw?) _invalid(pw);
      user['password'] = b['new_password'];
      _sessions.removeWhere((_, s) => (s as J)['user_id'] == user['id']); // signs out every device
      return _Res(204);
    }
    if (route == 'POST /auth/refresh') {
      final r = _cookie(o, 'fmd_refresh');
      final sid = r != null && r.startsWith('r') ? r.substring(1) : null;
      if (sid == null || !_sessions.containsKey(sid)) {
        throw _Fail(401, 'unauthorized', 'Your session has ended. Log in again.');
      }
      return _Res(204, null, _sessionCookies(sid));
    }
    if (route == 'POST /auth/logout') {
      _sessions.remove(_cookie(o, 'fmd_access'));
      return _Res(204, null, _clearCookies);
    }
    if (route == 'POST /auth/logout-all') {
      final me = _auth(o);
      _sessions.removeWhere((_, s) => (s as J)['user_id'] == me['id']);
      return _Res(204, null, _clearCookies);
    }
    if (route == 'GET /auth/me') return _Res(200, _me(_auth(o)));

    // Reference lists (public, except colleges)
    if (m == 'GET' && seg.length == 2 && seg[0] == 'reference') {
      switch (seg[1]) {
        case 'dental-councils':
          return _Res(200, data.ref['dental_councils']);
        case 'indian-states':
          return _Res(200, data.ref['indian_states']);
        case 'countries':
          return _Res(200, data.ref['countries']);
        case 'mds-specialties':
          return _Res(200, data.ref['mds_specialties']);
        case 'practice-areas':
          return _Res(200, data.ref['practice_areas']);
        case 'treatments':
          return _Res(200, data.ref['treatments']);
        case 'languages':
          return _Res(200, data.searchLanguages(q['q'] ?? '', min(int.tryParse(q['limit'] ?? '20') ?? 20, 50)));
        case 'colleges':
          _auth(o);
          final t = (q['q'] ?? '').toLowerCase().trim();
          return _Res(200, [
            if (t.length >= 2)
              for (final c in data.colleges.where((c) => c.toLowerCase().contains(t)).take(10))
                {'name': c, 'state': ''},
          ]);
      }
    }

    if (seg.isNotEmpty && seg[0] == 'explore') return _exploreRoutes(m, seg.skip(1).toList(), b, q, o);
    if (seg.isNotEmpty && seg[0] == 'jobs') return _jobRoutes(m, seg.skip(1).toList(), b, q, _auth(o));
    if (seg.isNotEmpty && seg[0] == 'scholar') return _scholarRoutes(m, seg.skip(1).toList(), b, _auth(o));
    if (seg.isNotEmpty && seg[0] == 'company') return _companyRoutes(m, seg.skip(1).toList(), b, _auth(o));
    if (seg.isNotEmpty && seg[0] == 'assistant') return _assistantRoutes(m, seg.skip(1).toList(), b, _auth(o));

    // Find a dentist (public)
    if (route == 'GET /providers') return _Res(200, _searchWithVisits(q));
    if (route == 'GET /reference/areas') {
      return _Res(200, {for (final l in data.locations.values) l['area'] as String}.toList()..sort());
    }
    if (route == 'GET /providers/suggest') {
      final t = (q['q'] ?? '').trim();
      if (t.length < 2 || t.length > 60) _invalid('String should have at least 2 characters');
      return _Res(200, _suggest(t));
    }
    // Phase 2 (no backend yet, docs/apis-phase2.md): where a dentist practises, and open times.
    if (m == 'GET' && seg.length == 3 && seg[0] == 'providers' && seg[2] == 'clinic') {
      final c = _providerClinic(seg[1]);
      if (c == null) _notFound('No clinic listed');
      return _Res(200, c);
    }
    if (m == 'GET' && seg.length == 3 && seg[0] == 'providers' && seg[2] == 'venues') {
      if (!_cards().containsKey(seg[1])) _notFound('Dentist not found');
      return _Res(200, [
        for (final v in _venues(seg[1])) {...v}..remove('hours'),
      ]);
    }
    if (m == 'GET' && seg.length == 3 && seg[0] == 'providers' && seg[2] == 'slots') {
      if (!_cards().containsKey(seg[1])) _notFound('Dentist not found');
      return _Res(200, {'days': _openDays(seg[1])});
    }
    if (m == 'GET' && seg.length >= 2 && seg[0] == 'providers') {
      final id = seg[1];
      final demo = _accounts
          .where(
            (a) =>
                (a['dentist_profile'] as J?)?['public_id'] == id &&
                (a['dentist_profile'] as J)['verification_status'] == 'verified',
          )
          .firstOrNull;
      if (seg.length == 3 && seg[2] == 'photo') {
        final bytes = demo != null ? await _photoBytes(demo) : await asset?.call('data/photos/$id.jpg');
        if (bytes == null) _notFound('No photo');
        return _Res(200, bytes);
      }
      if (demo != null) return _Res(200, _publicProfile(demo));
      final p = data.profiles[id];
      if (p == null) _notFound('Dentist not found');
      return _Res(200, p);
    }

    // Invitations
    if (seg.isNotEmpty && seg[0] == 'invitations' && seg.length >= 2) {
      final found = _findInvite(seg[1]);
      if (m == 'GET' && seg.length == 2) {
        if (found == null) _notFound('This invite link is invalid or has expired. Ask the clinic for a new one.');
        return _Res(200, {
          'clinic_name': found.clinic['name'],
          'clinic_city': found.clinic['city'],
          'role': found.invite['role'],
          'email_hint': rules.maskEmail(found.invite['email'] as String),
          'expires_at': found.invite['expires_at'],
        });
      }
      if (m == 'POST' && seg.length == 3 && seg[2] == 'accept') {
        final me = _auth(o);
        if (found == null) _notFound('This invite link is invalid or has expired. Ask the clinic for a new one.');
        final email = found.invite['email'] as String;
        if (me['email_verified'] == true && me['email'] != email) {
          _forbid('This invite was sent to ${rules.maskEmail(email)}. Sign in with that email to accept it.');
        }
        final members = found.clinic['members'] as List;
        if (objs(members).any((x) => x['user_id'] == me['id'] && x['status'] == 'active')) {
          _conflict('You are already a member of this clinic');
        }
        if (me['email'] == null) {
          if (_accounts.any((a) => a['email'] == email && a['id'] != me['id'])) {
            _forbid('That email already belongs to another FMD account. Sign in with it to accept.');
          }
          me
            ..['email'] = email
            ..['email_verified'] = false;
        }
        _notifyClinic(
          found.clinic,
          'clinic',
          'An invite was accepted',
          '${me['full_name']} joined',
          '/clinic/staff',
          roles: ['owner'],
        );
        members.add({'user_id': me['id'], 'role': found.invite['role'], 'status': 'active', 'created_at': _now()});
        (found.clinic['invitations'] as List).remove(found.invite);
        return _Res(200, {'clinic_id': found.clinic['id'], 'role': found.invite['role']});
      }
    }

    // Clinics
    if (seg.isNotEmpty && seg[0] == 'clinics') {
      final me = _auth(o);
      if (m == 'POST' && seg.length == 1) {
        if (me['email_verified'] != true) _forbid('Verify your email before registering a clinic on Clinic OS.');
        final c = {
          'id': _id('clinic'),
          ..._clinicWrite(b),
          'timezone': 'Asia/Kolkata',
          'status': 'active',
          'created_at': _now(),
          'members': [
            {'user_id': me['id'], 'role': 'owner', 'status': 'active', 'created_at': _now()},
          ],
          'invitations': <J>[],
        };
        _clinics.add(c);
        return _Res(201, _clinicRead(c));
      }
      final c = _clinic(seg[1]);
      if (seg.length >= 3 && seg[2] == 'bills') return _billingRoutes(m, c, seg.skip(3).toList(), b, me);
      if (seg.length == 3 && seg[2] == 'reports') return _reportRoutes(c, me);
      if (seg.length >= 3 && seg[2] == 'suppliers') return _supplierRoutes(m, c, seg.skip(3).toList(), b, me);
      if (seg.length >= 3 && seg[2] == 'shared') return _sharedWithClinic(m, c, seg.skip(3).toList(), me);
      if (seg.length >= 3 && const ['today', 'appointments', 'patients', 'tasks'].contains(seg[2])) {
        return _opsRoutes(m, c, seg.skip(2).toList(), b, q, me);
      }
      if (seg.length == 3 && seg[2] == 'schedule') {
        _member(c, me, owner: m != 'GET');
        if (m == 'PUT') c['schedule'] = _scheduleWrite(b);
        return _Res(200, _schedule(c));
      }
      if (seg.length == 2) {
        if (m == 'GET') return _Res(200, {'clinic': _clinicRead(c), 'role': _member(c, me)['role']});
        if (m == 'PATCH') {
          _member(c, me, owner: true);
          c.addAll(
            {..._clinicWrite(b, existing: c)}
              ..removeWhere((k, v) => v == null && b[k] == null && k != 'email' && k != 'gstin'),
          );
          return _Res(200, _clinicRead(c));
        }
      }
      if (seg.length >= 3 && seg[2] == 'members') {
        _member(c, me, owner: m != 'GET');
        J read(J x) {
          final u = _accounts.firstWhere((a) => a['id'] == x['user_id']);
          return {
            'user': {'id': u['id'], 'full_name': u['full_name'], 'phone': u['phone'], 'email': u['email']},
            'role': x['role'],
            'status': x['status'],
            'created_at': x['created_at'],
          };
        }

        final members = objs(c['members']);
        if (m == 'GET') return _Res(200, [for (final x in members) read(x)]);
        final x = members.firstWhere((x) => x['user_id'] == seg[3], orElse: () => _notFound('Member not found'));
        final next = {...x, if (b['role'] != null) 'role': b['role'], if (b['status'] != null) 'status': b['status']};
        final owners = members.where((y) => y != x && y['role'] == 'owner' && y['status'] == 'active').length;
        if (owners == 0 && !(next['role'] == 'owner' && next['status'] == 'active')) {
          _conflict('A clinic must keep at least one active owner');
        }
        x.addAll(next);
        return _Res(200, read(x));
      }
      if (seg.length >= 3 && seg[2] == 'invitations') {
        _member(c, me, owner: true);
        final invites = c['invitations'] as List;
        if (m == 'GET') return _Res(200, [for (final i in objs(invites)) _invitePublic(i)]);
        if (m == 'DELETE') {
          final before = invites.length;
          invites.removeWhere((i) => (i as J)['id'] == seg[3]);
          if (invites.length == before) _notFound('Invite not found');
          return _Res(204);
        }
        if (m == 'POST') {
          final email = '${b['email'] ?? ''}'.trim().toLowerCase();
          if (rules.emailProblem(email) != null) _invalid('value is not a valid email address');
          if (!const ['owner', 'dentist', 'receptionist'].contains(b['role'])) {
            _invalid("Input should be 'owner', 'dentist' or 'receptionist'");
          }
          final memberIds = {
            for (final x in objs(c['members']))
              if (x['status'] == 'active') x['user_id'],
          };
          if (_accounts.any((a) => a['email'] == email && memberIds.contains(a['id']))) {
            _conflict('This person is already a member of the clinic');
          }
          invites.removeWhere((i) => (i as J)['email'] == email); // a new invite replaces a pending one
          final token = List.generate(
            32,
            (_) => 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'[_rand.nextInt(56)],
          ).join();
          final inv = {
            'id': _id('inv'),
            'token': token,
            'email': email,
            'role': b['role'],
            'expires_at': DateTime.now().toUtc().add(const Duration(days: 7)).toIso8601String(),
            'created_at': _now(),
          };
          invites.insert(0, inv);
          return _Res(201, {..._invitePublic(inv), 'url': 'https://clinic.findmydentist.io/invite/$token'});
        }
      }
    }

    // Everything under /me
    if (seg.isNotEmpty && seg[0] == 'me') return _meRoutes(m, seg, b, q, o);
    if (seg.isNotEmpty && seg[0] == 'admin') _notFound('FMD Admin is web-only and not part of the app demo.');
    _notFound('Not Found');
  }

  J _newDentistProfile() {
    final body = '${1000000 + _rand.nextInt(9000000)}';
    return {
      'public_id': 'FMD-D-$body${rules.damm(body)}',
      'council': null,
      'registration_no': null,
      'registration_year': null,
      'full_name_on_certificate': null,
      'renewal_valid_until': null,
      'verification_status': 'unverified',
      'verified_at': null,
      'listed_at': null,
      'degrees': <J>[],
      'specialties': <String>[],
      'about': null,
      'about_hidden_reason': null,
      'languages': <String>[],
      'photo_hidden_reason': null,
      'practice_areas': <J>[],
      'treatments': <J>[],
      'awards': <J>[],
      'memberships': <J>[],
      'experience': <J>[],
      'suspended_reason': null,
      'verified_registration_year': null,
    };
  }

  J _newCase([List<J> qualifications = const []]) => {
    'id': _id('case'),
    'status': 'draft',
    'council': null,
    'registration_no': null,
    'registration_year': null,
    'registration_type': 'permanent',
    'registration_valid_until': null,
    'hpr_id': null,
    'dci_id': null,
    'name_differs': false,
    'name_on_documents': null,
    'submitted_at': null,
    'decided_at': null,
    'decision_code': null,
    'decision_note': null,
    'qualifications': [...qualifications],
    'documents': <J>[],
    'checks': <J>[],
  };

  Future<_Res> _meRoutes(String m, List<String> seg, J b, Map<String, String> q, RequestOptions o) async {
    final me = _auth(o);
    final rest = seg.skip(1).join('/');
    final route = '$m $rest';
    final dp = me['dentist_profile'] as J?;

    switch (route) {
      case 'PATCH ':
        final name = '${b['full_name'] ?? ''}'.trim();
        if (name.isEmpty) _invalid('String should have at least 1 character');
        final dob = b['date_of_birth'] as String?;
        if (dob != null && (DateTime.parse(dob).isAfter(DateTime.now()) || DateTime.parse(dob).year < 1900)) {
          _invalid('Enter a valid date of birth');
        }
        if ((b['emergency_contact_name'] == null) != (b['emergency_contact_phone'] == null)) {
          _invalid('Give both a name and a mobile number for your emergency contact');
        }
        final country = '${b['country'] ?? 'IN'}'.toUpperCase();
        final addr = {
          for (final k in ['address_line1', 'address_line2', 'landmark', 'city', 'state', 'postal_code'])
            k: b[k] as String?,
        };
        final problem = rules.addressProblem({...addr, 'country': country});
        if (problem != null) _invalid(problem.replaceFirst('or clear it.', 'or clear the address'));
        if (country == 'IN' && addr['state'] != null && !data.states.containsKey(addr['state']!.toUpperCase())) {
          _invalid('Choose a state from the list');
        }
        me.addAll({
          'full_name': name,
          'date_of_birth': dob,
          'year_of_birth': dob != null ? int.parse(dob.substring(0, 4)) : b['year_of_birth'],
          'gender': b['gender'],
          ...addr,
          if (country == 'IN' && addr['state'] != null) 'state': addr['state']!.toUpperCase(),
          'country': country,
          'emergency_contact_name': b['emergency_contact_name'],
          'emergency_contact_phone': b['emergency_contact_phone'] == null
              ? null
              : _phone(b['emergency_contact_phone'] as String),
        });
        return _Res(200, _me(me));
      case 'PUT photo':
        final file = (o.data as FormData).files.firstOrNull?.value;
        if (file == null) _invalid('Field required: file');
        if (file.length > 10 * 1024 * 1024) _bad('That photo is over 10 MB. Try a smaller one.');
        final bytes = await _readAll(file);
        me
          ..['photo'] = 'upload'
          ..['photo_data'] = base64Encode(bytes)
          ..['photo_v'] = _id('v');
        return _Res(200, _me(me));
      case 'DELETE photo':
        me
          ..['photo'] = null
          ..remove('photo_data');
        return _Res(200, _me(me));
      case 'GET photo':
        final bytes = await _photoBytes(me);
        if (bytes == null) _notFound('No profile photo');
        return _Res(200, bytes);
      case 'GET address/reverse':
        final r = data.address['reverse']!;
        return _Res(r[0] as int, r[1]);
      case 'POST password':
        if (b['current_password'] != (me['password'] ?? _password)) _unauth('Enter your current password to continue.');
        if (_passwordProblem(b['new_password'] as String?) case final pw?) _invalid(pw);
        me['password'] = b['new_password'];
        _notify(
          me['id'],
          'security',
          'Your password was changed',
          'Other devices were signed out.',
          '/account/settings?tab=security',
        );
        final current = _cookie(o, 'fmd_access');
        _sessions.removeWhere((sid, s) => (s as J)['user_id'] == me['id'] && sid != current);
        return _Res(204);
      case 'POST email/change-start':
        if (me['email_verified'] != true) _notFound('Add an email address first.');
        _sendCode(me['phone'] as String);
        return _Res(204);
      case 'POST email':
        final email = '${b['email'] ?? ''}'.trim().toLowerCase();
        if (rules.emailProblem(email) != null) _invalid('value is not a valid email address');
        if (_accounts.any((a) => a['email'] == email && a['email_verified'] == true && a['id'] != me['id'])) {
          _conflict(_emailTaken);
        }
        if (me['email_verified'] == true && me['email'] != email) {
          if (b['otp_code'] == null) _unauth('Confirm your identity to change your email.');
          _checkCode(b['otp_code'] as String?);
        }
        _sendCode(email);
        me['pending_email'] = email;
        if (me['email_verified'] != true) me['email'] = email;
        return _Res(204);
      case 'POST email/verify':
        _checkCode(b['code'] as String?);
        me
          ..['email'] = me.remove('pending_email') ?? me['email']
          ..['email_verified'] = true;
        return _Res(204);
      case 'POST email/remove':
        if (me['email'] == null) _notFound('Add an email address first.');
        _sendCode(me['phone'] as String);
        return _Res(204);
      case 'DELETE email':
        _checkCode(b['otp_code'] as String?);
        me
          ..['email'] = null
          ..['email_verified'] = false
          ..remove('pending_email');
        return _Res(204);
      case 'POST mfa/start':
        _sendCode(me['phone'] as String);
        return _Res(204);
      case 'POST mfa':
        _checkCode(b['code'] as String?);
        me['mfa_enabled'] = true;
        return _Res(204);
      case 'DELETE mfa':
        if (b['password'] != (me['password'] ?? _password)) _unauth('Enter your current password to continue.');
        me['mfa_enabled'] = false;
        return _Res(204);
      case 'GET sessions':
        final current = _cookie(o, 'fmd_access');
        return _Res(200, [
          for (final MapEntry(:key, :value) in _sessions.entries)
            if ((value as J)['user_id'] == me['id'])
              {
                'id': key,
                'created_at': value['created_at'],
                'last_seen_at': value['last_seen_at'],
                'auth_method': value['auth_method'],
                'ip': value['ip'],
                'user_agent': value['user_agent'],
                'current': key == current,
              },
        ]);
      case 'GET dentist-profile':
        if (dp == null) _notFound('No dentist profile yet');
        return _Res(200, _dentistRead(me));
      case 'PUT dentist-profile':
        final council = '${b['council'] ?? ''}'.toUpperCase();
        if (!data.councils.containsKey(council)) _invalid('Choose your State Dental Council from the list');
        final no = '${b['registration_no'] ?? ''}'.trim();
        if (no.isEmpty || no.length > 50) _invalid('String should have at least 1 character');
        final year = b['registration_year'] as int?;
        if (year == null || year < 1900) _invalid('Input should be greater than or equal to 1900');
        if (year > DateTime.now().year) _invalid("Registration year can't be in the future");
        final profile = dp ?? (me['dentist_profile'] = _newDentistProfile());
        final c = me['case'] as J?;
        final changed =
            profile['council'] != null &&
            (profile['council'] != council ||
                rules.normaliseRegNo('${profile['registration_no']}') != rules.normaliseRegNo(no));
        if (changed && c != null && const ['submitted', 'in_review'].contains(c['status'])) {
          _conflict('Your registration is being reviewed. You can change it once the review ends.');
        }
        final claimed = _accounts.any((a) {
          final o = a['dentist_profile'] as J?;
          return a['id'] != me['id'] &&
              o != null &&
              o['council'] == council &&
              rules.normaliseRegNo('${o['registration_no']}') == rules.normaliseRegNo(no) &&
              const ['pending', 'verified'].contains(o['verification_status']);
        });
        if (claimed) _conflict(_claimed);
        if (changed) {
          profile
            ..['verification_status'] = 'unverified'
            ..['verified_at'] = null;
        }
        profile.addAll({'council': council, 'registration_no': no, 'registration_year': year});
        me['case'] ??= _newCase();
        return _Res(200, _dentistRead(me));
      case 'PATCH dentist-profile/details':
        if (dp == null) _notFound('No dentist profile yet');
        final about = (b['about'] as String?)?.trim();
        if ((about ?? '').length > 1500) _invalid('String should have at most 1500 characters');
        final langs = strs(b['languages']);
        if (langs.length > 15) _invalid('List should have at most 15 items');
        if (langs.any((c) => data.languageOption(c) == null)) {
          _invalid('Search for each language and pick it from the suggestions');
        }
        if (about != dp['about']) dp['about_hidden_reason'] = null;
        dp
          ..['about'] = (about?.isEmpty ?? true) ? null : about
          ..['languages'] = langs.toSet().toList();
        return _Res(200, _dentistRead(me));
    }

    if (m == 'GET' && rest.startsWith('address/pincode/')) {
      final r = data.address[seg.last];
      if (r == null) _notFound("We don't know that PIN code. Check it, or fill in the address.");
      return _Res(r[0] as int, r[1]);
    }
    if (m == 'DELETE' && seg.length == 3 && seg[1] == 'sessions') {
      final s = _sessions[seg[2]] as J?;
      if (s == null || s['user_id'] != me['id']) _notFound('Session not found');
      _sessions.remove(seg[2]);
      return _Res(204);
    }
    if (m == 'PUT' && rest.startsWith('dentist-profile/items/')) {
      if (dp == null) _notFound('No dentist profile yet');
      final kind = seg.last;
      const fields = {
        'practice_area': 'practice_areas',
        'treatment': 'treatments',
        'award': 'awards',
        'membership': 'memberships',
        'experience': 'experience',
      };
      if (!fields.containsKey(kind)) {
        _invalid("Input should be 'practice_area', 'treatment', 'award', 'membership' or 'experience'");
      }
      final entries = [
        for (final e in objs(b['items']))
          {
            for (final MapEntry(:key, :value) in e.entries)
              key: value is String ? (value.trim().isEmpty ? null : value.trim()) : value,
          },
      ];
      final problem = rules.itemsProblem(kind, entries, DateTime.now().year);
      if (problem != null) _bad(problem);
      final old = {for (final i in objs(dp[fields[kind]])) i['id']: i};
      dp[fields[kind]!] = [
        for (final e in entries)
          {
            'id': e['id'] ?? _id(kind),
            'kind': kind,
            'code': e['code'],
            'title': e['title'],
            'organisation': e['organisation'],
            'city': e['city'],
            'start_year': e['start_year'],
            'end_year': e['end_year'],
            // An entry keeps FMD's decision unless the dentist changed it.
            'hidden_reason':
                old[e['id']] != null &&
                    old[e['id']]!['title'] == e['title'] &&
                    old[e['id']]!['organisation'] == e['organisation']
                ? old[e['id']]!['hidden_reason']
                : null,
          },
      ];
      return _Res(200, _dentistRead(me));
    }

    if (seg.length >= 2 && seg[1] == 'membership') return _membershipRoutes(m, seg.skip(2).toList(), b, me);
    if (m == 'GET' && seg.length == 2 && seg[1] == 'following') {
      return _Res(200, [for (final id in _listFor('following', me['id'] as String)) _creator(id as String, me)]);
    }
    if (m == 'PATCH' && seg.length == 2 && seg[1] == 'cover') {
      final image = b['image'] as String?;
      if (image != null && (!image.startsWith('data:image/') || image.length > 700000)) {
        _invalid('Choose a picture under 500 KB');
      }
      me['cover'] = image;
      return _Res(200, {'cover': image});
    }
    if (seg.length >= 2 && seg[1] == 'saved-dentists') return _savedRoutes(m, seg.skip(2).toList(), me);
    if (seg.length >= 2 && seg[1] == 'chats') return _chatRoutes(m, seg.skip(2).toList(), b, me);
    if (seg.length >= 2 && seg[1] == 'notifications') return _notificationRoutes(m, seg.skip(2).toList(), b, me);
    if (seg.length >= 2 && seg[1] == 'records') return _recordRoutes(m, seg.skip(2).toList(), q, me, o);
    if (seg.length >= 2 && seg[1] == 'shares') return _shareRoutes(m, seg.skip(2).toList(), b, me);
    if (seg.length >= 2 && seg[1] == 'payments') return _paymentRoutes(m, seg.skip(2).toList(), b, me);
    if (seg.length >= 2 && seg[1] == 'edge') return _edgeRoutes(m, seg.skip(2).toList(), b, me);
    if (seg.length >= 2 && seg[1] == 'appointments') return _appointmentRoutes(m, seg.skip(2).toList(), b, me);
    if (seg.length >= 2 && seg[1] == 'verification') return _verificationRoutes(m, seg.skip(2).toList(), b, me, o);
    _notFound('Not Found');
  }

  Future<_Res> _verificationRoutes(String m, List<String> seg, J b, J me, RequestOptions o) async {
    final dp = me['dentist_profile'] as J?;
    if (dp == null) _conflict('Create your dentist profile first.');
    final route = '$m ${seg.join('/')}';
    if (route == 'GET ') return _Res(200, _verificationState(me));
    if (route == 'POST ') {
      final c = me['case'] as J?;
      if (c == null || const ['approved', 'rejected'].contains(c['status'])) {
        // A new application after a decision carries over the verified degrees (no new certificate).
        me['case'] = _newCase([
          for (final d in objs(dp['degrees']))
            {
              'id': _id('q'),
              'degree': d['degree'],
              'specialty': d['specialty'],
              'university': d['institute'],
              'year': d['year'],
              'verified': true,
              'carried_over': true,
            },
        ]);
      }
      return _Res(200, _verificationState(me));
    }
    if (route == 'PATCH ') {
      final c = _editableCase(me);
      final differs = b['name_differs'] == true;
      final name = (b['name_on_documents'] as String?)?.trim();
      if (differs && (name == null || name.isEmpty)) {
        _invalid('Enter the name exactly as it appears on your certificates');
      }
      c.addAll({
        'registration_type': b['registration_type'] ?? 'permanent',
        'registration_valid_until': b['registration_valid_until'],
        'hpr_id': b['hpr_id'],
        'dci_id': b['dci_id'],
        'name_differs': differs,
        'name_on_documents': differs ? name : null,
      });
      return _Res(200, _verificationState(me));
    }
    if (seg.isNotEmpty && seg[0] == 'qualifications') {
      final c = _editableCase(me);
      final quals = c['qualifications'] as List;
      if (m == 'DELETE') {
        quals.removeWhere((q) => (q as J)['id'] == seg[1]);
        return _Res(200, _verificationState(me));
      }
      final existing = seg.length > 1
          ? objs(quals).firstWhere((q) => q['id'] == seg[1], orElse: () => _notFound('Qualification not found'))
          : null;
      if (existing?['carried_over'] == true) _conflict("This degree is already verified, so it can't be changed here.");
      final degree = existing?['degree'] as String? ?? b['degree'] as String?;
      final specialty = degree == 'MDS' ? b['specialty'] as String? : null;
      if (degree == 'MDS' && !data.specialties.containsKey(specialty)) _invalid('Choose the specialty of your MDS');
      final college = rules.cleanCollege('${b['university'] ?? ''}');
      if (college.length < 2) _invalid('Enter the name of your college');
      final year = b['year'] as int?;
      if (year == null || year < 1950) _invalid('Input should be greater than or equal to 1950');
      if (year > DateTime.now().year) _invalid("The year of passing can't be in the future");
      final others = objs(quals).where((q) => q != existing);
      if (others.any((q) => q['degree'] == degree && q['specialty'] == specialty)) {
        _conflict("You've already added this degree.");
      }
      final problems = rules.yearProblems(
        [
          ...others,
          {'degree': degree, 'year': year},
        ],
        dp['registration_year'] as int?,
        c['registration_type'] as String,
      );
      final before = rules
          .yearProblems(objs(quals), dp['registration_year'] as int?, c['registration_type'] as String)
          .toSet();
      final fresh = problems.where((p) => !before.contains(p)).firstOrNull;
      if (fresh != null) _conflict(fresh);
      if (existing != null) {
        existing.addAll({'specialty': specialty, 'university': college, 'year': year});
      } else {
        quals.add({
          'id': _id('q'),
          'degree': degree,
          'specialty': specialty,
          'university': college,
          'year': year,
          'verified': false,
          'carried_over': false,
        });
      }
      return _Res(200, _verificationState(me));
    }
    if (seg.isNotEmpty && seg[0] == 'documents') {
      if (m == 'GET') _notFound('Document not found'); // the demo keeps no file bytes
      final c = _editableCase(me);
      final docs = c['documents'] as List;
      if (m == 'DELETE') {
        final before = docs.length;
        docs.removeWhere((d) => (d as J)['id'] == seg[1]);
        if (docs.length == before) _notFound('Document not found');
        return _Res(200, _verificationState(me));
      }
      final form = o.data as FormData;
      final field = {for (final f in form.fields) f.key: f.value};
      final file = form.files.firstOrNull?.value;
      if (file == null) _invalid('Field required: file');
      if (file.length > 10 * 1024 * 1024) {
        _bad('That file is over 10 MB. Try a photo instead of a scan, or a smaller PDF.');
      }
      final kind = field['kind'];
      final qid = field['qualification_id'];
      if (kind == 'id_card' && field['id_type'] == null) _bad('Say which photo ID this is.');
      if (kind == 'degree_certificate') {
        final q = objs(c['qualifications']).where((x) => x['id'] == qid).firstOrNull;
        if (q == null) _notFound('Add the degree before uploading its certificate.');
        if (q['carried_over'] == true) _conflict('This degree is already verified. No certificate is needed.');
      }
      docs.removeWhere(
        (d) => (d as J)['kind'] == kind && d['qualification_id'] == (kind == 'degree_certificate' ? qid : null),
      );
      if (docs.length >= 20) _conflict("That's a lot of files. Remove some before adding more.");
      final name = file.filename ?? 'document';
      docs.add({
        'id': _id('doc'),
        'kind': kind,
        'qualification_id': kind == 'degree_certificate' ? qid : null,
        'id_type': kind == 'id_card' ? field['id_type'] : null,
        'filename': name,
        'content_type': name.toLowerCase().endsWith('.pdf') ? 'application/pdf' : 'image/jpeg',
        'size_bytes': file.length,
        'created_at': _now(),
      });
      return _Res(200, _verificationState(me));
    }
    if (route == 'POST submit') {
      final c = _editableCase(me);
      if (b['consent'] != true) _invalid('Input should be True');
      final missing = [
        for (final r in rules.requirements(dp, c, _today()))
          if (!r.done) r.label,
      ];
      if (missing.isNotEmpty) _conflict('Still needed: ${missing.join(', ')}');
      _notify(
        me['id'],
        'verification',
        'Verification submitted',
        'Our team usually finishes within 2 working days.',
        '/verify',
      );
      c.addAll({
        'status': 'submitted',
        'submitted_at': _now(),
        'council': dp['council'],
        'registration_no': dp['registration_no'],
        'registration_year': dp['registration_year'],
        'demo_auto': true,
      });
      if (dp['verification_status'] != 'verified') dp['verification_status'] = 'pending';
      return _Res(200, _verificationState(me));
    }
    if (route == 'POST identity' || route == 'POST identity/refresh') {
      _conflict("Our team confirms your identity by hand. There's nothing to do here.");
    }
    _notFound('Not Found');
  }

  Future<Uint8List> _readAll(MultipartFile f) async {
    final chunks = <int>[];
    await for (final c in f.clone().finalize()) {
      chunks.addAll(c);
    }
    return Uint8List.fromList(chunks);
  }
}
