part of 'demo_backend.dart';

// FMD AI's companion tools (no backend yet; the website keeps these in the browser): a treatment budget worksheet,
// the insurance claim checklist, your own reminders and your dental history. Yours alone: kept per account, never
// shared, never read by FMD AI. Estimates are not quotes; FMD can't confirm insurance cover; reminders imply no
// monitoring; deleting the history deletes all of it.
extension DemoTools on DemoBackend {
  static const _claimItems = 6;

  J _toolsFor(String tool) => ((_social['tools'] ??= <String, dynamic>{})[tool] ??= <String, dynamic>{}) as J;

  _Res _toolRoutes(String m, List<String> seg, J b, String uid) {
    final tool = seg.firstOrNull;
    final t = _toolsFor(tool ?? '');
    final id = seg.length > 1 ? seg[1] : null;
    switch (tool) {
      case 'budget':
        if (m == 'GET') return _Res(200, t[uid] ?? {'lines': [], 'discount': 0, 'insurance': 0, 'source': null});
        if (m == 'PUT') {
          for (final l in objs(b['lines'])) {
            if ('${l['label']}'.trim().isEmpty ||
                !((l['amount'] as num? ?? -1) >= 0) ||
                !((l['qty'] as num? ?? 0) >= 1)) {
              _invalid('Each line needs a name, an amount of ₹0 or more, and a quantity of at least 1.');
            }
          }
          return _Res(200, t[uid] = Map<String, dynamic>.from(b));
        }
      case 'checklist':
        if (m == 'GET') return _Res(200, {'ticks': t[uid] ?? List<bool>.filled(_claimItems, false)});
        if (m == 'PUT') {
          final ticks = (b['ticks'] as List?)?.map((x) => x == true).toList() ?? List<bool>.filled(_claimItems, false);
          return _Res(200, {'ticks': t[uid] = ticks});
        }
      case 'reminders':
        final all = (t[uid] ??= <dynamic>[]) as List<dynamic>;
        if (m == 'GET' && id == null) return _Res(200, all);
        if (m == 'POST' && id == null) {
          final today = DateTime.now().toIso8601String().substring(0, 10);
          final every = '${b['every']}';
          if ('${b['title'] ?? ''}'.trim().isEmpty) _invalid('Give the reminder a name.');
          if (!RegExp(r'^\d{2}:\d{2}$').hasMatch('${b['time']}')) _invalid('Choose a time.');
          final days = (b['days'] as num?)?.toInt() ?? 0;
          if (every == 'days' && (days < 2 || days > 90)) _invalid('Repeat every 2 to 90 days.');
          if (every == 'once' && ('${b['date'] ?? ''}'.isEmpty || '${b['date']}'.compareTo(today) < 0)) {
            _invalid('Choose a date from today on.');
          }
          all.add(<String, dynamic>{
            'id': _id('r'),
            'title': '${b['title']}'.trim(),
            'every': every,
            'days': days,
            'time': b['time'],
            'date': b['date'],
            'on': true,
          });
          return _Res(200, all);
        }
        if (m == 'PATCH' && id != null) {
          for (final r in objs(all).where((r) => r['id'] == id)) {
            if (b['on'] is bool) r['on'] = b['on'];
          }
          return _Res(200, all);
        }
        if (m == 'DELETE' && id != null) {
          all.removeWhere((r) => (r as Map)['id'] == id);
          return _Res(200, all);
        }
      case 'history':
        if (m == 'GET') return _Res(200, {'history': t[uid]});
        if (m == 'PUT') {
          if (objs(b['treatments']).any((x) => '${x['what']}'.trim().isEmpty)) {
            _invalid('Each past treatment needs a name.');
          }
          t[uid] = Map<String, dynamic>.from(b);
          return _Res(200, {'history': t[uid]});
        }
        if (m == 'DELETE') {
          t.remove(uid);
          return _Res(204);
        }
    }
    _notFound('Not Found');
  }
}
