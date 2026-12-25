part of 'demo_backend.dart';

// FMD Edge: a human coordinator finds the right dentist and arranges it. The backend has NO such API yet
// (docs/07-roadmap.md); this is the app's proposal, answered only by the demo backend, and modelled on the website's
// sample (fmd-website/web/src/sample/concierge.ts). Rules: ask only what coordination needs (no medical history), and
// nothing is booked or paid until the person accepts it. Notifications carry no need or notes.

const _edgeNeeds = [
  {'id': 'specialist', 'label': 'Find a specialist', 'hint': 'Someone for a specific problem', 'icon': 'search'},
  {'id': 'book', 'label': 'Book an appointment', 'hint': 'We find a time that suits you', 'icon': 'cal'},
  {'id': 'second', 'label': 'Second opinion', 'hint': 'Another dentist looks at your plan', 'icon': 'users'},
  {'id': 'cost', 'label': 'Cost guidance', 'hint': 'Know what to expect to pay', 'icon': 'rupee'},
  {'id': 'braces', 'label': 'Braces or aligners', 'hint': 'Orthodontists near you', 'icon': 'smile'},
  {'id': 'implants', 'label': 'Dental implants', 'hint': 'Implant specialists and options', 'icon': 'tooth'},
  {'id': 'followup', 'label': 'Urgent follow-up', 'hint': 'After urgent care, what next', 'icon': 'alert'},
  {'id': 'other', 'label': 'Something else', 'hint': 'Tell us in your own words', 'icon': 'chat'},
];
const _edgeTimings = ['Today', 'This week', 'Next week', 'Flexible'];
const _edgeLanguages = ['Any', 'English', 'Hindi', 'Kannada', 'Telugu', 'Tamil', 'Marathi'];
const _edgeBudgets = ['Not sure', 'Under ₹1,000', '₹1,000–₹3,000', '₹3,000–₹10,000', 'Above ₹10,000'];
const _edgeBestTimes = ['Morning', 'Afternoon', 'Evening', 'Any time'];
const _edgeMethods = ['phone', 'whatsapp', 'email'];

/// How long each step of a demo coordinator's work takes (tests set it to zero).
Duration edgeStep = const Duration(seconds: 8);

extension DemoEdge on DemoBackend {
  List<dynamic> get _edgeList => (_s['edge'] ??= <dynamic>[]) as List<dynamic>;

  J _edgeRead(J e) => {...e}
    ..remove('user_id')
    ..remove('stage_at')
    ..remove('round');

  void _edgeEvent(J e, String status, String by, [String? note]) {
    e['status'] = status;
    (e['events'] as List).add({'at': _now(), 'status': status, 'by': by, 'note': ?note});
  }

  void _edgeSay(J e, String text) => (e['messages'] as List).add({'at': _now(), 'from': 'coordinator', 'text': text});

  /// Up to two options for the request: verified dentists (their own specialities first for the need), each with their
  /// first open time. A new round moves on to different dentists.
  List<J> _edgeOptions(J e) {
    final words = switch (e['need_id']) {
      'braces' => ['orthodon'],
      'implants' => ['implant', 'prosthodon', 'oral'],
      'specialist' => ['endodon', 'periodon', 'prosthodon', 'oral', 'pedodon', 'orthodon'],
      _ => <String>[],
    };
    bool fits(J c) => words.any((w) => '${c['specialties']} ${c['practice_areas']}'.toLowerCase().contains(w));
    // On the real backend, only the sample dentists: a real one would never hear of a visit kept on the phone.
    bool bookable(String id) => UnionBackend._samples.isEmpty || UnionBackend.isSample(id);
    final cards =
        _cards().values
            .where((c) => c['public_id'] != _publicIdOf(e['user_id']) && bookable(c['public_id'] as String))
            .toList()
          ..sort((a, b) {
            final f = (fits(b) ? 1 : 0) - (fits(a) ? 1 : 0);
            return f != 0 ? f : '${a['public_id']}'.compareTo('${b['public_id']}');
          });
    final out = <J>[];
    final round = e['round'] as int;
    for (var i = 0; i < cards.length && out.length < 2; i++) {
      final c = cards[(round * 2 + i) % cards.length];
      final pid = c['public_id'] as String;
      if (out.any((o) => o['public_id'] == pid)) continue;
      for (final d in _openDays(pid)) {
        final v = objs(d['venues']).firstOrNull;
        final s = v == null ? null : objs(v['slots']).where((s) => s['state'] != 'full').firstOrNull;
        if (v == null || s == null) continue;
        final specs = (c['specialties'] as List?)?.cast<Object?>() ?? const [];
        out.add({
          'id': 'p${round}_${out.length}',
          'public_id': pid,
          'dentist_name': c['name'],
          'specialty': specs.isEmpty ? 'General dentistry' : '${specs.first}',
          'experience_years': c['experience_years'],
          'clinic_id': v['id'],
          'clinic_name': v['name'],
          'clinic_area': v['area'],
          'date': d['date'],
          'time': s['time'],
          'fee': v['fee'],
          'status': 'pending',
        });
        break;
      }
    }
    return out;
  }

  String? _publicIdOf(Object? userId) =>
      (_accounts.where((a) => a['id'] == userId).firstOrNull?['dentist_profile'] as J?)?['public_id'] as String?;

  /// Moves a request along as time passes, the way a coordinator would. Stops at anything waiting for the person.
  void _edgeAdvance(J e) {
    var guard = 0;
    while (guard++ < 6) {
      final status = e['status'];
      if (const ['confirmed', 'closed', 'cancelled'].contains(status)) return;
      final since = DateTime.now().toUtc().difference(DateTime.parse(e['stage_at'] as String));
      final msgs = e['messages'] as List;
      // a message from the person gets an acknowledgement
      if (msgs.isNotEmpty && (msgs.last as J)['from'] == 'you' && since >= edgeStep) {
        _edgeSay(e, "Thanks, I've noted that and will use it when I choose options for you.");
      }
      if (status == 'awaiting_you' || since < edgeStep) return;
      final first = '${e['coordinator']}'.split(' ').first;
      final id = e['user_id'];
      if (status == 'new') {
        _edgeEvent(e, 'contacted', 'coordinator');
        _edgeSay(
          e,
          'Hi, this is $first from FMD Edge. Thanks for your request. I\'m looking at verified dentists in '
          '${e['area']} who can see you ${'${e['timing']}'.toLowerCase()}. I\'ll write here when I have options.',
        );
        _notify(id, 'appointments', 'FMD Edge', 'Your coordinator is in touch', '/edge/${e['ref']}');
      } else if (status == 'contacted') {
        _edgeEvent(e, 'coordinating', 'coordinator', 'Checking verified dentists and their open times.');
      } else {
        final options = _edgeOptions(e);
        if (options.isEmpty) {
          _edgeSay(e, "I couldn't find an open time yet. I'll keep looking and write to you.");
          e['stage_at'] = _now();
          return;
        }
        e['proposals'] = options;
        _edgeEvent(e, 'awaiting_you', 'coordinator', 'Options ready. Nothing is booked until you choose one.');
        _edgeSay(e, "I've found ${options.length} options for you. Have a look and choose the one you like.");
        _notify(id, 'appointments', 'FMD Edge', 'Your coordinator has options for you', '/edge/${e['ref']}');
      }
      e['stage_at'] = _now();
    }
  }

  String _digits(String s) => s.replaceAll(RegExp(r'[\s-]'), '').replaceFirst(RegExp(r'^\+91'), '');

  _Res _edgeRoutes(String m, List<String> seg, J b, J me) {
    final mine = objs(_edgeList).where((e) => e['user_id'] == me['id']).toList();
    if (m == 'GET' && seg.length == 1 && seg[0] == 'config') {
      return _Res(200, {
        'needs': _edgeNeeds,
        'timings': _edgeTimings,
        'languages': _edgeLanguages,
        'budgets': _edgeBudgets,
        'best_times': _edgeBestTimes,
        'methods': _edgeMethods,
      });
    }
    if (m == 'GET' && seg.isEmpty) {
      for (final e in mine) {
        _edgeAdvance(e);
      }
      return _Res(200, [for (final e in mine.reversed) _edgeRead(e)]);
    }
    if (m == 'POST' && seg.isEmpty) {
      final need = _edgeNeeds.where((n) => n['id'] == b['need']).firstOrNull;
      final area = '${b['area'] ?? ''}'.trim();
      final method = '${b['method']}';
      final value = '${b['value'] ?? ''}'.trim();
      final alt = '${b['alt'] ?? ''}'.trim();
      final notes = '${b['notes'] ?? ''}'.trim();
      if (need == null) _invalid('Choose what you need help with.');
      if (area.isEmpty) _invalid('Tell us your area or city.');
      if (!_edgeTimings.contains(b['timing'])) _invalid("Choose when you'd like help.");
      if (!_edgeMethods.contains(method)) _invalid('Choose how we should contact you.');
      final phone = RegExp(r'^[6-9]\d{9}$');
      if (method == 'email'
          ? !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(value)
          : !phone.hasMatch(_digits(value))) {
        _invalid(method == 'email' ? 'Enter an email address we can reach you on.' : 'Enter a 10-digit mobile number.');
      }
      if (alt.isNotEmpty && !phone.hasMatch(_digits(alt))) {
        _invalid('Enter a 10-digit mobile number as the alternate number, or leave it empty.');
      }
      if (alt.isNotEmpty && method != 'email' && _digits(alt) == _digits(value)) {
        _invalid('The alternate number must be different from the main number.');
      }
      if (notes.length > 500) _invalid('Keep the note under 500 characters.');
      if (b['consent'] != true) _invalid('Agree to FMD Edge contacting you about this request.');
      if (mine.where((e) => !const ['confirmed', 'closed', 'cancelled'].contains(e['status'])).length >= 3) {
        _conflict('You already have 3 open requests. Finish or cancel one first.');
      }
      final now = _now();
      final ref = _id('e');
      final e = <String, dynamic>{
        'ref': 'EDGE-${ref.substring(ref.length - 5).toUpperCase()}',
        'user_id': me['id'],
        'created_at': now,
        'stage_at': now,
        'round': 0,
        'coordinator': 'Asha from FMD Edge',
        'need_id': need['id'],
        'need': need['label'],
        'area': area,
        'timing': b['timing'],
        'for_whom': b['for_whom'] == 'family' ? 'family' : 'me',
        'language': _edgeLanguages.contains(b['language']) ? b['language'] : 'Any',
        'budget': _edgeBudgets.contains(b['budget']) ? b['budget'] : 'Not sure',
        'notes': notes.isEmpty ? null : notes,
        'contact': {
          'method': method,
          'value': value,
          'alt': alt.isEmpty ? null : alt,
          'best_time': _edgeBestTimes.contains(b['best_time']) ? b['best_time'] : 'Any time',
        },
        'status': 'new',
        'events': [
          {'at': now, 'status': 'new', 'by': 'you'},
        ],
        'messages': <dynamic>[],
        'proposals': <dynamic>[],
        'appointment_id': null,
      };
      _edgeList.add(e);
      return _Res(201, _edgeRead(e));
    }
    final e = mine.where((e) => e['ref'] == (seg.isEmpty ? null : seg[0])).firstOrNull;
    if (e == null) _notFound('We could not find that request.');
    _edgeAdvance(e);
    final open = !const ['confirmed', 'closed', 'cancelled'].contains(e['status']);
    if (m == 'GET' && seg.length == 1) return _Res(200, _edgeRead(e));
    if (m == 'POST' && seg.length == 2 && seg[1] == 'messages') {
      final t = '${b['text'] ?? ''}'.trim();
      if (t.isEmpty) _invalid('Write a message first.');
      if (!open) _conflict('This request is finished. Start a new one if you need more help.');
      (e['messages'] as List).add({'at': _now(), 'from': 'you', 'text': t.length > 500 ? t.substring(0, 500) : t});
      // the acknowledgement is counted from this message
      if (e['status'] != 'awaiting_you') e['stage_at'] = _now();
      return _Res(200, _edgeRead(e));
    }
    if (m == 'POST' && seg.length == 2 && seg[1] == 'cancel') {
      if (e['status'] == 'cancelled') return _Res(200, _edgeRead(e));
      if (!open) _conflict('This request is already finished.');
      _edgeEvent(e, 'cancelled', 'you');
      return _Res(200, _edgeRead(e));
    }
    if (m == 'POST' && seg.length == 4 && seg[1] == 'proposals' && seg[3] == 'respond') {
      if (e['status'] != 'awaiting_you') _conflict("There's nothing to answer right now.");
      final props = objs(e['proposals']);
      final p = props.where((p) => p['id'] == seg[2] && p['status'] == 'pending').firstOrNull;
      if (p == null) _notFound('That option is no longer open.');
      if (b['accept'] == true) {
        final pid = p['public_id'] as String;
        if (!_slotOpen(pid, '${p['date']}', '${p['time']}', '${p['clinic_id']}')) {
          p['status'] = 'declined';
          _edgeSay(e, 'That time was just taken. I will find you another.');
          e['round'] = (e['round'] as int) + 1;
          _edgeEvent(e, 'coordinating', 'coordinator', 'That time was taken. Looking again.');
          e['stage_at'] = _now();
          _conflict('That time was just taken. Your coordinator will find another.');
        }
        final a = <String, dynamic>{
          'clinic_id': p['clinic_id'],
          'clinic_name': p['clinic_name'],
          'clinic_area': p['clinic_area'],
          'clinic_address': _venues(pid).firstWhere((v) => v['id'] == p['clinic_id'])['address'],
          'id': _id('appt'),
          'user_id': me['id'],
          'public_id': pid,
          'dentist_name': p['dentist_name'],
          'date': p['date'],
          'time': p['time'],
          'reason': 'consultation',
          'note': 'Arranged by FMD Edge (${e['ref']})',
          'status': 'confirmed',
          'created_at': _now(),
        };
        _appointmentList.add(a);
        _notifyBooking(a, 'New appointment', 'Arranged by FMD Edge');
        p['status'] = 'accepted';
        for (final o in props.where((o) => o['status'] == 'pending')) {
          o['status'] = 'not_needed';
        }
        e['appointment_id'] = a['id'];
        _edgeEvent(e, 'confirmed', 'you', 'You chose ${p['dentist_name']}. The visit is in your appointments.');
        _edgeSay(
          e,
          'Done. Your visit with ${p['dentist_name']} is booked at ${p['clinic_name']}. Fees are paid at the clinic.',
        );
        _notify(me['id'], 'appointments', 'FMD Edge', 'Your visit is arranged', '/appointments');
      } else {
        p['status'] = 'declined';
        if (props.every((o) => o['status'] != 'pending')) {
          e['round'] = (e['round'] as int) + 1;
          _edgeEvent(e, 'coordinating', 'you', 'You passed on these options. Your coordinator will look again.');
          _edgeSay(e, "No problem. I'll look for other options and get back to you.");
          e['stage_at'] = _now();
        }
      }
      return _Res(200, _edgeRead(e));
    }
    _notFound('Not Found');
  }
}
