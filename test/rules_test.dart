// Mirrors ../fmd-website/phone_prototype/tests/test-p1.mjs: the ported rules against answers
// recorded from the real backend (test/fixtures/api-recorded-session.json = docs/reference copy).
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fmd_app/core/rules/rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final truth = jsonDecode(File('test/fixtures/api-recorded-session.json').readAsStringSync()) as Map<String, dynamic>;
  final data = jsonDecode(File('test/fixtures/p1-data.json').readAsStringSync()) as Map<String, dynamic>;
  const today = '2026-11-29';
  String msg(String k) => truth['errors'][k]['error']['message'] as String;

  group('verification requirements and can_submit, state by state', () {
    final states = truth['states'] as Map<String, dynamic>;
    test('covers all 9 recorded states', () => expect(states.length, 9));
    for (final MapEntry(key: name, value: s) in states.entries) {
      final dp = name.startsWith('0_')
          ? <String, dynamic>{'council': null, 'registration_year': null}
          : <String, dynamic>{'council': 'KA', 'registration_year': 2016};
      test(name, () {
        final c = s['case'] as Map<String, dynamic>?;
        // Recorded before a photo ID was required, so identity is checked on its own below.
        List<Object?> others(Iterable<Map<String, dynamic>> reqs) => reqs.where((r) => r['key'] != 'identity').toList();
        expect(
          others(requirements(dp, c, today).map((r) => {'key': r.key, 'label': r.label, 'done': r.done})),
          others((s['requirements'] as List).cast()),
        );
        expect(canSubmit(dp, c, today), isFalse);
        final withId = c == null
            ? null
            : {
                ...c,
                'documents': [
                  ...c['documents'] as List,
                  {'kind': 'id_card', 'id_type': 'pan'},
                ],
              };
        expect(canSubmit(dp, withId, today), s['can_submit']);
        final identity = requirements(dp, withId, today).last;
        expect((identity.label, identity.done), ('A photo ID (our team checks it by hand)', c != null));
      });
    }
  });

  test('year rules: the exact messages the API sent', () {
    expect(
      yearProblems([
        {'degree': 'BDS', 'year': 2017},
      ], 2016),
      [msg('bds_after_registration')],
    );
    expect(
      yearProblems([
        {'degree': 'BDS', 'year': 2015},
        {'degree': 'MDS', 'year': 2016},
      ], 2016),
      [msg('mds_too_soon')],
    );
    expect(
      yearProblems(
        [
          {'degree': 'BDS', 'year': 2017},
        ],
        2016,
        'provisional',
      ),
      isEmpty,
    );
  });

  test('profile strength', () {
    final p = truth['dentist_profile_filled'] as Map<String, dynamic>;
    final c = completeness(p, false);
    expect({'percent': c.percent, 'missing': c.missing}, p['completeness']);
  });

  group('FMD Dentist IDs', () {
    final p = truth['dentist_profile_filled'] as Map<String, dynamic>;
    final id = p['public_id'] as String;
    test('recorded ids pass the Damm check', () {
      expect(isValidPublicId(id), isTrue);
      for (final k in (data['profiles'] as Map).keys) {
        expect(isValidPublicId(k as String), isTrue, reason: k);
      }
    });
    test('generated ids pass', () {
      final r = Random(1);
      for (var i = 0; i < 200; i++) {
        final body = '${1000000 + r.nextInt(9000000)}';
        expect(isValidPublicId('FMD-D-$body${damm(body)}'), isTrue);
      }
    });
    test('a one-digit typo fails', () {
      final last = int.parse(id[id.length - 1]);
      expect(isValidPublicId('${id.substring(0, id.length - 1)}${(last + 1) % 10}'), isFalse);
    });
  });

  test('specialist years on public profiles match the verified degrees', () {
    for (final d in (data['profiles'] as Map).values) {
      final mds = [
        for (final x in d['degrees'] as List)
          if (x['degree'] == 'MDS') x['year'] as int,
      ];
      expect(d['specialist_years'], mds.isEmpty ? null : 2026 - mds.reduce(min), reason: d['public_id'] as String);
    }
  });

  group('language search: same codes, same order as the API', () {
    final la = data['languagesAll'] as Map<String, dynamic>;
    final all = [
      for (final l in la['all'] as List)
        (l[0] as String, l[1] as String, l[2] as String?, (l[3] as List).cast<String>()),
    ];
    final common = (la['common'] as List).cast<String>();
    for (final MapEntry(key: q, value: want) in (truth['languages'] as Map).entries) {
      test('"$q"', () {
        final got = searchLanguages(all, common, q as String, 8).map((l) => l.$1).toList();
        expect(got, [for (final l in want as List) l['code']]);
      });
    }
  });

  test('section rules: the API messages', () {
    expect(
      itemsProblem('experience', [
        {'title': 'Consultant', 'organisation': null, 'start_year': 2018},
      ], 2026),
      msg('experience_no_org'),
    );
    expect(
      itemsProblem('treatment', [
        {'title': 'ab'},
      ], 2026),
      msg('treatment_short'),
    );
    expect(
      itemsProblem('practice_area', [
        for (var i = 0; i < 11; i++) {'code': 'a$i'},
      ], 2026),
      msg('areas_too_many'),
    );
  });

  group('client checks', () {
    test('phone', () {
      expect(toPhone('098765 43210'), '+919876543210');
      expect(toPhone('+91 98765 43210'), '+919876543210');
      expect(phoneProblem('98765 43210'), isNull);
      expect(phoneProblem('55512 34567'), isNotNull);
    });
    test('phone, other countries (the server accepts 50)', () {
      expect(toPhone('+44 7400 123456'), '+447400123456');
      expect(toPhone('0044 7400 123456'), '+447400123456');
      expect(toPhone('7400 123456', 'GB'), '+447400123456');
      expect(toPhone('(415) 555-2671', 'US'), '+14155552671');
      expect(phoneProblem('+44 7400 123456'), isNull);
      expect(phoneProblem('7400 123456', 'GB'), isNull);
      expect(phoneProblem('(415) 555-2671', 'US'), isNull);
      // India's own rule still holds, and the message says how to fix it
      expect(phoneProblem('55512 34567'), contains('10-digit'));
      // a real number from a country FMD doesn't accept
      expect(phoneProblem('+7 912 345 67 89'), "We don't accept phone numbers from this country yet.");
      // a wrong number for the picked country
      expect(phoneProblem('12345', 'GB'), 'Enter a valid mobile number for the country you picked.');
    });
    test('countries: 50, India first, then A to Z', () {
      expect(countries.length, 50);
      expect(countries.first.code, 'IN');
      final rest = countries.skip(1).map((c) => c.name).toList();
      expect(rest, [...rest]..sort());
      expect(countryFor('GB').dial, '+44');
      expect(isSupportedCountry('RU'), isFalse);
    });
    test('splitPhone and phoneDisplay', () {
      expect(splitPhone('+919876543210').country, 'IN');
      expect(splitPhone('+919876543210').national, '98765 43210');
      expect(splitPhone('+447400123456').country, 'GB');
      expect(splitPhone(null).country, 'IN');
      expect(phoneDisplay('+919876543210'), '+91 98765 43210');
      expect(phoneDisplay('+447400123456'), startsWith('+44'));
    });
    test('identifier', () {
      expect(resolveIdentifier(' A@B.Co ').identifier, 'a@b.co');
      expect(resolveIdentifier('a@b').problem, 'Enter a valid email address.');
      expect(resolveIdentifier('9876543210').identifier, '+919876543210');
      expect(resolveIdentifier('+44 7400 123456').identifier, '+447400123456');
      expect(resolveIdentifier('+44 7400 123456').problem, isNull);
      expect(resolveIdentifier('12345').problem, contains('Start with + and your country code'));
    });
    test('password', () {
      expect(
        passwordProblem('abc'),
        'Password needs 8+ characters, an uppercase letter, a number, a special character.',
      );
      expect(passwordProblem('Abcdef1!'), isNull);
    });
    test('address', () {
      expect(addressProblem({'country': 'IN'}), isNull);
      expect(
        addressProblem({'country': 'IN', 'city': 'Pune'}),
        'Add the flat / house, state, PIN code to complete your address, or clear it.',
      );
      expect(
        addressProblem({'country': 'IN', 'address_line1': '1', 'city': 'Pune', 'state': 'MH', 'postal_code': '012345'}),
        'Enter a valid 6-digit PIN code.',
      );
    });
    test('mask email, names, lines', () {
      expect(maskEmail('nikhil.joshi@gmail.com'), 'n***********@gmail.com');
      expect(maskEmail('ab@x.in'), 'a***@x.in');
      expect(drName('Dr. Asha'), 'Dr. Asha');
      expect(drName('Asha'), 'Dr. Asha');
      expect(experienceLine(18, 13), '18 years experience · 13 as specialist');
      expect(experienceLine(0, null), 'Less than a year experience');
      expect(hubExperienceLine(10, 7), '10 years experience (7 as specialist)');
      expect(normaliseRegNo('mp/4567 2015'), 'MP45672015');
      expect(cleanCollege('  Govt  Dental College, '), 'Govt Dental College');
    });
  });
}
