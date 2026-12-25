// Mirrors server/app/schemas/providers.py and PublicDentistProfile. Order is the server's.
import 'package:intl/intl.dart';

import 'json.dart';
import 'me.dart' show Degree, ProfileItem;

class ProviderCard {
  ProviderCard.fromJson(J j)
    : publicId = j['public_id'] as String,
      name = j['name'] as String,
      photoUrl = j['photo_url'] as String?,
      councilName = j['council_name'] as String?,
      degrees = strs(j['degrees']),
      specialties = strs(j['specialties']),
      experienceYears = j['experience_years'] as int?,
      specialistYears = j['specialist_years'] as int?,
      languages = strs(j['languages']),
      practiceAreas = strs(j['practice_areas']),
      reasons = strs(j['reasons']),
      newOnFmd = j['new_on_fmd'] as bool? ?? false,
      clinicName = (j['clinic'] as J?)?['name'] as String?,
      clinicArea = ((j['clinic'] as J?)?['locality'] ?? (j['clinic'] as J?)?['area']) as String?, // demo: area
      clinicCity = (j['clinic'] as J?)?['city'] as String?,
      clinicNow = _clinicNow(j['clinic'] as J?),
      // The backend's own cards have none: `UnionBackend` adds it.
      nextDate = (j['next_slot'] as J?)?['date'] as String?,
      nextTime = (j['next_slot'] as J?)?['time'] as String?,
      treatments = strs(j['treatments']);
  final String publicId, name;
  final String? photoUrl, councilName;
  final List<String> degrees, specialties, languages, practiceAreas, reasons;
  final int? experienceYears, specialistYears;
  final bool newOnFmd;
  final String? clinicName, clinicArea, clinicCity, nextDate, nextTime;

  /// "Open now · Consultation ₹500 – ₹800", or null when the clinic states neither (the website's ClinicLine).
  final String? clinicNow;
  final List<String> treatments;

  static String? _clinicNow(J? c) {
    String inr(Object n) => '₹${NumberFormat.decimalPattern('en_IN').format(n)}';
    final min = c?['fee_min'] as int?, max = c?['fee_max'] as int?;
    final parts = [
      if (c?['open_now'] == true) 'Open now',
      if (min != null) 'Consultation ${inr(min)}${max != null && max != min ? ' – ${inr(max)}' : ''}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

class Relaxation {
  Relaxation.fromJson(J j) : drop = j['drop'] as String, total = j['total'] as int;
  final String drop;
  final int total;
}

class ProviderSearch {
  ProviderSearch.fromJson(J j)
    : items = objs(j['items']).map(ProviderCard.fromJson).toList(),
      total = j['total'] as int,
      page = j['page'] as int,
      pages = j['pages'] as int,
      interpretedAs = strs(j['interpreted_as']),
      correctedQuery = j['corrected_query'] as String?,
      relax = objs(j['relax']).map(Relaxation.fromJson).toList(),
      searchId = j['search_id'] as String?;
  final List<ProviderCard> items;
  final int total, page, pages;
  final List<String> interpretedAs;
  final String? correctedQuery, searchId;
  final List<Relaxation> relax;
}

class Suggestion {
  Suggestion.fromJson(J j)
    : kind = j['kind'] as String,
      label = j['label'] as String,
      hint = j['hint'] as String?,
      params = (j['params'] as Map? ?? {}).cast<String, String>(),
      publicId = j['public_id'] as String?;
  final String kind, label;
  final String? hint, publicId;
  final Map<String, String> params;

  String get kindLabel => switch (kind) {
    'specialty' => 'Specialty',
    'concern' => 'Concern',
    'treatment' => 'Treatment',
    'practice_area' => 'Area of practice',
    _ => 'Dentist',
  };
}

/// A listed clinic on a dentist's page; its address and hours are at `/public/clinics/{id}`.
class ClinicLink {
  ClinicLink.fromJson(J j) : id = j['id'] as String, name = j['name'] as String, city = j['city'] as String;
  final String id, name, city;
}

class ProviderDetail {
  ProviderDetail.fromJson(J j)
    : publicId = j['public_id'] as String,
      name = j['name'] as String,
      photoUrl = j['photo_url'] as String?,
      councilName = j['council_name'] as String?,
      registrationNo = j['registration_no'] as String?,
      registrationYear = j['registration_year'] as int?,
      degrees = objs(j['degrees']).map(Degree.fromJson).toList(),
      specialties = strs(j['specialties']),
      experienceYears = j['experience_years'] as int?,
      specialistYears = j['specialist_years'] as int?,
      about = j['about'] as String?,
      languages = strs(j['languages']),
      practiceAreas = strs(j['practice_areas']),
      treatments = strs(j['treatments']),
      awards = objs(j['awards']).map(ProfileItem.fromJson).toList(),
      memberships = objs(j['memberships']).map(ProfileItem.fromJson).toList(),
      experience = objs(j['experience']).map(ProfileItem.fromJson).toList(),
      clinics = objs(j['clinics']).map(ClinicLink.fromJson).toList();
  final String publicId, name;
  final String? photoUrl, councilName, registrationNo, about;
  final int? registrationYear, experienceYears, specialistYears;
  final List<Degree> degrees;
  final List<String> specialties, languages, practiceAreas, treatments;
  final List<ProfileItem> awards, memberships, experience;
  final List<ClinicLink> clinics;
}
