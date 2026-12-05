part of 'demo_backend.dart';

// Phase 2, demo only (docs/apis-phase2.md): a dentist can see patients at more than one clinic, on different days and
// at different times (mornings here, evenings there). Open times are therefore listed per clinic, the way a cinema
// app lists show times per theatre. The backend has none of this yet (docs/07-roadmap.md).

/// Other clinics a dentist may practise at: id, name, area, address, PIN code.
const _venuePool = [
  ('v-greenview', 'Greenview Dental Care', 'Koramangala', 'No. 44, 5th Block, 80 Feet Road', '560095'),
  ('v-pearl', 'Pearl Smile Clinic', 'Indiranagar', 'No. 210, CMH Road', '560038'),
  ('v-brightside', 'Brightside Dental Hospital', 'Whitefield', 'ITPL Main Road, Opp. Phoenix Mall', '560066'),
  ('v-orchid', 'Orchid Dental Studio', 'HSR Layout', 'No. 18, 27th Main, Sector 1', '560102'),
  ('v-sunrise', 'Sunrise Family Dentistry', 'Jayanagar', 'No. 9, 4th Block, 11th Main', '560011'),
  ('v-aura', 'Aura Dental Care', 'Marathahalli', 'Outer Ring Road, Near Innovative Multiplex', '560037'),
  ('v-crown', 'Crown & Co. Dental', 'Basavanagudi', 'No. 33, Bull Temple Road', '560004'),
  ('v-nova', 'Nova Dental Centre', 'Electronic City', 'Phase 1, Hosur Road', '560100'),
  ('v-lotus', 'Lotus Dental Clinic', 'Rajajinagar', 'No. 61, 2nd Block, Dr Rajkumar Road', '560010'),
  ('v-elite', 'Elite Smile Hub', 'Yelahanka', 'No. 7, New Town, Main Road', '560064'),
];

const _venueTags = [
  'Parking',
  'Wheelchair access',
  'Card & UPI',
  'Digital X-ray',
  'Kids friendly',
  'Sterile single-use kits',
  'AC waiting room',
];

extension DemoVenues on DemoBackend {
  int _hash(String s) => s.codeUnits.fold(7, (a, c) => (a * 31 + c) & 0x7fffffff);

  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String _clock(String hhmm) {
    final h = int.parse(hhmm.substring(0, 2)), m = hhmm.substring(3);
    final base = '${h % 12 == 0 ? 12 : h % 12}${m == '00' ? '' : ':$m'}';
    return '$base ${h < 12 ? 'am' : 'pm'}';
  }

  /// "Mon–Fri · 5 pm–8:30 pm", grouping days that share the same hours.
  String _timing(Map<String, dynamic> hours) {
    final parts = <String>[];
    var d = 1;
    while (d <= 7) {
      final blocks = hours['$d'] as List?;
      if (blocks == null) {
        d++;
        continue;
      }
      final key = blocks.map((b) => '${(b as List)[0]}-${b[1]}').join(',');
      var e = d;
      while (e < 7 && (hours['${e + 1}'] as List?)?.map((b) => '${(b as List)[0]}-${b[1]}').join(',') == key) {
        e++;
      }
      final days = d == e ? _dayNames[d - 1] : '${_dayNames[d - 1]}–${_dayNames[e - 1]}';
      parts.add(
        '$days · ${blocks.map((b) => '${_clock((b as List)[0] as String)}–${_clock(b[1] as String)}').join(', ')}',
      );
      d = e + 1;
    }
    return parts.join('  ·  ');
  }

  /// Where [publicId] sees patients, each with the days and hours there. One clinic for some dentists, two or three for
  /// others (the same dentist: mornings at one place, evenings at another, a day at a third).
  List<J> _venues(String publicId) {
    final primary = _providerClinic(publicId);
    final h = _hash(publicId);
    // The demo dentist always shows the two-clinic case.
    final variant =
        _accounts.any((a) => a['id'] == 'demo-dentist' && (a['dentist_profile'] as J?)?['public_id'] == publicId)
        ? 1
        : (primary != null && data.locations[publicId] == null ? 0 : const [0, 1, 2, 3, 1, 1][h % 6]);
    Map<String, dynamic> hours(Iterable<int> days, List<List<String>> blocks) => {
      for (var d = 1; d <= 7; d++) '$d': days.contains(d) ? blocks : null,
    };
    final pool = [..._venuePool];
    J pick(int salt) => () {
      final p = pool[(_hash('$publicId$salt')) % pool.length];
      pool.remove(p);
      return {'id': p.$1, 'name': p.$2, 'area': p.$3, 'address': p.$4, 'city': 'Bengaluru', 'pincode': p.$5};
    }();
    final home = primary == null
        ? pick(1)
        : {
            'id': 'main',
            'name': primary['name'] ?? 'Clinic',
            'area': primary['area'] ?? '',
            'address': primary['address'] ?? '',
            'city': primary['city'] ?? '',
            'pincode': primary['pincode'] ?? '',
          };
    final List<(J, Map<String, dynamic>)> placed = switch (variant) {
      0 => [
        (
          home,
          () {
            // The clinic's own timetable as it is; a clinic with none listed keeps the usual Mon–Sat 10 to 7.
            final ph = primary?['hours'] as Map?;
            return {
              for (var d = 1; d <= 7; d++)
                '$d': () {
                  final h = ph == null ? (d <= 6 ? const ['10:00', '19:00'] : null) : ph['$d'] as List?;
                  return h == null ? null : [List<String>.from(h)];
                }(),
            };
          }(),
        ),
      ],
      1 => [
        (
          home,
          hours(
            [1, 2, 3, 4, 5, 6],
            [
              ['09:00', '13:00'],
            ],
          ),
        ),
        (
          pick(2),
          hours(
            [1, 2, 3, 4, 5],
            [
              ['17:00', '20:30'],
            ],
          ),
        ),
      ],
      2 => [
        (
          home,
          hours(
            [1, 3, 5],
            [
              ['10:00', '18:00'],
            ],
          ),
        ),
        (
          pick(2),
          hours(
            [2, 4, 6],
            [
              ['10:00', '18:00'],
            ],
          ),
        ),
      ],
      _ => [
        (
          home,
          hours(
            [1, 2, 3, 4, 5],
            [
              ['09:00', '13:00'],
            ],
          ),
        ),
        (
          pick(2),
          hours(
            [1, 2, 3, 4, 5],
            [
              ['17:00', '20:00'],
            ],
          ),
        ),
        (
          pick(3),
          hours(
            [6],
            [
              ['10:00', '16:00'],
            ],
          ),
        ),
      ],
    };
    return [
      for (final (v, hrs) in placed)
        () {
          final hv = _hash('$publicId${v['id']}');
          return {
            ...v,
            'distance_km': double.parse((0.8 + (hv % 70) / 10).toStringAsFixed(1)),
            'fee': 300 + 50 * (hv % 9),
            'tags': <String>{for (var i = 0; i < 3; i++) _venueTags[(hv ~/ (i + 2) + i * 3) % _venueTags.length]}
                .toList(),
            'hours': hrs,
            'timing': _timing(hrs),
          };
        }(),
    ];
  }

  /// Every half hour inside a clinic's hours that day, with how full it is: open, few left, or full (already booked or
  /// simply no room). Times less than two hours ahead are left out.
  List<J> _venueDay(String publicId, J venue, String date, Set<String> taken, DateTime earliest) {
    final d = DateTime.parse(date);
    final blocks = ((venue['hours'] as Map)['${d.weekday}'] as List?) ?? const [];
    int mins(String t) => int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3));
    String hhmm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
    final out = <J>[];
    for (final b in blocks) {
      for (var m = mins((b as List)[0] as String); m + 30 <= mins(b[1] as String); m += 30) {
        final t = hhmm(m);
        if (!DateTime.parse('${date}T$t:00+05:30').isAfter(earliest)) continue;
        final r = _hash('$publicId$date$t') % 100;
        final state = taken.contains('$date $t') || r < 14 ? 'full' : (r < 30 ? 'few' : 'open');
        out.add({'time': t, 'state': state});
      }
    }
    return out;
  }

  /// A week of open times, per clinic, with the old flat `slots` list (every bookable time) kept alongside.
  List<J> _openDays(String publicId) {
    final earliest = DateTime.now().add(const Duration(hours: 2));
    final today = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    final taken = {
      for (final a in _appointments)
        if (a['public_id'] == publicId && a['status'] != 'cancelled') '${a['date']} ${a['time']}',
    };
    final venues = _venues(publicId);
    final days = <J>[];
    for (var i = 0; i < 7; i++) {
      final date = today.add(Duration(days: i)).toIso8601String().substring(0, 10);
      final perVenue = <J>[];
      final flat = <String>{};
      for (final v in venues) {
        final slots = _venueDay(publicId, v, date, taken, earliest);
        if (slots.isEmpty) continue;
        perVenue.add({...v, 'slots': slots}..remove('hours'));
        flat.addAll([
          for (final s in slots)
            if (s['state'] != 'full') s['time'] as String,
        ]);
      }
      if (flat.isNotEmpty) days.add({'date': date, 'slots': flat.toList()..sort(), 'venues': perVenue});
    }
    return days;
  }

  /// Is [time] on [date] bookable at [clinicId] (any clinic when null)?
  bool _slotOpen(String publicId, String date, String time, String? clinicId) => _openDays(publicId).any(
    (d) =>
        d['date'] == date &&
        objs(d['venues']).any(
          (v) =>
              (clinicId == null || v['id'] == clinicId) &&
              objs(v['slots']).any((s) => s['time'] == time && s['state'] != 'full'),
        ),
  );
}
