// Mirrors server/app/schemas/user.py (UserRead, MeRead) and dentist_profile.py.
import 'json.dart';

class Workspace {
  Workspace.fromJson(J j)
    : clinicId = j['clinic_id'] as String,
      clinicName = j['clinic_name'] as String,
      role = j['role'] as String;
  final String clinicId, clinicName, role;
}

class Me {
  Me.fromJson(this.raw)
    : id = raw['id'] as String,
      fullName = raw['full_name'] as String,
      phone = raw['phone'] as String,
      email = raw['email'] as String?,
      emailVerified = raw['email_verified'] as bool? ?? false,
      mfaEnabled = raw['mfa_enabled'] as bool? ?? false,
      dateOfBirth = raw['date_of_birth'] as String?,
      gender = raw['gender'] as String?,
      addressLine1 = raw['address_line1'] as String?,
      addressLine2 = raw['address_line2'] as String?,
      landmark = raw['landmark'] as String?,
      city = raw['city'] as String?,
      state = raw['state'] as String?,
      stateName = raw['state_name'] as String?,
      postalCode = raw['postal_code'] as String?,
      country = raw['country'] as String? ?? 'IN',
      emergencyName = raw['emergency_contact_name'] as String?,
      emergencyPhone = raw['emergency_contact_phone'] as String?,
      photoUrl = raw['photo_url'] as String?,
      createdAt = DateTime.parse(raw['created_at'] as String),
      deletionScheduledFor = raw['deletion_scheduled_for'] as String?,
      dentistProfile = raw['dentist_profile'] == null ? null : DentistProfile.fromJson(raw['dentist_profile'] as J),
      workspaces = objs(raw['workspaces']).map(Workspace.fromJson).toList();

  final J raw;
  final String id, fullName, phone;
  final String? email, dateOfBirth, gender;
  final bool emailVerified, mfaEnabled;
  final String? addressLine1, addressLine2, landmark, city, state, stateName, postalCode;
  final String country;
  final String? emergencyName, emergencyPhone, photoUrl;
  final DateTime createdAt;

  /// Set while the account waits to be deleted: every other call answers 423, so only [KeepAccountScreen] shows.
  final String? deletionScheduledFor;
  final DentistProfile? dentistProfile;
  final List<Workspace> workspaces;

  /// "Dr. Meera Nair" greets as "Meera", not "Dr.".
  String get firstName =>
      fullName.trim().replaceFirst(RegExp(r'^dr\.?\s+', caseSensitive: false), '').split(RegExp(r'\s+')).first;
  bool get isDentist => dentistProfile != null;

  /// Demo accounts carry `account_kind` ('student', 'company'); the real API has none yet.
  String? get accountKind => raw['account_kind'] as String?;
  bool get isStudent => accountKind == 'student';
  bool get isCompany => accountKind == 'company';

  /// Owns or works at a clinic: their desk is the FMD Clinic OS app.
  bool get hasClinic => workspaces.isNotEmpty;

  /// Explore posts, job listings and other management are for dentists whose registration is verified.
  bool get canManage => dentistProfile?.verified ?? false;
  bool get hasAddress => addressLine1 != null && addressLine1!.isNotEmpty;

  /// Every field PATCH /me replaces (it replaces them all: send each one).
  J get personalDetails => {
    for (final k in const [
      'full_name',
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
    ])
      k: raw[k],
  };
}

class ProfileItem {
  ProfileItem.fromJson(J j)
    : id = j['id'] as String,
      kind = j['kind'] as String,
      code = j['code'] as String?,
      label = j['label'] as String,
      title = j['title'] as String?,
      organisation = j['organisation'] as String?,
      city = j['city'] as String?,
      startYear = j['start_year'] as int?,
      endYear = j['end_year'] as int?,
      hiddenReason = j['hidden_reason'] as String?;
  final String id, kind, label;
  final String? code, title, organisation, city, hiddenReason;
  final int? startYear, endYear;

  /// The write shape for PUT /me/dentist-profile/items/{kind}; `id` keeps FMD's decisions.
  J toWrite() => {
    'id': id,
    'code': code,
    'title': title,
    'organisation': organisation,
    'city': city,
    'start_year': startYear,
    'end_year': endYear,
  };
}

class Degree {
  Degree.fromJson(J j)
    : degree = j['degree'] as String,
      specialty = j['specialty'] as String?,
      specialtyName = j['specialty_name'] as String?,
      institute = j['institute'] as String,
      year = j['year'] as int;
  final String degree, institute;
  final String? specialty, specialtyName;
  final int year;
}

class LanguageOption {
  LanguageOption.fromJson(J j)
    : code = j['code'] as String,
      name = j['name'] as String,
      native = j['native'] as String?;
  final String code, name;
  final String? native;
  String get display => native != null && native != name ? '$name ($native)' : name;
}

class DentistProfile {
  DentistProfile.fromJson(this.raw)
    : publicId = raw['public_id'] as String,
      council = raw['council'] as String?,
      councilName = raw['council_name'] as String?,
      registrationNo = raw['registration_no'] as String?,
      registrationYear = raw['registration_year'] as int?,
      verificationStatus = raw['verification_status'] as String,
      degrees = objs(raw['degrees']).map(Degree.fromJson).toList(),
      specialties = strs(raw['specialties']),
      experienceYears = raw['experience_years'] as int?,
      specialistYears = raw['specialist_years'] as int?,
      about = raw['about'] as String?,
      aboutHiddenReason = raw['about_hidden_reason'] as String?,
      languages = strs(raw['languages']),
      languageOptions = objs(raw['language_options']).map(LanguageOption.fromJson).toList(),
      photoHiddenReason = raw['photo_hidden_reason'] as String?,
      practiceAreas = _items(raw['practice_areas']),
      treatments = _items(raw['treatments']),
      awards = _items(raw['awards']),
      memberships = _items(raw['memberships']),
      experience = _items(raw['experience']),
      suspendedReason = raw['suspended_reason'] as String?,
      pendingRegistration = switch (raw['pending_registration']) {
        final J p => (
          council: p['council'] as String,
          number: p['registration_no'] as String,
          year: p['registration_year'] as int?,
        ),
        _ => null,
      },
      renewalDueBy = raw['renewal_due_by'] as String?,
      hiddenForRenewal = raw['hidden_for_renewal'] as bool? ?? false,
      percent = (raw['completeness'] as J?)?['percent'] as int? ?? 0,
      missing = strs((raw['completeness'] as J?)?['missing']);

  static List<ProfileItem> _items(Object? v) => objs(v).map(ProfileItem.fromJson).toList();

  final J raw;
  final String publicId, verificationStatus;
  final String? council, councilName, registrationNo;
  final int? registrationYear, experienceYears, specialistYears;
  final List<Degree> degrees;
  final List<String> specialties, languages, missing;
  final List<LanguageOption> languageOptions;
  final String? about, aboutHiddenReason, photoHiddenReason, suspendedReason;
  final List<ProfileItem> practiceAreas, treatments, awards, memberships, experience;
  final int percent;

  /// A verified dentist's new registration, waiting for FMD. Patients still see the verified one.
  final ({String council, String number, int? year})? pendingRegistration;

  /// The last day to get a renewal approved (set once the registration's date has passed), then hidden from patients.
  final String? renewalDueBy;
  final bool hiddenForRenewal;

  bool get verified => verificationStatus == 'verified';
  bool get hasRegistration => council != null && registrationYear != null;

  List<ProfileItem> section(String kind) => switch (kind) {
    'practice_area' => practiceAreas,
    'treatment' => treatments,
    'award' => awards,
    'membership' => memberships,
    _ => experience,
  };
}

/// Status badge labels (docs/03 B1).
String statusLabel(String status) => switch (status) {
  'pending' => 'In review',
  'verified' => 'Registration verified',
  'rejected' => 'Not approved',
  _ => 'Not verified',
};
