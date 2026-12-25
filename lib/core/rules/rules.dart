/// Phase 1 rules, ported from `docs/reference/rules.js`, which is itself ported line by line from
/// the backend (main-websie/server @ bef000c) and the backend team's client. Same function names,
/// same messages. The server always checks too: these only save a round trip and drive display.
library;

import 'package:phone_numbers_parser/phone_numbers_parser.dart';

// client/shared/src/countries.ts and client/shared/src/components/PhoneField.tsx; server: app/core/phone.py.
// The server stores E.164, reads a number typed without "+" as Indian, and accepts these 50 countries.

typedef Country = ({String code, String name, String dial});

const defaultCountry = 'IN';

const _countryTable = <String, (String, String)>{
  'IN': ('India', '+91'),
  'AE': ('United Arab Emirates', '+971'),
  'AT': ('Austria', '+43'),
  'AU': ('Australia', '+61'),
  'BD': ('Bangladesh', '+880'),
  'BE': ('Belgium', '+32'),
  'BH': ('Bahrain', '+973'),
  'BR': ('Brazil', '+55'),
  'BT': ('Bhutan', '+975'),
  'CA': ('Canada', '+1'),
  'CH': ('Switzerland', '+41'),
  'CN': ('China', '+86'),
  'DE': ('Germany', '+49'),
  'DK': ('Denmark', '+45'),
  'ES': ('Spain', '+34'),
  'FJ': ('Fiji', '+679'),
  'FR': ('France', '+33'),
  'GB': ('United Kingdom', '+44'),
  'HK': ('Hong Kong', '+852'),
  'ID': ('Indonesia', '+62'),
  'IE': ('Ireland', '+353'),
  'IL': ('Israel', '+972'),
  'IT': ('Italy', '+39'),
  'JP': ('Japan', '+81'),
  'KE': ('Kenya', '+254'),
  'KR': ('South Korea', '+82'),
  'KW': ('Kuwait', '+965'),
  'LK': ('Sri Lanka', '+94'),
  'MU': ('Mauritius', '+230'),
  'MV': ('Maldives', '+960'),
  'MX': ('Mexico', '+52'),
  'MY': ('Malaysia', '+60'),
  'NG': ('Nigeria', '+234'),
  'NL': ('Netherlands', '+31'),
  'NO': ('Norway', '+47'),
  'NP': ('Nepal', '+977'),
  'NZ': ('New Zealand', '+64'),
  'OM': ('Oman', '+968'),
  'PH': ('Philippines', '+63'),
  'PK': ('Pakistan', '+92'),
  'PL': ('Poland', '+48'),
  'PT': ('Portugal', '+351'),
  'QA': ('Qatar', '+974'),
  'SA': ('Saudi Arabia', '+966'),
  'SE': ('Sweden', '+46'),
  'SG': ('Singapore', '+65'),
  'TH': ('Thailand', '+66'),
  'TR': ('Türkiye', '+90'),
  'US': ('United States', '+1'),
  'ZA': ('South Africa', '+27'),
};

/// India first, then A to Z by name (the order of the web's country picker).
final List<Country> countries = () {
  final all = [for (final e in _countryTable.entries) (code: e.key, name: e.value.$1, dial: e.value.$2)];
  all.sort((a, b) {
    if (a.code == defaultCountry) return -1;
    if (b.code == defaultCountry) return 1;
    return a.name.compareTo(b.name);
  });
  return List<Country>.unmodifiable(all);
}();

bool isSupportedCountry(String? code) => code != null && _countryTable.containsKey(code);

Country countryFor(String? code) => countries.firstWhere((c) => c.code == code, orElse: () => countries.first);

/// Places that share another country's numbering and count as that country (server: _SAME_AS).
const _sameAs = {'GG': 'GB', 'JE': 'GB', 'IM': 'GB'};

PhoneNumber? _parse(String mobile, String country) {
  var value = mobile.trim();
  if (value.startsWith('00')) value = '+${value.substring(2)}';
  final iso = isSupportedCountry(country) ? country : defaultCountry;
  try {
    return PhoneNumber.parse(value, destinationCountry: IsoCode.values.byName(iso));
  } catch (_) {
    return null;
  }
}

String? _region(PhoneNumber n) => _sameAs[n.isoCode.name] ?? n.isoCode.name;

/// E.164 form of a typed mobile number. A number starting with "+" keeps its own country code;
/// anything else is read in [country] (India by default, as the server does).
String toPhone(String mobile, [String country = defaultCountry]) {
  final parsed = _parse(mobile, country);
  if (parsed != null) return parsed.international;
  return '${countryFor(country).dial}${mobile.replaceAll(RegExp(r'\D'), '')}';
}

/// The server's rule for a new number: a valid number from one of the 50 countries.
String? phoneProblem(String mobile, [String country = defaultCountry]) {
  final parsed = _parse(mobile, country);
  if (parsed == null || !parsed.isValid()) {
    return country == defaultCountry && !mobile.trim().startsWith('+')
        ? 'Enter a valid 10-digit mobile number, e.g. 98765 43210, or pick your country.'
        : 'Enter a valid mobile number for the country you picked.';
  }
  return isSupportedCountry(_region(parsed)) ? null : "We don't accept phone numbers from this country yet.";
}

/// A stored E.164 number split for editing: its country and the number without the code.
({String country, String national}) splitPhone(String? e164) {
  if (e164 == null || e164.isEmpty) return (country: defaultCountry, national: '');
  try {
    final p = PhoneNumber.parse(e164);
    final region = _region(p);
    if (isSupportedCountry(region)) return (country: region!, national: p.format(format: PhoneNumberFormat.nsn));
  } catch (_) {}
  return (country: defaultCountry, national: e164.replaceFirst('+91', ''));
}

/// "+919876543210" → "+91 98765 43210"; other countries in their international format.
String phoneDisplay(String e164) {
  try {
    final p = PhoneNumber.parse(e164);
    if (p.isoCode == IsoCode.IN) return '+91 ${p.nsn.substring(0, 5)} ${p.nsn.substring(5)}';
    return p.format();
  } catch (_) {
    return e164;
  }
}

/// The number without its country code, spaced for display: "98765 43210".
String nationalDisplay(String e164) => splitPhone(e164).national;

// client/shared/src/components/PasswordStrength.tsx (server: schemas/auth.py Password)
final List<(String, bool Function(String))> passwordRules = [
  ('8+ characters', (p) => p.length >= 8),
  ('a lowercase letter', (p) => RegExp('[a-z]').hasMatch(p)),
  ('an uppercase letter', (p) => RegExp('[A-Z]').hasMatch(p)),
  ('a number', (p) => RegExp('[0-9]').hasMatch(p)),
  ('a special character', (p) => RegExp('[^A-Za-z0-9]').hasMatch(p)),
];

String? passwordProblem(String p) {
  final missing = [
    for (final (label, ok) in passwordRules)
      if (!ok(p)) label,
  ];
  return missing.isEmpty ? null : 'Password needs ${missing.join(', ')}.';
}

// client/shared/src/identity.ts
String? emailProblem(String v) => RegExp(r'^\S+@\S+\.\S+$').hasMatch(v.trim()) ? null : 'Enter a valid email address.';

({String identifier, String? problem}) resolveIdentifier(String raw) {
  final value = raw.trim();
  if (value.contains('@')) {
    final email = value.toLowerCase();
    return (identifier: email, problem: emailProblem(email));
  }
  // The sign-in fields have no country picker: a number outside India starts with "+".
  final problem = phoneProblem(value);
  return (
    identifier: toPhone(value),
    problem: problem == null
        ? null
        : 'Enter a valid mobile number or email. Outside India? Start with + and your country code.',
  );
}

// client/shared/src/components/AddressFields.tsx (addressProblem)
String? addressProblem(Map<String, String?> a) {
  String v(String k) => a[k] ?? '';
  final parts = ['address_line1', 'address_line2', 'landmark', 'city', 'state', 'postal_code'];
  if (!parts.any((k) => v(k).trim().isNotEmpty)) return null;
  final india = a['country'] == 'IN';
  final missing = [
    for (final (label, key) in [
      ('flat / house', 'address_line1'),
      ('city', 'city'),
      ('state', 'state'),
      (india ? 'PIN code' : 'postal code', 'postal_code'),
    ])
      if (v(key).trim().isEmpty) label,
  ];
  if (missing.isNotEmpty) {
    return 'Add the ${missing.join(', ')} to complete your address, or clear it.';
  }
  final pin = v('postal_code').trim();
  if (india && !RegExp(r'^[1-9][0-9]{5}$').hasMatch(pin)) return 'Enter a valid 6-digit PIN code.';
  if (!india && !RegExp(r'^[A-Za-z0-9][A-Za-z0-9 -]{1,9}$').hasMatch(pin)) {
    return 'Enter a valid postal code.';
  }
  return null;
}

// server/app/services/invitation_service.py mask_email
String maskEmail(String email) {
  final at = email.indexOf('@');
  final local = email.substring(0, at);
  final domain = email.substring(at + 1);
  final stars = local.length - 1 < 3 ? 3 : local.length - 1;
  return '${local.isEmpty ? '' : local[0]}${'*' * stars}@$domain';
}

// server/app/services/dentist_ids.py: FMD-D- + 7 random digits + a Damm check digit
const _damm = [
  [0, 3, 1, 7, 5, 9, 8, 6, 4, 2],
  [7, 0, 9, 2, 1, 5, 4, 8, 6, 3],
  [4, 2, 0, 6, 8, 7, 1, 3, 5, 9],
  [1, 7, 5, 0, 9, 8, 3, 4, 2, 6],
  [6, 1, 2, 3, 0, 4, 5, 9, 7, 8],
  [3, 6, 7, 4, 2, 0, 9, 5, 8, 1],
  [5, 8, 6, 9, 7, 2, 0, 1, 3, 4],
  [8, 9, 4, 5, 3, 6, 2, 0, 1, 7],
  [9, 4, 3, 8, 6, 1, 7, 2, 0, 5],
  [2, 5, 8, 1, 4, 3, 6, 7, 9, 0],
];
int damm(String digits) => digits.split('').fold(0, (i, d) => _damm[i][int.parse(d)]);
bool isValidPublicId(String id) => RegExp(r'^FMD-D-[1-9][0-9]{7}$').hasMatch(id) && damm(id.substring(6)) == 0;

// server/app/core/dental_councils.py normalise_registration_no
String normaliseRegNo(String v) => v.replaceAll(RegExp(r'[\s\-/._]'), '').toUpperCase();

// server/app/core/degrees.py
String cleanCollege(String name) => name.replaceAll(RegExp(r'\s+'), ' ').trim().replaceAll(RegExp(r'[\s.,;:\-]+$'), '');

const mdsAfterBdsYears = 3;

/// [degrees]: maps with `degree` and `year`.
List<String> yearProblems(
  List<Map<String, dynamic>> degrees,
  int? registrationYear, [
  String registrationType = 'permanent',
]) {
  final problems = <String>[];
  final bds = degrees.where((d) => d['degree'] == 'BDS').firstOrNull;
  if (bds != null) {
    final bdsYear = bds['year'] as int;
    final early = degrees
        .where((d) => d['degree'] == 'MDS' && (d['year'] as int) < bdsYear + mdsAfterBdsYears)
        .firstOrNull;
    if (early != null) {
      problems.add(
        'Your MDS (${early['year']}) must be at least $mdsAfterBdsYears years after your '
        'BDS ($bdsYear). Check both years of passing.',
      );
    }
    if (registrationType == 'permanent' && registrationYear != null && bdsYear > registrationYear) {
      problems.add(
        "Your BDS ($bdsYear) can't be after the year you registered with the council "
        '($registrationYear). Check both years.',
      );
    }
  }
  return problems;
}

typedef Req = ({String key, String label, bool done});

/// server/app/services/verification_service.py requirements(), with KYC_PROVIDER=manual as in
/// production: identity is a photo ID our team checks by hand. Display only: prefer the server's `requirements`.
/// [dp]: `council`, `registration_year`. [c]: the case JSON (or null). [todayIso]: yyyy-mm-dd.
List<Req> requirements(Map<String, dynamic>? dp, Map<String, dynamic>? c, String todayIso) {
  final docs = (c?['documents'] as List? ?? []).cast<Map<String, dynamic>>();
  final quals = (c?['qualifications'] as List? ?? []).cast<Map<String, dynamic>>();
  final kinds = docs.map((d) => d['kind']).toSet();
  final certified = docs.where((d) => d['kind'] == 'degree_certificate').map((d) => d['qualification_id']).toSet();
  final reqs = <Req>[
    (
      key: 'registration',
      label: 'Council, registration number and year',
      done: dp != null && dp['council'] != null && dp['registration_year'] != null,
    ),
    (
      key: 'registration_certificate',
      label: 'Registration certificate',
      done: kinds.contains('registration_certificate'),
    ),
    (key: 'bds', label: 'BDS degree', done: quals.any((q) => q['degree'] == 'BDS')),
    (
      key: 'degree_certificates',
      label: 'A certificate for every degree you listed',
      done: quals.isNotEmpty && quals.every((q) => q['carried_over'] == true || certified.contains(q['id'])),
    ),
  ];
  if (c != null) {
    for (final p in yearProblems(
      quals,
      dp?['registration_year'] as int?,
      c['registration_type'] as String? ?? 'permanent',
    )) {
      reqs.add((key: 'degree_years', label: p, done: false));
    }
    if (c['name_differs'] == true) {
      reqs.add((key: 'name_change_proof', label: 'Proof of name change', done: kinds.contains('name_change_proof')));
    }
    final until = c['registration_valid_until'] as String?;
    if (until != null && until.compareTo(todayIso) < 0) {
      reqs.add((
        key: 'renewal_receipt',
        label: 'Registration renewal receipt',
        done: kinds.contains('renewal_receipt'),
      ));
    }
  }
  reqs.add((key: 'identity', label: 'A photo ID (our team checks it by hand)', done: kinds.contains('id_card')));
  return reqs;
}

/// client/shared/src/types/verification.ts ID_TYPE_LABELS: the photo IDs the server takes (`id_type`).
const idTypes = {
  'aadhaar_masked': 'Aadhaar (number masked)',
  'pan': 'PAN card',
  'voter_id': 'Voter ID',
  'passport': 'Passport',
  'driving_licence': 'Driving licence',
};

const editableStatuses = ['draft', 'needs_info'];
bool canSubmit(Map<String, dynamic>? dp, Map<String, dynamic>? c, String todayIso) =>
    c != null && editableStatuses.contains(c['status']) && requirements(dp, c, todayIso).every((r) => r.done);

// server/app/services/profile_service.py _completeness
({int percent, List<String> missing}) completeness(Map<String, dynamic> dp, bool hasPhoto) {
  int len(String k) => (dp[k] as List? ?? []).length;
  final about = dp['about'] as String?;
  final checks = [
    ('Profile photo', hasPhoto),
    ('Verified registration', dp['verification_status'] == 'verified'),
    ('About you', about != null && about.length >= 50),
    ('Areas of practice', len('practice_areas') > 0),
    ('Treatments offered', len('treatments') >= 3),
    ('Languages you speak', len('languages') > 0),
    ('Experience', len('experience') > 0),
  ];
  final done = checks.where((c) => c.$2).length;
  return (
    percent: (100 * done / checks.length).round(),
    missing: [
      for (final c in checks)
        if (!c.$2) c.$1,
    ],
  );
}

// client/shared/src/types/providers.ts experienceLine (search card and public profile)
String? experienceLine(int? years, int? specialist) {
  if (years == null) return null;
  String y(int n) => n == 1 ? '1 year' : '$n years';
  final total = years < 1 ? 'Less than a year' : y(years);
  return specialist != null && specialist != 0 ? '$total experience · $specialist as specialist' : '$total experience';
}

// client/main/src/components/profile/ProfileHub.tsx Header (the dentist's own view)
String? hubExperienceLine(int? years, int? specialist) {
  if (years == null) return null;
  return '$years year${years == 1 ? '' : 's'} experience'
      '${specialist != null ? ' ($specialist as specialist)' : ''}';
}

// client/shared/src/types/user.ts degreeTitle; client/main/.../dentists/parts.tsx drName
String degreeTitle(String degree, String? specialtyName) => specialtyName != null ? '$degree · $specialtyName' : degree;
String drName(String name) => RegExp(r'^dr\.?\s', caseSensitive: false).hasMatch(name) ? name : 'Dr. $name';

// server/app/core/languages.py search()
/// Lower-case and strip combining marks (NFKD + \p{M} in the JS). Dart has no NFKD, so the
/// common Latin accents are folded by table; Indic scripts pass through unchanged (as in NFKD,
/// their vowel signs are marks only when decomposed, which the API's data never needs).
String fold(String text) {
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final r in lower.runes) {
    final ch = String.fromCharCode(r);
    out.write(_accents[ch] ?? (_isCombining(r) ? '' : ch));
  }
  return out.toString();
}

bool _isCombining(int r) => r >= 0x0300 && r <= 0x036F;
const _accents = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ā': 'a',
  'ç': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ī': 'i',
  'ñ': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ō': 'o',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ū': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ś': 's',
  'ṣ': 's',
  'ṭ': 't',
  'ḍ': 'd',
  'ṇ': 'n',
  'ṛ': 'r',
  'ḥ': 'h',
  'ṃ': 'm',
};

/// A language row as the API's catalogue holds it: [code, name, native, aliases].
typedef LangRow = (String code, String name, String? native, List<String> aliases);

List<LangRow> searchLanguages(List<LangRow> all, List<String> commonCodes, String query, [int limit = 20]) {
  final q = fold(query.trim());
  final byCode = {for (final l in all) l.$1: l};
  if (q.isEmpty) return commonCodes.map((c) => byCode[c]!).take(limit).toList();
  int rank(String code) => commonCodes.contains(code) ? commonCodes.indexOf(code) : 999;
  int? score(LangRow l) {
    if (q == l.$1) return 0;
    int? best;
    final names = [l.$2, if (l.$3 != null) l.$3!, ...l.$4];
    for (var i = 0; i < names.length; i++) {
      final f = fold(names[i]);
      int? s;
      if (f.startsWith(q)) {
        s = i == 0 ? 1 : 2;
      } else if (f.split(RegExp(r'\s+')).any((w) => w.startsWith(q))) {
        s = 3;
      } else if (f.contains(q)) {
        s = 4;
      }
      if (s != null) best = best == null ? s : (s < best ? s : best);
    }
    return best;
  }

  final scored = [
    for (final l in all)
      if (score(l) case final s?) (s, l),
  ];
  scored.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    if (c != 0) return c;
    final r = rank(a.$2.$1).compareTo(rank(b.$2.$1));
    if (r != 0) return r;
    return a.$2.$2.compareTo(b.$2.$2);
  });
  return scored.take(limit).map((e) => e.$2).toList();
}

// server/app/services/dentist_profile_items.py _clean + replace_section limits
const sectionNames = {
  'practice_area': 'Areas of practice',
  'treatment': 'Treatments offered',
  'award': 'Awards and recognitions',
  'membership': 'Memberships',
  'experience': 'Experience',
};
const itemLimits = {'treatment': 60, 'practice_area': 10, 'award': 30, 'membership': 30, 'experience': 30};

/// [entries]: maps with `code`, `title`, `organisation`, `start_year`, `end_year`.
String? itemsProblem(String kind, List<Map<String, dynamic>> entries, int thisYear) {
  final name = sectionNames[kind]!;
  if (entries.length > itemLimits[kind]!) return '$name: add up to ${itemLimits[kind]}.';
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    String fail(String m) => '$name, entry ${i + 1}: $m';
    final start = e['start_year'] as int?;
    final end = e['end_year'] as int?;
    if ((start ?? 0) > thisYear || (end ?? 0) > thisYear) {
      return fail("the year can't be in the future");
    }
    final code = e['code'] as String?;
    if (kind == 'practice_area' || (kind == 'treatment' && code != null && code.isNotEmpty)) {
      continue;
    }
    final title = ((e['title'] as String?) ?? '').trim();
    if (kind == 'treatment') {
      if (title.length < 3 || title.length > 100) {
        return fail('name the treatment in 3 to 100 characters');
      }
      continue;
    }
    if (title.length < 2) {
      return fail(
        const {
          'award': 'name the award',
          'membership': 'name the association',
          'experience': 'add your role, e.g. Consultant dentist',
        }[kind]!,
      );
    }
    if (kind == 'experience') {
      if (((e['organisation'] as String?) ?? '').trim().isEmpty) {
        return fail('add the clinic, hospital or college');
      }
      if (start == null) return fail('add the year you started');
      if (end != null && end < start) return fail('the end year is before the start year');
    }
  }
  if (kind == 'practice_area' || kind == 'treatment') {
    final keys = [
      for (final e in entries)
        (e['code'] as String?)?.isNotEmpty == true ? e['code'] : ((e['title'] as String?) ?? '').trim().toLowerCase(),
    ];
    if (keys.toSet().length != keys.length) return '$name: each one can only be added once.';
  }
  return null;
}

/// client/main/src/components/verification/VerificationBanner.tsx describe()
class BannerSpec {
  const BannerSpec({
    required this.tone,
    required this.eyebrow,
    required this.title,
    required this.body,
    required this.cta,
    this.note,
    this.checklist = const [],
    this.progress,
  });
  final String tone; // brand | warning | info | danger
  final String eyebrow, title, body, cta;
  final String? note;
  final List<String> checklist;
  final ({int done, int total})? progress;
}

const _notStarted = BannerSpec(
  tone: 'brand',
  eyebrow: 'Action required',
  title: 'Verify yourself as a dentist',
  body:
      'You signed up as a dentist. Get your registration verified so patients can find and book '
      'you, with a “Registration verified” badge on your profile. Four short steps, about 10 '
      'minutes.',
  checklist: [
    'State Dental Council registration certificate',
    'BDS (and any MDS) degree certificate',
    'One photo ID: masked Aadhaar, PAN, voter ID, passport or driving licence',
  ],
  cta: 'Start verification',
);

BannerSpec? banner(
  String status,
  Map<String, dynamic>? c,
  List<Req> reqs,
  bool canSubmitNow,
  String Function(String iso) fmtDate,
) {
  final s = c?['status'] as String?;
  if (s == 'needs_info') {
    return BannerSpec(
      tone: 'warning',
      eyebrow: 'Action needed',
      title: 'Our verification team needs more information',
      body: 'Update your application with what was asked for and resubmit.',
      note: c!['decision_note'] as String?,
      cta: 'Update application',
    );
  }
  if (status == 'verified') return null;
  if (s == 'submitted' || s == 'in_review') {
    final at = c!['submitted_at'] as String?;
    final when = at != null ? fmtDate(at) : null;
    return BannerSpec(
      tone: 'info',
      eyebrow: s == 'in_review' ? 'Under review' : 'Submitted',
      title: 'Your verification is being reviewed',
      body:
          '${when != null ? 'Submitted on $when. ' : ''}Our team checks your registration with '
          "your State Dental Council, usually within 2 working days. You'll see the decision here.",
      cta: 'View application',
    );
  }
  if (s == 'rejected') {
    return BannerSpec(
      tone: 'danger',
      eyebrow: 'Not approved',
      title: "We couldn't verify your registration",
      body:
          'Review the reason below, correct your details or documents, and submit a new '
          'application.',
      note: c!['decision_note'] as String?,
      cta: 'Start a new application',
    );
  }
  if (s == 'draft') {
    final done = reqs.where((r) => r.done).length;
    if (done == 0) return _notStarted;
    return BannerSpec(
      tone: 'brand',
      eyebrow: 'Verification in progress',
      title: 'Finish verifying your registration',
      body: canSubmitNow
          ? "Everything's in place. Review your application and submit it to our verification team."
          : 'Your progress is saved. Pick up where you left off.',
      progress: reqs.isEmpty ? null : (done: done, total: reqs.length),
      checklist: reqs.where((r) => !r.done).map((r) => r.label).take(3).toList(),
      cta: canSubmitNow ? 'Review and submit' : 'Continue verification',
    );
  }
  return _notStarted;
}

// server: schemas review.py REJECT_REASONS
const rejectReasons = {
  'registration_not_found': "We couldn't find this registration on the council's register.",
  'registration_mismatch': "The registration details don't match the certificate.",
  'registration_lapsed': "This registration has lapsed and hasn't been renewed.",
  'documents_not_genuine': "We couldn't accept these documents as genuine.",
  'identity_mismatch': "The identity check didn't match the registered dentist.",
  'duplicate_account': 'This registration is already verified on another FMD account.',
};
