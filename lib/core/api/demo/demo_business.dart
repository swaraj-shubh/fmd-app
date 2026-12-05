part of 'demo_backend.dart';

// Phases 7 and 8 (no backend yet, docs/apis-phase7-8.md): jobs, memberships and demo payments, clinic billing and
// reports, FMD Scholar for students, company pages and supplier quotes. Rules: every job listing is free; nothing
// paid changes search or feed order; payments here are a demo and charge nothing; GST shown before paying.

const _gstRate = 18;

extension DemoBusiness on DemoBackend {
  J get _biz =>
      (_s['business'] ??= <String, dynamic>{
            'jobs': [
              for (final j in objs(data.business['jobs']))
                <String, dynamic>{
                  ...j,
                  'posted_at': DateTime.now().toUtc().subtract(Duration(days: j['days_ago'] as int)).toIso8601String(),
                  'applicants': [
                    for (final x in objs(j['applicants'])) <String, dynamic>{...x, 'user_id': null},
                  ],
                }..remove('days_ago'),
            ],
            'payments': <dynamic>[],
            'bills': <String, dynamic>{},
            'quotes': <dynamic>[],
            'products': <String, dynamic>{},
            'scholar': <String, dynamic>{},
          })
          as J;

  String _kind(J me) =>
      me['account_kind'] as String? ?? ((me['dentist_profile'] as J?) != null ? 'dentist' : 'patient');

  bool _hasPlan(J me, String plan) {
    final m = me['membership'] as J?;
    return m != null && m['plan'] == plan && DateTime.parse('${m['until']}T23:59:59Z').isAfter(DateTime.now());
  }

  ({int base, int gst}) _price(J plan) {
    final base = plan['yearly'] as int;
    return (base: base, gst: (base * _gstRate / 100).round());
  }

  // ───────────────────────────── memberships ─────────────────────────────

  _Res _membershipRoutes(String m, List<String> seg, J b, J me) {
    final plans = objs(data.business['plans']);
    if (m == 'GET' && seg.isEmpty) {
      return _Res(200, {
        'membership': me['membership'],
        'kind': _kind(me),
        'plans': [
          for (final p in plans) {...p, 'gst': _price(p).gst, 'total': _price(p).base + _price(p).gst},
        ],
        'payments': [
          for (final x in objs(_biz['payments']).where((x) => x['user_id'] == me['id'])) {...x}..remove('user_id'),
        ],
      });
    }
    if (m == 'POST' && seg.length == 1 && seg[0] == 'checkout') {
      final plan = plans.where((p) => p['id'] == b['plan']).firstOrNull;
      if (plan == null) _invalid('Choose a plan');
      final allowed = switch (plan['id']) {
        'dentist' => me['dentist_profile'] != null,
        'student' => _kind(me) == 'student',
        'company' => _kind(me) == 'company',
        _ => false,
      };
      if (!allowed) _forbid("This plan isn't for your account.");
      final price = _price(plan);
      final until = DateTime.now().add(const Duration(days: 365)).toIso8601String().substring(0, 10);
      me['membership'] = <String, dynamic>{'plan': plan['id'], 'until': until};
      final pay = <String, dynamic>{
        'id': _id('pay'),
        'user_id': me['id'],
        'plan': plan['name'],
        'amount': price.base,
        'gst': price.gst,
        'total': price.base + price.gst,
        'invoice': 'FMD-INV-${DateTime.now().millisecondsSinceEpoch % 1000000}',
        'at': _now(),
        'demo': true,
      };
      (_biz['payments'] as List).add(pay);
      _notify(
        me['id'],
        'security',
        'Membership active',
        '${plan['name']} until $until. Demo: nothing was charged.',
        '/membership',
      );
      return _Res(201, {...pay}..remove('user_id'));
    }
    if (m == 'DELETE' && seg.isEmpty) {
      // Turns off renewal; the membership stays until its end date.
      final ms = me['membership'] as J?;
      if (ms == null) _notFound('No membership');
      ms['renews'] = false;
      return _Res(204);
    }
    _notFound('Not Found');
  }

  // ───────────────────────────── jobs ─────────────────────────────

  bool _canApply(J me, J job) =>
      job['kind'] != 'dentist' || ((me['dentist_profile'] as J?)?['verification_status'] == 'verified');

  J _jobRead(J job, J me, {bool owner = false}) => {
    for (final k in ['id', 'by', 'by_name', 'kind', 'title', 'city', 'type', 'pay', 'about', 'posted_at']) k: job[k],
    'applicant_count': objs(job['applicants']).length,
    'applied': objs(job['applicants']).any((x) => x['user_id'] == me['id']),
    'can_apply': _canApply(me, job),
    if (owner)
      'applicants': [
        for (final x in objs(job['applicants'])) {'name': x['name'], 'note': x['note']},
      ],
  };

  /// Only verified dentists list jobs: for a clinic they own, or for themselves.
  List<String> _postersFor(J me) {
    if ((me['dentist_profile'] as J?)?['verification_status'] != 'verified') return [];
    return [
      for (final c in _clinics)
        if (objs(c['members']).any((x) => x['user_id'] == me['id'] && x['role'] == 'owner' && x['status'] == 'active'))
          c['id'] as String,
      me['id'] as String,
    ];
  }

  _Res _jobRoutes(String m, List<String> seg, J b, J me) {
    final jobs = _biz['jobs'] as List;
    final mine = _postersFor(me);
    if (m == 'GET' && seg.isEmpty) {
      return _Res(200, {
        'jobs': [for (final j in objs(jobs).reversed) _jobRead(j, me)],
        'can_post': mine.isNotEmpty,
        'listings': [for (final j in objs(jobs).where((j) => mine.contains(j['by']))) _jobRead(j, me, owner: true)],
      });
    }
    if (m == 'POST' && seg.isEmpty) {
      if (mine.isEmpty) _forbid('Complete your verification first: only verified dentists can post jobs.');
      final by = '${b['by'] ?? mine.first}';
      if (!mine.contains(by)) _forbid('Post for your own clinic or practice.');
      final title = '${b['title'] ?? ''}'.trim();
      if (title.isEmpty || title.length > 100) _invalid('Give the job a title');
      if (!const ['dentist', 'team'].contains(b['kind'])) _invalid('Choose who the job is for');
      final name = _clinics.where((c) => c['id'] == by).firstOrNull?['name'] ?? me['full_name'];
      jobs.add(<String, dynamic>{
        'id': _id('job'),
        'by': by,
        'by_name': name,
        'kind': b['kind'],
        'title': title,
        'city': '${b['city'] ?? ''}'.trim().isEmpty ? 'Bengaluru' : '${b['city']}'.trim(),
        'type': '${b['type'] ?? 'Full time'}',
        'pay': '${b['pay'] ?? ''}'.trim().isEmpty ? null : '${b['pay']}'.trim(),
        'about': '${b['about'] ?? ''}'.trim(),
        'posted_at': _now(),
        'applicants': <dynamic>[],
      });
      return _Res(201, {'ok': true});
    }
    final job = objs(jobs).where((j) => j['id'] == seg.firstOrNull).firstOrNull;
    if (job == null) _notFound('Job not found');
    if (m == 'POST' && seg.length == 2 && seg[1] == 'apply') {
      if (!_canApply(me, job)) _forbid('Dentist roles are for verified dentists.');
      if (objs(job['applicants']).any((x) => x['user_id'] == me['id'])) _conflict("You've already applied.");
      (job['applicants'] as List).add(<String, dynamic>{
        'user_id': me['id'],
        'name': me['full_name'],
        'note': '${b['note'] ?? ''}'.trim(),
      });
      final clinic = _clinics.where((c) => c['id'] == job['by']).firstOrNull;
      if (clinic != null) {
        _notifyClinic(clinic, 'clinic', 'New job application', '${job['title']}', '/jobs', roles: ['owner']);
      } else {
        _notify(job['by'], 'clinic', 'New job application', '${job['title']}', '/jobs');
      }
      return _Res(201, _jobRead(job, me));
    }
    _notFound('Not Found');
  }

  // ───────────────────────────── clinic billing and reports ─────────────────────────────

  List<dynamic> _bills(J clinic) =>
      ((_biz['bills'] as J)[clinic['id'] as String] ??= <dynamic>[
            if (clinic['id'] == 'smile-studio')
              for (final x in objs(data.business['bills']))
                <String, dynamic>{
                  'id': _id('bill'),
                  'patient': x['patient'],
                  'items': [
                    for (final i in x['items'] as List) {'what': i[0], 'amount': i[1]},
                  ],
                  'total': (x['items'] as List).fold<int>(0, (s, i) => s + (i[1] as int)),
                  'mode': x['mode'],
                  'at': DateTime.now()
                      .toUtc()
                      .subtract(Duration(days: x['days_ago'] as int, hours: 2))
                      .toIso8601String(),
                },
          ])
          as List<dynamic>;

  _Res _billingRoutes(String m, J clinic, List<String> seg, J b, J me) {
    _member(clinic, me); // any member runs the desk
    final bills = _bills(clinic);
    if (m == 'GET') {
      final today = _istToday;
      final month = today.substring(0, 7);
      int sum(bool Function(String day) when) => objs(bills)
          .where(
            (x) => when(
              DateTime.parse(x['at'] as String)
                  .add(const Duration(hours: 5, minutes: 30))
                  .toIso8601String()
                  .substring(0, 10),
            ),
          )
          .fold<int>(0, (s, x) => s + (x['total'] as int));
      return _Res(200, {
        'today': sum((d) => d == today),
        'month': sum((d) => d.startsWith(month)),
        'bills': objs(bills).reversed.toList(),
        'fees': data.business['fees'],
      });
    }
    if (m == 'POST') {
      final patient = '${b['patient'] ?? ''}'.trim();
      if (patient.isEmpty) _invalid('Add the patient');
      final items = [
        for (final i in objs(b['items']))
          if ((i['amount'] as num?) != null && (i['amount'] as num) > 0)
            {'what': '${i['what']}', 'amount': (i['amount'] as num).round()},
      ];
      if (items.isEmpty) _invalid('Add at least one item');
      if (!const ['UPI', 'Cash', 'Card'].contains(b['mode'])) _invalid('Choose how they paid');
      bills.add(<String, dynamic>{
        'id': _id('bill'),
        'patient': patient,
        'items': items,
        'total': items.fold<int>(0, (s, i) => s + (i['amount'] as int)),
        'mode': b['mode'],
        'at': _now(),
      });
      return _Res(201, {'ok': true});
    }
    _notFound('Not Found');
  }

  _Res _reportRoutes(J clinic, J me) {
    _member(clinic, me, owner: true);
    final days = <J>[];
    var visits = 0, done = 0, missed = 0;
    for (var i = 6; i >= 0; i--) {
      final date = _istNow.subtract(Duration(days: i)).toIso8601String().substring(0, 10);
      final list = _day(clinic, date).where((a) => a['status'] != 'cancelled').toList();
      final revenue = objs(_bills(clinic))
          .where(
            (x) =>
                DateTime.parse(x['at'] as String)
                    .add(const Duration(hours: 5, minutes: 30))
                    .toIso8601String()
                    .startsWith(date),
          )
          .fold<int>(0, (s, x) => s + (x['total'] as int));
      visits += list.length;
      done += list.where((a) => a['status'] == 'completed').length;
      missed += list.where((a) => a['status'] == 'no_show').length;
      days.add({'date': date, 'visits': list.length, 'revenue': revenue});
    }
    final revenue = days.fold<int>(0, (s, d) => s + (d['revenue'] as int));
    return _Res(200, {
      'days': days,
      'visits': visits,
      'completed': done,
      'no_show_rate': visits == 0 ? 0 : (missed * 1000 / visits).round() / 10,
      'revenue': revenue,
      'patients': objs(_ops(clinic)['patients']).length,
      'fmd_bookings': _appointments
          .where((a) => _clinicOfDentist(a['public_id'] as String)?['id'] == clinic['id'])
          .length,
    });
  }

  // ───────────────────────────── companies and suppliers ─────────────────────────────

  List<dynamic> _products(String companyId) =>
      ((_biz['products'] as J)[companyId] ??= <dynamic>[
            if (companyId == 'demo-company')
              for (final p in objs(data.business['products'])) <String, dynamic>{...p},
          ])
          as List<dynamic>;

  List<J> get _companies => _accounts.where((a) => a['account_kind'] == 'company').toList();

  _Res _companyRoutes(String m, List<String> seg, J b, J me) {
    if (_kind(me) != 'company') _forbid('This is for dental company accounts.');
    final products = _products(me['id'] as String);
    if (m == 'GET' && seg.isEmpty) {
      return _Res(200, {
        'company': me['company'],
        'products': products,
        'quotes': [for (final q in objs(_biz['quotes']).where((q) => q['company_id'] == me['id']).toList().reversed) q],
      });
    }
    if (m == 'PATCH' && seg.isEmpty) {
      final about = '${b['about'] ?? ''}'.trim();
      if (about.length > 600) _invalid('Keep it under 600 characters');
      (me['company'] as J)['about'] = about;
      return _Res(200, me['company']);
    }
    if (m == 'POST' && seg.length == 1 && seg[0] == 'products') {
      final name = '${b['name'] ?? ''}'.trim();
      if (name.isEmpty || name.length > 120) _invalid('Name the product');
      products.add(<String, dynamic>{
        'id': _id('pr'),
        'name': name,
        'price': '${b['price'] ?? ''}'.trim().isEmpty ? 'Ask for a quote' : '${b['price']}'.trim(),
        'unit': 'item',
      });
      return _Res(201, {'ok': true});
    }
    if (m == 'POST' && seg.length == 3 && seg[0] == 'quotes' && seg[2] == 'reply') {
      final q = objs(_biz['quotes']).where((q) => q['id'] == seg[1] && q['company_id'] == me['id']).firstOrNull;
      if (q == null) _notFound('Request not found');
      final text = '${b['text'] ?? ''}'.trim();
      if (text.isEmpty) _invalid('Write your reply');
      q
        ..['reply'] = text
        ..['status'] = 'answered';
      final clinic = _clinics.where((c) => c['id'] == q['clinic_id']).firstOrNull;
      if (clinic != null) {
        _notifyClinic(
          clinic,
          'clinic',
          'A supplier replied',
          '${me['company']['name']}',
          '/suppliers',
          roles: ['owner'],
        );
      }
      return _Res(200, q);
    }
    _notFound('Not Found');
  }

  _Res _supplierRoutes(String m, J clinic, List<String> seg, J b, J me) {
    _member(clinic, me, owner: true);
    if (m == 'GET') {
      return _Res(200, {
        'suppliers': [
          for (final c in _companies) {'id': c['id'], ...c['company'] as J, 'products': _products(c['id'] as String)},
        ],
        'quotes': [
          for (final q in objs(_biz['quotes']).where((q) => q['clinic_id'] == clinic['id']).toList().reversed) q,
        ],
      });
    }
    if (m == 'POST' && seg.length == 1 && seg[0] == 'quotes') {
      final company = _companies.where((c) => c['id'] == b['company_id']).firstOrNull;
      if (company == null) _notFound('Supplier not found');
      final product = _products(company['id'] as String).where((p) => p['id'] == b['product_id']).firstOrNull;
      if (product == null) _notFound('Product not found');
      final qty = (b['quantity'] as num?)?.round() ?? 0;
      if (qty < 1 || qty > 10000) _invalid('Enter a quantity');
      (_biz['quotes'] as List).add(<String, dynamic>{
        'id': _id('quote'),
        'clinic_id': clinic['id'],
        'clinic_name': clinic['name'],
        'company_id': company['id'],
        'company_name': (company['company'] as J)['name'],
        'product': product['name'],
        'quantity': qty,
        'status': 'sent',
        'reply': null,
        'at': _now(),
      });
      _notify(company['id'], 'clinic', 'New quote request', '${clinic['name']} · ${product['name']}', '/company');
      return _Res(201, {'ok': true});
    }
    _notFound('Not Found');
  }

  // ───────────────────────────── FMD Scholar ─────────────────────────────

  _Res _scholarRoutes(String m, List<String> seg, J b, J me) {
    if (_kind(me) != 'student') _forbid('FMD Scholar is for dental students.');
    if (!_hasPlan(me, 'student')) _forbid('FMD Scholar comes with the student membership.');
    final progress = ((_biz['scholar'] as J)[me['id'] as String] ??= <String, dynamic>{}) as J;
    final topics = objs(data.scholar['topics']);
    if (m == 'GET' && seg.isEmpty) {
      return _Res(200, {
        'student': me['student'],
        'topics': [
          for (final t in topics)
            {
              for (final k in ['id', 'title', 'subject']) k: t[k],
              'best': (progress[t['id']] as J?)?['best'],
              'done': (progress[t['id']] as J?)?['done'] ?? 0,
            },
        ],
      });
    }
    final t = topics.where((t) => t['id'] == seg.firstOrNull).firstOrNull;
    if (t == null) _notFound('Topic not found');
    if (m == 'GET') return _Res(200, t);
    if (m == 'POST' && seg.length == 2 && seg[1] == 'quiz') {
      final answers = (b['answers'] as List? ?? const []).map((x) => (x as num?)?.toInt()).toList();
      final quiz = objs(t['quiz']);
      var score = 0;
      for (var i = 0; i < quiz.length; i++) {
        if (i < answers.length && answers[i] == quiz[i]['answer']) score++;
      }
      final p = (progress[t['id'] as String] ??= <String, dynamic>{'best': 0, 'done': 0}) as J;
      p
        ..['best'] = score > (p['best'] as int) ? score : p['best']
        ..['done'] = (p['done'] as int) + 1;
      return _Res(200, {'score': score, 'of': quiz.length});
    }
    _notFound('Not Found');
  }
}
