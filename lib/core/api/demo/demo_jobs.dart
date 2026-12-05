part of 'demo_backend.dart';

// FMD Jobs, as on the website (src/sample/jobs.ts and applications.ts): two spaces, Dentist roles and Clinic team,
// never mixed; every listing is free and runs 30 days; "verified" shows only where FMD checked the employer.
// No backend yet: the proposed endpoints live under /jobs here.
//   GET /jobs/home · GET /jobs?space&q&role&city&type&experience · GET /jobs/{id} · GET /jobs/employers/{id}
//   POST /jobs/{id}/apply · /save · /report · GET /jobs/applications (mine) · GET /jobs/mine (my listings)
//   POST /jobs · /jobs/{id}/close · /renew · GET /jobs/{id}/applicants · PATCH /jobs/{id}/applicants/{app}
//   GET/PUT /jobs/career

const _dentistRoles = {
  'associate': 'Associate dentist',
  'specialist': 'Specialist (MDS)',
  'locum': 'Locum dentist',
  'educator': 'Clinical educator',
};
const _listingDays = 30;
const _appStatuses = ['seen', 'shortlisted', 'declined'];
const _jobReports = {'fake', 'fees', 'misleading', 'discrimination', 'expired', 'other'};

Map<String, dynamic> _emp(
  String id,
  String kind,
  String name,
  bool verified,
  String? clinic,
  String logo,
  List<String> photos,
  String about,
  String city, [
  String? size,
]) => {
  'id': id,
  'kind': kind,
  'name': name,
  'verified': verified,
  'clinic_id': clinic,
  'logo': logo,
  'photos': photos,
  'about': about,
  'city': city,
  'size': ?size,
};

final _employers = <String, Map<String, dynamic>>{
  'kor': _emp(
    'kor',
    'clinic',
    'Demo Dental Studio',
    true,
    'kor',
    'DS',
    ['clinic-room', 'tools-set', 'hyg-clinician', 'smile-child'],
    'A busy four-chair general practice in Koramangala with a strong mentoring culture.',
    'Bengaluru',
    '12 people',
  ),
  'hsr': _emp(
    'hsr',
    'clinic',
    'Demo Ortho Care',
    true,
    'hsr',
    'OC',
    ['clinic-colour', 'kids-exam', 'brush-kid'],
    'Braces and clear aligners for teens and adults, with in-house scanning.',
    'Bengaluru',
    '8 people',
  ),
  'smile-studio': _emp(
    'smile-studio',
    'clinic',
    'Smile Studio Dental',
    true,
    'smile-studio',
    'SS',
    ['tray-setup', 'hyg-loupes', 'implant-crowns', 'cbct'],
    'Four chairs, one calm team in Indiranagar. Same-day appointments on Saturdays; FMD Clinic OS runs our day.',
    'Bengaluru',
    '15 people',
  ),
  'bnd': _emp(
    'bnd',
    'clinic',
    'Demo Seaside Dental',
    true,
    'bnd',
    'SD',
    ['kids-visit', 'crown-teeth', 'smile-girl'],
    'A family practice by the sea in Bandra West, open seven days.',
    'Mumbai',
    '10 people',
  ),
  'bjh': _emp(
    'bjh',
    'clinic',
    'Demo Pearl Dental',
    true,
    'bjh',
    'PD',
    ['rct-dam', 'lab-model', 'tools-set'],
    'Family dentistry and cosmetic care in Banjara Hills since 2009.',
    'Hyderabad',
    '14 people',
  ),
  'skt': _emp(
    'skt',
    'clinic',
    'Demo Capital Dental',
    true,
    'skt',
    'CD',
    ['cbct', 'implant-overdenture', 'tray-setup', 'student-clinic'],
    'Multi-speciality dental care in South Delhi, with an implant suite and CBCT.',
    'Delhi NCR',
    '22 people',
  ),
  'ady': _emp(
    'ady',
    'clinic',
    'Demo Adyar Smiles',
    false,
    null,
    'AS',
    ['kids-chair', 'brush-trio', 'toothpaste'],
    'A neighbourhood clinic in Adyar that trains new graduates every year.',
    'Chennai',
    '6 people',
  ),
  'aligner': _emp(
    'aligner',
    'company',
    'Demo Aligner Brand',
    false,
    null,
    'AB',
    ['lab-aligner', 'aligners-pair', 'lab-bench'],
    'Clear aligner treatment planning and training for clinics across India.',
    'Pune',
    '120 people',
  ),
  'kavya-reddy': _emp(
    'kavya-reddy',
    'dentist',
    'Dr. Kavya Reddy',
    true,
    null,
    'KR',
    ['whitening-tray', 'shade-guide'],
    'A cosmetic practice run by Dr. Kavya Reddy: whitening, bonding and veneers.',
    'Hyderabad',
  ),
};

/// The sample listings, as on the website. `ago` is days since posted.
List<Map<String, dynamic>> _seedJobs() {
  final now = DateTime.now().toUtc();
  Map<String, dynamic> j(
    String id,
    String title,
    String role,
    String type,
    String emp,
    String city,
    String area,
    String qual,
    int years,
    List<int>? pay,
    int ago,
    String about,
    List<String> day,
    List<String> need, {
    List<String> perks = const [],
    String? spec,
  }) {
    final at = now.subtract(Duration(days: ago));
    return {
      'id': id,
      'title': title,
      'role': role,
      'space': _dentistRoles.containsKey(role) ? 'dentist' : 'team',
      'type': type,
      'employer': _employers[emp],
      'city': city,
      'area': area,
      'description': about,
      'day_to_day': day,
      'requirements': need,
      'benefits': perks,
      'qualification': qual,
      'specialization': ?spec,
      'min_years': years,
      'salary': pay == null ? null : {'min': pay[0], 'max': pay[1]},
      'posted_at': at.toIso8601String(),
      'expires_at': at.add(const Duration(days: _listingDays)).toIso8601String(),
      'status': 'active',
      'posted_by': null,
      'applicants': <dynamic>[],
    };
  }

  return [
    j(
      'job-assoc-kor',
      'Associate dentist, general practice',
      'associate',
      'full_time',
      'kor',
      'Bengaluru',
      'Koramangala',
      'BDS',
      2,
      [45000, 70000],
      3,
      "Join a busy four-chair practice. You'll see your own patients for check-ups, fillings and root canals, with a senior dentist on hand.",
      [
        'Your own list of 10–14 patients a day',
        'Rotary endodontics with a senior to review cases',
        'Monthly case discussions with the team',
      ],
      [
        'BDS, registered with a state dental council',
        'Comfortable with rotary endodontics',
        'Kannada or Hindi helpful',
      ],
      perks: ['Paid CDE courses', 'Incentive on treatment completed', 'Sundays off'],
    ),
    j(
      'job-ortho-hsr',
      'Consultant orthodontist, 2 days a week',
      'specialist',
      'part_time',
      'hsr',
      'Bengaluru',
      'HSR Layout',
      'MDS',
      5,
      null,
      6,
      'Take on our braces and aligner cases on Tuesdays and Saturdays, with an intraoral scanner and a dedicated assistant.',
      [
        'New consultations and treatment plans',
        'Aligner case set-ups on the planning software',
        'Reviews and wire changes',
      ],
      ['MDS (Orthodontics)', 'Aligner certification preferred'],
      perks: ['Per-case fee plus a fixed day rate', 'Your own assistant on clinic days'],
      spec: 'Orthodontics',
    ),
    j(
      'job-assoc-smile',
      'Associate dentist',
      'associate',
      'full_time',
      'smile-studio',
      'Bengaluru',
      'Indiranagar',
      'BDS',
      1,
      [50000, 75000],
      1,
      'A calm, well-run practice looking for a dentist who explains things well. Everything runs on FMD Clinic OS, so your notes, charts and bills are in one place.',
      [
        'General dentistry for families and working professionals',
        'Clear treatment plans that patients actually understand',
        'Saturday walk-in clinic once a month',
      ],
      ['BDS, registered', '1+ year in practice or a strong internship', 'Good with anxious patients'],
      perks: ['Fixed salary plus incentive', 'Paid CDE every year', 'Lunch at the clinic'],
    ),
    j(
      'job-implant-smile',
      'Visiting implantologist',
      'specialist',
      'contract',
      'smile-studio',
      'Bengaluru',
      'Indiranagar',
      'MDS',
      4,
      null,
      5,
      'We plan implants in-house and want a visiting specialist two Thursdays a month.',
      ['Surgical placement with our assistant', 'Planning reviews on CBCT', 'Follow-up reviews'],
      [
        'MDS (Periodontics, Prosthodontics or Oral Surgery) or a recognised implant fellowship',
        'Own surgical kit preferred',
      ],
      spec: 'Implantology or periodontics',
    ),
    j(
      'job-locum-skt',
      'Locum dentist, weekends',
      'locum',
      'contract',
      'skt',
      'Delhi NCR',
      'Saket',
      'BDS',
      2,
      [4000, 5000],
      12,
      'Cover Saturday and Sunday clinics for three months while our associate is on leave.',
      ['General dentistry and emergencies', 'Handing over cleanly to the weekday team'],
      ['BDS, registered', 'Own transport'],
    ),
    j(
      'job-endo-bjh',
      'Consultant endodontist',
      'specialist',
      'part_time',
      'bjh',
      'Hyderabad',
      'Banjara Hills',
      'MDS',
      3,
      null,
      2,
      'Microscope-assisted root canal treatment, three mornings a week.',
      ['Referred endodontic cases from our general dentists', 'Retreatments under the microscope'],
      ['MDS (Conservative Dentistry and Endodontics)', 'Microscope experience'],
      perks: ['Fixed fee per case', 'Flexible mornings'],
      spec: 'Endodontics',
    ),
    j(
      'job-assoc-bnd',
      'Associate dentist, family practice',
      'associate',
      'full_time',
      'bnd',
      'Mumbai',
      'Bandra West',
      'BDS',
      2,
      [55000, 80000],
      4,
      'Children to grandparents: a varied list in a practice that has served Bandra for twenty years.',
      ['Check-ups, fillings and extractions', 'Paediatric patients two afternoons a week'],
      ['BDS, registered', 'Marathi or Hindi'],
    ),
    j(
      'job-educator-aligner',
      'Clinical educator, clear aligners',
      'educator',
      'full_time',
      'aligner',
      'Pune',
      'Koregaon Park',
      'BDS',
      2,
      [60000, 90000],
      9,
      'Train clinics on aligner planning software and case selection. Travel across Maharashtra.',
      ['Hands-on workshops at partner clinics', 'Reviewing case set-ups with dentists', 'Building training material'],
      ['BDS or MDS, registered', 'Good presentation skills'],
      perks: ['Travel allowance', 'Health insurance'],
    ),
    j(
      'job-cosmetic-kavya',
      'Associate, cosmetic dentistry',
      'associate',
      'full_time',
      'kavya-reddy',
      'Hyderabad',
      'Jubilee Hills',
      'BDS',
      3,
      [60000, 90000],
      7,
      "Work alongside me on whitening, bonding and veneer cases. I'll train you in my approach to natural-looking smiles.",
      ['Smile design consultations', 'Composite bonding and whitening', 'Photography for every case'],
      ['BDS, registered', 'An eye for detail and a portfolio of composite work'],
    ),
    j(
      'job-expired',
      'Associate dentist (old listing)',
      'associate',
      'full_time',
      'kor',
      'Bengaluru',
      'Whitefield',
      'BDS',
      0,
      null,
      45,
      'Expired.',
      ['-', '-'],
      [],
    ),
    j(
      'job-assist-kor',
      'Dental assistant',
      'assistant',
      'full_time',
      'kor',
      'Bengaluru',
      'Koramangala',
      'Diploma',
      0,
      [18000, 25000],
      1,
      'Chairside assistance for general and surgical work, instrument care and sterilisation.',
      ['Preparing the room and instruments', 'Assisting chairside', 'Sterilisation logs'],
      ['Diploma in dental mechanics or hygiene, or chairside experience', 'Willing to learn surgical assisting'],
    ),
    j(
      'job-hyg-bnd',
      'Dental hygienist',
      'hygienist',
      'full_time',
      'bnd',
      'Mumbai',
      'Bandra West',
      'Diploma',
      2,
      [25000, 35000],
      8,
      'Scaling, polishing and patient education for a family practice.',
      ['Hygiene appointments', 'Teaching brushing and flossing', 'Recall reminders'],
      ['Diploma in Dental Hygiene', 'Marathi or Hindi'],
    ),
    j(
      'job-desk-bjh',
      'Front desk coordinator',
      'front_desk',
      'full_time',
      'bjh',
      'Hyderabad',
      'Banjara Hills',
      'Any',
      0,
      [20000, 26000],
      4,
      'Greet patients, manage the calendar and explain estimates clearly.',
      ['Welcoming patients', 'Booking and reminders', 'Bills and payments'],
      ['Good English and Telugu', 'Calm with anxious patients'],
    ),
    j(
      'job-intern-ady',
      'Internship for BDS graduates',
      'intern',
      'full_time',
      'ady',
      'Chennai',
      'Adyar',
      'BDS',
      0,
      [10000, 12000],
      2,
      'Six months of supervised practice across general dentistry.',
      ['Supervised patient care', 'Weekly case presentations'],
      ['BDS completed or in internship year', 'Tamil helpful'],
    ),
    j(
      'job-assist-smile',
      'Chairside assistant',
      'assistant',
      'full_time',
      'smile-studio',
      'Bengaluru',
      'Indiranagar',
      'Diploma',
      1,
      [20000, 28000],
      2,
      "Assist our dentists and keep the rooms running smoothly. We'll train you on FMD Clinic OS.",
      ['Chairside assisting', 'Sterilisation', 'Stock checks'],
      ['Chairside experience', 'Kannada or Hindi'],
      perks: ['Uniforms provided', 'Annual bonus'],
    ),
    j(
      'job-desk-smile',
      'Patient coordinator',
      'front_desk',
      'full_time',
      'smile-studio',
      'Bengaluru',
      'Indiranagar',
      'Any',
      1,
      [22000, 30000],
      6,
      'Be the first person patients meet, on the phone and at the desk.',
      ['Calls and WhatsApp', 'Calendar on FMD Clinic OS', 'Explaining estimates'],
      ['Clear English and Kannada', 'A year at a front desk'],
    ),
    j(
      'job-manager-skt',
      'Clinic manager',
      'manager',
      'full_time',
      'skt',
      'Delhi NCR',
      'Saket',
      'Any',
      5,
      [45000, 65000],
      10,
      'Run day-to-day operations for a 22-person multi-speciality clinic.',
      ['Rosters and stock', 'Patient experience', 'Monthly reports for the owners'],
      ['5+ years running a clinic or hospital department'],
    ),
    j(
      'job-hyg-hsr',
      'Hygienist, part time',
      'hygienist',
      'part_time',
      'hsr',
      'Bengaluru',
      'HSR Layout',
      'Diploma',
      1,
      [15000, 20000],
      5,
      'Three days a week of hygiene appointments for our orthodontic patients.',
      ['Cleaning around braces', 'Oral hygiene coaching'],
      ['Diploma in Dental Hygiene'],
    ),
    j(
      'job-sales-aligner',
      'Clinic partnerships coordinator',
      'other',
      'full_time',
      'aligner',
      'Pune',
      'Koregaon Park',
      'Any',
      2,
      [35000, 50000],
      3,
      'Look after our partner clinics in Pune and Mumbai.',
      ['Visiting clinics', 'Coordinating training days'],
      ['2+ years in healthcare sales or support'],
    ),
  ];
}

/// Sample applicants for Smile Studio's two listings, so an owner has someone to look at.
void _seedApplicants(List<Map<String, dynamic>> jobs) {
  Map<String, dynamic> a(
    String id,
    String name,
    String head,
    String note,
    String status,
    int hoursAgo, {
    String? council,
    String? reg,
    String degrees = 'Diploma in Dental Hygiene',
  }) {
    final at = DateTime.now().toUtc().subtract(Duration(hours: hoursAgo)).toIso8601String();
    return {
      'id': 'app-$id',
      'user_id': 'cand-$id',
      'name': name,
      'note': note,
      'status': status,
      'at': at,
      'snapshot': {
        'name': name,
        'headline': head,
        'qualifications': [degrees],
        'city': 'Bengaluru',
        'council': ?council,
        'registration_no': ?reg,
        'cv': '$id-cv.pdf',
      },
    };
  }

  void add(String job, List<Map<String, dynamic>> xs) =>
      (jobs.firstWhere((j) => j['id'] == job)['applicants'] as List).addAll(xs);
  add('job-assoc-smile', [
    a(
      'meera',
      'Dr. Meera Nair',
      'General dentist, 3 years',
      "I'd love to work in a practice that explains treatment plans well.",
      'sent',
      5,
      council: 'Kerala State Dental Council',
      reg: 'KL-20871',
      degrees: 'BDS',
    ),
    a(
      'rahul',
      'Dr. Rahul Varma',
      'Associate dentist, 5 years',
      'Rotary endo is my strength.',
      'seen',
      30,
      council: 'Karnataka State Dental Council',
      reg: 'KA-11204',
      degrees: 'BDS',
    ),
    a(
      'sana',
      'Dr. Sana Qureshi',
      'Endodontics postgraduate',
      'Happy to start in a month.',
      'shortlisted',
      52,
      council: 'Telangana State Dental Council',
      reg: 'TS-30982',
      degrees: 'BDS, MDS',
    ),
    a(
      'vikram',
      'Dr. Vikram Singh',
      'Recent graduate',
      'Finished my internship this year.',
      'declined',
      80,
      council: 'Karnataka State Dental Council',
      reg: 'KA-40117',
      degrees: 'BDS',
    ),
  ]);
  add('job-assist-smile', [
    a('divya', 'Divya Shetty', 'Dental assistant, 4 years', "I've used FMD Clinic OS at my current job.", 'sent', 3),
    a('arun', 'Arun Kumar', 'Chairside assistant, 2 years', '', 'seen', 26),
  ]);
}

extension DemoJobs on DemoBackend {
  List<Map<String, dynamic>> get _allJobs {
    final b = _biz;
    final jobs = (b['listings'] ??= (() {
      final s = _seedJobs();
      _seedApplicants(s);
      return s;
    })());
    return (jobs as List).cast<Map<String, dynamic>>();
  }

  J _per(String key) => (_biz[key] ??= <String, dynamic>{}) as J;

  bool _isLive(J j, DateTime now) => j['status'] == 'active' && DateTime.parse(j['expires_at'] as String).isAfter(now);

  String _state(J j) => j['status'] == 'closed'
      ? 'closed'
      : (DateTime.parse(j['expires_at'] as String).isAfter(DateTime.now()) ? 'active' : 'expired');

  bool _canApplyTo(J me, J job) =>
      job['space'] != 'dentist' || ((me['dentist_profile'] as J?)?['verification_status'] == 'verified');

  /// May this viewer read the applicants of the job and answer them (owner of the clinic, or who posted it)?
  bool _ownsJob(J me, J job) => _postersFor(me).any((p) => p == job['posted_by'] || p == (job['employer'] as J)['id']);

  /// The job as one viewer sees it: the listing, whether they applied or kept it, and whether they may apply.
  J _jobView(J job, J me) {
    final apps = objs(job['applicants']);
    final mine = apps.where((x) => x['user_id'] == me['id']).firstOrNull;
    final owner = _ownsJob(me, job);
    return {
      for (final e in job.entries)
        if (e.key != 'applicants') e.key: e.value,
      'state': _state(job),
      'can_apply': _canApplyTo(me, job),
      'application': mine == null ? null : {'id': mine['id'], 'status': mine['status'], 'at': mine['at']},
      'saved': ((_per('saved')[me['id']] as List?) ?? const []).contains(job['id']),
      'mine': owner,
      if (owner) ...{'applicant_count': apps.length, 'new_count': apps.where((x) => x['status'] == 'sent').length},
    };
  }

  J _careerOf(J me) {
    final saved = _per('career')[me['id']] as J?;
    final dp = me['dentist_profile'] as J?;
    final degrees = dp == null ? '' : objs(dp['degrees']).map((d) => d['degree']).join(', ');
    return {
      'name': me['full_name'],
      'phone': me['phone'] ?? '',
      'email': me['email'] ?? '',
      'city': me['city'] ?? '',
      'headline': '',
      'qualifications': degrees,
      'council': dp?['council'] == null ? '' : '${data.councils['${dp!['council']}'] ?? dp['council']}',
      'registration_no': dp?['registration_no'] ?? '',
      'cv': null,
      ...?saved,
    };
  }

  List<String> _gaps(J p, String space) => [
    if ('${p['name']}'.trim().isEmpty) 'Name',
    if ('${p['phone']}'.trim().isEmpty) 'Phone',
    if ('${p['email']}'.trim().isEmpty) 'Email',
    if ('${p['city']}'.trim().isEmpty) 'City',
    if ('${p['qualifications']}'.trim().isEmpty) 'Qualifications',
    if (p['cv'] == null) 'CV',
    if (space == 'dentist' && ('${p['council']}'.trim().isEmpty || '${p['registration_no']}'.trim().isEmpty))
      'Dental council registration',
  ];

  List<J> _byNewest(Iterable<J> xs) => xs.toList()..sort((a, b) => '${b['posted_at']}'.compareTo('${a['posted_at']}'));

  _Res _jobRoutes(String m, List<String> seg, J b, Map<String, String> q, J me) {
    final all = _allJobs;
    final now = DateTime.now();
    final posters = _postersFor(me);

    if (m == 'GET' && seg.isEmpty) {
      final t = (q['q'] ?? '').trim().toLowerCase();
      final items = _byNewest(
        all.where(
          (j) =>
              _isLive(j, now) &&
              (q['space'] == null || q['space']!.isEmpty || j['space'] == q['space']) &&
              (t.isEmpty ||
                  [
                    j['title'],
                    (j['employer'] as J)['name'],
                    j['area'],
                    j['city'],
                    j['description'],
                    j['specialization'] ?? '',
                  ].any((x) => '$x'.toLowerCase().contains(t))) &&
              (q['role'] == null || q['role']!.isEmpty || j['role'] == q['role']) &&
              (q['city'] == null || q['city']!.isEmpty || j['city'] == q['city']) &&
              (q['type'] == null || q['type']!.isEmpty || j['type'] == q['type']) &&
              (q['experience'] == null ||
                  q['experience']!.isEmpty ||
                  (j['min_years'] as int) <= (int.tryParse(q['experience']!) ?? 99)),
        ),
      );
      return _Res(200, {
        'items': [for (final j in items) _jobView(j, me)],
        'total': items.length,
      });
    }
    if (m == 'GET' && seg.length == 1 && seg[0] == 'home') {
      final open = all.where((j) => _isLive(j, now));
      return _Res(200, {
        'counts': {
          'dentist': open.where((j) => j['space'] == 'dentist').length,
          'team': open.where((j) => j['space'] == 'team').length,
        },
        'featured': [
          for (final id in ['smile-studio', 'skt', 'bjh', 'bnd', 'kor', 'aligner']) _employers[id],
        ],
        'can_post': posters.isNotEmpty,
        'is_dentist': me['dentist_profile'] != null,
      });
    }
    if (m == 'GET' && seg.length == 2 && seg[0] == 'employers') {
      final e = _employers[seg[1]];
      if (e == null) _notFound("This employer isn't on FMD");
      final open = _byNewest(all.where((j) => _isLive(j, now) && (j['employer'] as J)['id'] == seg[1]));
      return _Res(200, {
        'employer': e,
        'jobs': [for (final j in open) _jobView(j, me)],
      });
    }
    if (m == 'GET' && seg.length == 1 && seg[0] == 'applications') {
      final mine = <J>[];
      for (final j in all) {
        for (final a in objs(j['applicants'])) {
          if (a['user_id'] == me['id']) {
            mine.add({'id': a['id'], 'status': a['status'], 'at': a['at'], 'job': _jobView(j, me)});
          }
        }
      }
      mine.sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
      return _Res(200, {'items': mine});
    }
    if (m == 'GET' && seg.length == 1 && seg[0] == 'mine') {
      if (posters.isEmpty) _forbid('Complete your verification first: only verified dentists can post jobs.');
      final mine = _byNewest(all.where((j) => _ownsJob(me, j)));
      return _Res(200, {
        'items': [for (final j in mine) _jobView(j, me)],
        'posters': [
          for (final p in posters)
            {'id': p, 'name': _clinics.where((c) => c['id'] == p).firstOrNull?['name'] ?? me['full_name']},
        ],
      });
    }
    if (seg.length == 1 && seg[0] == 'career') {
      if (m == 'GET') {
        final p = _careerOf(me);
        return _Res(200, {
          'profile': p,
          'gaps': {'dentist': _gaps(p, 'dentist'), 'team': _gaps(p, 'team')},
        });
      }
      if (m == 'PUT') {
        final email = '${b['email'] ?? ''}'.trim().toLowerCase();
        if (email.isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(email)) {
          _invalid('Enter a valid email.');
        }
        _per('career')[me['id'] as String] = {
          for (final k in ['name', 'phone', 'city', 'headline', 'qualifications', 'council', 'registration_no'])
            k: '${b[k] ?? ''}'.trim(),
          'email': email,
          'cv': b['cv'],
        };
        final p = _careerOf(me);
        return _Res(200, {
          'profile': p,
          'gaps': {'dentist': _gaps(p, 'dentist'), 'team': _gaps(p, 'team')},
        });
      }
    }
    if (m == 'POST' && seg.isEmpty) {
      if (posters.isEmpty) _forbid('Complete your verification first: only verified dentists can post jobs.');
      final by = '${b['by'] ?? posters.first}';
      if (!posters.contains(by)) _forbid('Post for your own clinic or practice.');
      final title = '${b['title'] ?? ''}'.trim();
      if (title.length < 5) _invalid('Give the job a title of at least 5 characters.');
      final role = '${b['role']}';
      const teamRoles = {'intern', 'assistant', 'hygienist', 'front_desk', 'manager', 'other'};
      if (!_dentistRoles.containsKey(role) && !teamRoles.contains(role)) _invalid('Choose a role.');
      final city = '${b['city'] ?? ''}';
      if (!const ['Bengaluru', 'Mumbai', 'Delhi NCR', 'Hyderabad', 'Chennai', 'Pune'].contains(city)) {
        _invalid('Choose a city.');
      }
      final about = '${b['description'] ?? ''}'.trim();
      if (about.length < 20) _invalid('Describe the job in at least 20 characters.');
      final lo = int.tryParse('${b['salary_min'] ?? ''}'), hi = int.tryParse('${b['salary_max'] ?? ''}');
      if ((lo != null || hi != null) && (lo == null || hi == null || lo < 0 || hi < lo)) {
        _invalid('Enter the salary range lowest first, or leave it empty.');
      }
      List<String> lines(Object? s) =>
          '${s ?? ''}'.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
      final clinic = _clinics.where((c) => c['id'] == by).firstOrNull;
      final name = '${clinic?['name'] ?? me['full_name']}';
      final initials = name
          .replaceFirst(RegExp(r'^(Dr\.?|Demo)\s+', caseSensitive: false), '')
          .split(RegExp(r'\s+'))
          .take(2)
          .map((w) => w.isEmpty ? '' : w[0].toUpperCase())
          .join();
      final at = DateTime.now().toUtc();
      final base = <String, dynamic>{
        'title': title,
        'role': role,
        'space': _dentistRoles.containsKey(role) ? 'dentist' : 'team',
        'type': '${b['type'] ?? 'full_time'}',
        'city': city,
        'area': '${b['area'] ?? ''}'.trim(),
        'description': about,
        'day_to_day': lines(b['day_to_day']),
        'requirements': lines(b['requirements']),
        'benefits': lines(b['benefits']),
        'qualification': '${b['qualification'] ?? 'Any'}',
        if ('${b['specialization'] ?? ''}'.trim().isNotEmpty) 'specialization': '${b['specialization']}'.trim(),
        'min_years': int.tryParse('${b['min_years'] ?? 0}') ?? 0,
        'salary': lo == null ? null : {'min': lo, 'max': hi},
      };
      final editing = b['id'] == null ? null : all.where((j) => j['id'] == b['id'] && _ownsJob(me, j)).firstOrNull;
      if (b['id'] != null && editing == null) _forbid('You can only edit your own postings.');
      if (editing != null) {
        editing.addAll(base);
        return _Res(200, _jobView(editing, me));
      }
      final job = <String, dynamic>{
        'id': _id('job'),
        ...base,
        'employer': {
          'id': by,
          'kind': clinic != null ? 'clinic' : 'dentist',
          'name': name,
          'verified': clinic != null,
          'clinic_id': clinic?['id'],
          'logo': initials.isEmpty ? 'FM' : initials,
          'photos': <String>[],
          'about': '',
          'city': city,
        },
        'posted_at': at.toIso8601String(),
        'expires_at': at.add(const Duration(days: _listingDays)).toIso8601String(),
        'status': 'active',
        'posted_by': me['id'],
        'applicants': <dynamic>[],
      };
      all.add(job);
      return _Res(201, _jobView(job, me));
    }

    final job = all.where((j) => j['id'] == seg.firstOrNull).firstOrNull;
    if (job == null) _notFound("This job isn't listed any more.");
    if (m == 'GET' && seg.length == 1) return _Res(200, _jobView(job, me));

    if (m == 'POST' && seg.length == 2 && seg[1] == 'save') {
      final list = ((_per('saved')[me['id']] ??= <dynamic>[]) as List);
      final saved = !list.contains(job['id']);
      saved ? list.add(job['id']) : list.remove(job['id']);
      return _Res(200, {'saved': saved});
    }
    if (m == 'POST' && seg.length == 2 && seg[1] == 'report') {
      final reason = '${b['reason'] ?? ''}';
      if (!_jobReports.contains(reason)) _invalid("Choose what's wrong.");
      if (reason == 'other' && '${b['note'] ?? ''}'.trim().isEmpty) _invalid("Tell us what's wrong.");
      final list = ((_per('reports')[me['id']] ??= <dynamic>[]) as List);
      if (list.contains(job['id'])) _conflict("You've already reported this job. FMD's team is reviewing it.");
      list.add(job['id']);
      return _Res(200, {'ok': true});
    }
    if (m == 'POST' && seg.length == 2 && seg[1] == 'apply') {
      if (!_canApplyTo(me, job)) _forbid('Dentist roles are for verified dentists.');
      if (_state(job) != 'active') _conflict("This job isn't open any more.");
      if (objs(job['applicants']).any((x) => x['user_id'] == me['id'])) _conflict("You've already applied.");
      final p = _careerOf(me);
      final gaps = _gaps(p, '${job['space']}');
      if (gaps.isNotEmpty) _invalid('Finish your profile first: ${gaps.join(', ')}');
      final note = '${b['note'] ?? ''}'.trim();
      if (note.length > 1000) _invalid('Keep the note under 1000 characters.');
      (job['applicants'] as List).add(<String, dynamic>{
        'id': _id('app'),
        'user_id': me['id'],
        'name': me['full_name'],
        'note': note,
        'status': 'sent',
        'at': _now(),
        'snapshot': {
          'name': p['name'],
          'headline': p['headline'],
          'qualifications': ['${p['qualifications']}'],
          'city': p['city'],
          if ('${p['council']}'.isNotEmpty) 'council': p['council'],
          if ('${p['registration_no']}'.isNotEmpty) 'registration_no': p['registration_no'],
          'cv': (p['cv'] as J?)?['name'],
        },
      });
      final clinic = _clinics.where((c) => c['id'] == (job['employer'] as J)['id']).firstOrNull;
      if (clinic != null) {
        _notifyClinic(clinic, 'clinic', 'New job application', '${job['title']}', '/jobs/mine', roles: ['owner']);
      } else if (job['posted_by'] != null) {
        _notify(job['posted_by'], 'clinic', 'New job application', '${job['title']}', '/jobs/mine');
      }
      return _Res(201, _jobView(job, me));
    }

    // Everything below is for whoever lists the job.
    if (!_ownsJob(me, job)) _forbid('Not your job.');
    if (m == 'POST' && seg.length == 2 && seg[1] == 'close') {
      job['status'] = 'closed';
      return _Res(200, _jobView(job, me));
    }
    if (m == 'POST' && seg.length == 2 && seg[1] == 'renew') {
      job
        ..['status'] = 'active'
        ..['expires_at'] = DateTime.now().toUtc().add(const Duration(days: _listingDays)).toIso8601String();
      return _Res(200, _jobView(job, me));
    }
    if (m == 'GET' && seg.length == 2 && seg[1] == 'applicants') {
      final apps = objs(job['applicants']);
      for (final a in apps) {
        if (a['status'] == 'sent') a['status'] = 'seen';
      }
      return _Res(200, {
        'items': [...apps]..sort((a, b) => '${b['at']}'.compareTo('${a['at']}')),
      });
    }
    if (m == 'PATCH' && seg.length == 3 && seg[1] == 'applicants') {
      final a = objs(job['applicants']).where((x) => x['id'] == seg[2]).firstOrNull;
      if (a == null) _notFound("This application doesn't exist any more.");
      if (!_appStatuses.contains('${b['status']}')) _invalid('Choose Seen, Shortlisted or Not this time.');
      a['status'] = b['status'];
      return _Res(200, a);
    }
    _notFound('Not Found');
  }
}
