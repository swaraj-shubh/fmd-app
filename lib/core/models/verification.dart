// Mirrors server/app/schemas/verification.py. Every verification call returns the whole state:
// screens re-render from it and never compute what the server decides.
import 'json.dart';

class Qualification {
  Qualification.fromJson(J j)
    : id = j['id'] as String,
      degree = j['degree'] as String,
      specialty = j['specialty'] as String?,
      specialtyName = j['specialty_name'] as String?,
      university = j['university'] as String,
      year = j['year'] as int,
      verified = j['verified'] as bool? ?? false,
      carriedOver = j['carried_over'] as bool? ?? false;
  final String id, degree, university;
  final String? specialty, specialtyName;
  final int year;
  final bool verified, carriedOver;
  String get title => specialtyName != null ? '$degree · $specialtyName' : degree;
}

class VDocument {
  VDocument.fromJson(J j)
    : id = j['id'] as String,
      kind = j['kind'] as String,
      qualificationId = j['qualification_id'] as String?,
      idType = j['id_type'] as String?,
      filename = j['filename'] as String;
  final String id, kind, filename;
  final String? qualificationId;

  /// Which photo ID (`id_card` only): a key of rules.idTypes.
  final String? idType;
}

class VCase {
  VCase.fromJson(this.raw)
    : id = raw['id'] as String,
      status = raw['status'] as String,
      registrationType = raw['registration_type'] as String? ?? 'permanent',
      registrationValidUntil = raw['registration_valid_until'] as String?,
      hprId = raw['hpr_id'] as String?,
      dciId = raw['dci_id'] as String?,
      nameDiffers = raw['name_differs'] as bool? ?? false,
      nameOnDocuments = raw['name_on_documents'] as String?,
      submittedAt = raw['submitted_at'] as String?,
      decisionCode = raw['decision_code'] as String?,
      decisionNote = raw['decision_note'] as String?,
      qualifications = objs(raw['qualifications']).map(Qualification.fromJson).toList(),
      documents = objs(raw['documents']).map(VDocument.fromJson).toList();
  final J raw;
  final String id, status, registrationType;
  final String? registrationValidUntil, hprId, dciId, nameOnDocuments, submittedAt;
  final String? decisionCode, decisionNote;
  final bool nameDiffers;
  final List<Qualification> qualifications;
  final List<VDocument> documents;

  VDocument? doc(String kind, [String? qualificationId]) => documents
      .where((d) => d.kind == kind && (qualificationId == null || d.qualificationId == qualificationId))
      .firstOrNull;
}

class Requirement {
  Requirement.fromJson(J j) : key = j['key'] as String, label = j['label'] as String, done = j['done'] as bool;
  final String key, label;
  final bool done;
}

class VerificationState {
  VerificationState.fromJson(J j)
    : vcase = j['case'] == null ? null : VCase.fromJson(j['case'] as J),
      requirements = objs(j['requirements']).map(Requirement.fromJson).toList(),
      canEdit = j['can_edit'] as bool? ?? false,
      canSubmit = j['can_submit'] as bool? ?? false,
      identityManual = j['identity_manual'] as bool? ?? false,
      identityTestMode = j['identity_test_mode'] as bool? ?? false,
      identityAttemptsLeft = j['identity_attempts_left'] as int? ?? 0;
  final VCase? vcase;
  final List<Requirement> requirements;
  final bool canEdit, canSubmit, identityManual, identityTestMode;
  final int identityAttemptsLeft;

  String? get status => vcase?.status;
  bool done(String key) => requirements.where((r) => r.key == key).every((r) => r.done);
}
