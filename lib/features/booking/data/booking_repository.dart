// Phase 2: booking. The backend has NO booking API yet (docs/07-roadmap.md). These are the proposed
// endpoints (docs/apis-phase2.md), answered only by the demo backend; screens that use them are shown
// in demo builds only.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/api/api_error.dart';
import '../../../core/models/json.dart';
import '../../../core/state.dart';

/// Visit types as on the website (fmd-website/web/src/sample/bookings.ts).
const visitTypes = {
  'consultation': ('Consultation', 'First visit or a new problem, about 30 min'),
  'cleaning': ('Teeth cleaning', 'Scaling and polishing, about 45 min'),
  'followup': ('Follow-up visit', 'Check-up after earlier treatment, about 20 min'),
  'treatment': ('Treatment visit', 'Treatment your dentist already advised, about 60 min'),
};

/// One time at one clinic: `open`, `few` (filling fast) or `full` (booked; shown but can't be picked).
class Slot {
  Slot.fromJson(J j) : time = j['time'] as String, state = j['state'] as String;
  final String time; // HH:mm, India
  final String state;
  bool get bookable => state != 'full';
  int get hour => int.parse(time.substring(0, 2));
}

/// A place a dentist sees patients, with its open times on a day. A dentist can have several (mornings at one clinic,
/// evenings at another), so times are listed per clinic.
class Venue {
  Venue.fromJson(J j)
    : id = j['id'] as String,
      name = j['name'] as String,
      area = j['area'] as String? ?? '',
      address = j['address'] as String? ?? '',
      city = j['city'] as String? ?? '',
      distanceKm = (j['distance_km'] as num?)?.toDouble(),
      fee = (j['fee'] as num?)?.toInt(),
      tags = strs(j['tags']),
      timing = j['timing'] as String? ?? '',
      slots = objs(j['slots']).map(Slot.fromJson).toList();
  final String id, name, area, address, city, timing;
  final double? distanceKm;
  final int? fee;
  final List<String> tags;
  final List<Slot> slots;
}

class DaySlots {
  DaySlots.fromJson(J j)
    : date = j['date'] as String,
      slots = strs(j['slots']),
      venues = objs(j['venues']).map(Venue.fromJson).toList();
  final String date; // yyyy-mm-dd, India
  final List<String> slots; // HH:mm, India: every bookable time across clinics
  final List<Venue> venues;
}

const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// Where a dentist or clinic sees patients, and when.
class ClinicSchedule {
  ClinicSchedule.fromJson(J j)
    : name = j['name'] as String?,
      address = j['address'] as String? ?? '',
      area = j['area'] as String? ?? '',
      city = j['city'] as String? ?? '',
      pincode = j['pincode'] as String? ?? '',
      hours = {for (var d = 1; d <= 7; d++) d: ((j['hours'] as Map?)?['$d'] as List?)?.cast<String>()};
  final String? name;
  final String address, area, city, pincode;

  /// ISO weekday → [open, close]; null when closed.
  final Map<int, List<String>?> hours;
}

/// A dentist's clinic; null when none is listed.
final providerClinicProvider = FutureProvider.autoDispose.family<ClinicSchedule?, String>((ref, publicId) async {
  try {
    return ClinicSchedule.fromJson(await ref.read(apiProvider).get<J>('/providers/$publicId/clinic'));
  } on ApiError catch (e) {
    if (e.notFound) return null;
    rethrow;
  }
});

final clinicScheduleProvider = FutureProvider.autoDispose.family<ClinicSchedule, String>(
  (ref, id) async => ClinicSchedule.fromJson(await ref.read(apiProvider).get<J>('/clinics/$id/schedule')),
);

final areasProvider = FutureProvider<List<String>>(
  (ref) async => (await ref.read(apiProvider).get<List<dynamic>>('/reference/areas')).cast<String>(),
);

class Appointment {
  Appointment.fromJson(J j)
    : id = j['id'] as String,
      publicId = j['public_id'] as String,
      dentistName = j['dentist_name'] as String,
      date = j['date'] as String,
      time = j['time'] as String,
      reason = j['reason'] as String,
      note = j['note'] as String?,
      clinicName = j['clinic_name'] as String?,
      clinicArea = j['clinic_area'] as String?,
      status = j['status'] as String;
  final String id, publicId, dentistName, date, time, reason, status;
  final String? note, clinicName, clinicArea;

  /// The instant, from India's fixed +05:30.
  DateTime get startsAt => DateTime.parse('${date}T$time:00+05:30');
  bool get upcoming =>
      status == 'checked_in' || ((status == 'requested' || status == 'confirmed') && startsAt.isAfter(DateTime.now()));
  String get statusLabel => switch (status) {
    'requested' => 'Requested',
    'confirmed' => 'Confirmed',
    'checked_in' => 'Checked in',
    'completed' => 'Completed',
    'no_show' => 'Missed',
    _ => 'Cancelled',
  };
}

String fmtDay(String date) => DateFormat('EEE, d MMM').format(DateTime.parse(date));
String fmtTime(String hhmm) => DateFormat('h:mm a').format(DateTime.parse('2000-01-01T$hhmm:00'));

final slotsProvider = FutureProvider.autoDispose.family<List<DaySlots>, String>(
  (ref, publicId) async =>
      objs((await ref.read(apiProvider).get<J>('/providers/$publicId/slots'))['days']).map(DaySlots.fromJson).toList(),
);

/// Every clinic a dentist sees patients at, with their days and hours (demo).
final venuesProvider = FutureProvider.autoDispose.family<List<Venue>, String>(
  (ref, publicId) async =>
      (await ref.read(apiProvider).get<List<dynamic>>('/providers/$publicId/venues'))
          .cast<J>()
          .map(Venue.fromJson)
          .toList(),
);

final appointmentsProvider = FutureProvider.autoDispose<List<Appointment>>((ref) async {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  final list = await ref.read(apiProvider).get<List<dynamic>>('/me/appointments');
  return list.cast<J>().map(Appointment.fromJson).toList();
});

final bookingRepoProvider = Provider((ref) => BookingRepository(ref));

class BookingRepository {
  BookingRepository(this._ref);
  final Ref _ref;

  Future<Appointment> book({
    required String publicId,
    required String date,
    required String time,
    required String reason,
    String? note,
    String? clinicId,
  }) async {
    final r = await _ref.read(apiProvider).post<J>('/me/appointments', {
      'public_id': publicId,
      'date': date,
      'time': time,
      'reason': reason,
      'note': note,
      'clinic_id': clinicId,
    });
    _ref.invalidate(appointmentsProvider);
    return Appointment.fromJson(r);
  }

  Future<void> reschedule(String id, {required String date, required String time, String? clinicId}) async {
    await _ref.read(apiProvider).post<J>('/me/appointments/$id/reschedule', {
      'date': date,
      'time': time,
      'clinic_id': clinicId,
    });
    _ref.invalidate(appointmentsProvider);
  }

  Future<void> saveSchedule(String clinicId, J body) async {
    await _ref.read(apiProvider).put<J>('/clinics/$clinicId/schedule', body);
    _ref.invalidate(clinicScheduleProvider(clinicId));
  }

  Future<void> cancel(String id) async {
    await _ref.read(apiProvider).post<J>('/me/appointments/$id/cancel');
    _ref.invalidate(appointmentsProvider);
  }
}
