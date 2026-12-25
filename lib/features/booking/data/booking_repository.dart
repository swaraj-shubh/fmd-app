// Phase 2: booking. The backend has NO booking API yet (docs/07-roadmap.md). These are the proposed
// endpoints (docs/apis-phase2.md), answered only by the demo backend; screens that use them are shown
// in demo builds only.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/api/api_error.dart';
import '../../../core/models/json.dart';
import '../../../core/state.dart';
import '../../payments/data/payments_repository.dart';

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
      payOnline = j['pay_online'] as bool? ?? true,
      slots = objs(j['slots']).map(Slot.fromJson).toList();
  final String id, name, area, address, city, timing;
  final double? distanceKm;
  final int? fee;

  /// The fee can be paid while booking (the real backend can't take it yet).
  final bool payOnline;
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

  /// `GET /public/clinics/{id}` (PublicClinic): one row per session, weekday 0 = Monday, times HH:mm:ss.
  ClinicSchedule.fromPublic(J j)
    : name = j['name'] as String?,
      address = [
        j['address_line1'],
        j['address_line2'],
        j['landmark'],
      ].whereType<String>().where((s) => s.isNotEmpty).join(', '),
      area = j['locality'] as String? ?? '',
      city = j['city'] as String? ?? '',
      pincode = j['postal_code'] as String? ?? '',
      hours = {for (var d = 1; d <= 7; d++) d: null} {
    for (final h in objs(j['hours'])) {
      (hours[(h['weekday'] as int) + 1] ??= []).addAll([
        for (final k in const ['opens', 'closes']) (h[k] as String).substring(0, 5),
      ]);
    }
  }
  final String? name;
  final String address, area, city, pincode;

  /// ISO weekday → [open, close], twice over for a split day; null when closed.
  final Map<int, List<String>?> hours;
}

/// One listed clinic's address and hours (public).
final publicClinicProvider = FutureProvider.autoDispose.family<ClinicSchedule, String>(
  (ref, id) async => ClinicSchedule.fromPublic(await ref.read(apiProvider).get<J>('/public/clinics/$id')),
);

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

/// One step in an appointment's history.
class ApptEvent {
  ApptEvent.fromJson(J j)
    : at = DateTime.parse(j['at'] as String),
      kind = j['kind'] as String,
      note = j['note'] as String?;
  final DateTime at;
  final String kind;
  final String? note;
}

/// How an appointment is paid: at the clinic, or online (with its payment, refund and whether it can still be paid).
class ApptPayment {
  ApptPayment.fromJson(J j)
    : status = j['status'] as String,
      amount = (j['amount'] as num).toInt(),
      orderId = j['order_id'] as String?,
      paymentId = j['payment_id'] as String?,
      method = j['method'] as String?,
      paidAt = j['paid_at'] == null ? null : DateTime.parse(j['paid_at'] as String),
      refund = j['refund'] == null ? null : Refund.fromJson(j['refund'] as J),
      canPay = j['can_pay'] as bool? ?? false;
  final String status; // free | pay_at_clinic | unpaid | paid | partially_refunded | refunded
  final int amount;
  final String? orderId, paymentId, method;
  final DateTime? paidAt;
  final Refund? refund;
  final bool canPay;
  bool get paid => const ['paid', 'partially_refunded', 'refunded'].contains(status);
}

/// What the dentist billed after the visit.
class Bill {
  Bill.fromJson(J j)
    : items = objs(j['items']).map((i) => PayLine(i['name'] as String, i['amount'] as num)).toList(),
      subtotal = j['subtotal'] as num,
      credit = j['credit'] as num,
      total = j['total'] as num,
      status = j['status'] as String,
      orderId = j['order_id'] as String?,
      method = j['method'] as String?,
      note = j['note'] as String? ?? '',
      canPay = j['can_pay'] as bool? ?? true;
  final List<PayLine> items;
  final num subtotal, credit, total; // rupees, with paise when the bill has GST
  final String status; // unpaid | paid | refunded ...
  final String? orderId, method;
  final String note;

  /// Can be paid in the app; otherwise at the clinic.
  final bool canPay;
  bool get paid => status != 'unpaid' && status != 'created';
}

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
      clinicAddress = j['clinic_address'] as String?,
      status = j['status'] as String,
      bookingRef = j['booking_ref'] as String? ?? '',
      canEdit = j['can_edit'] as bool? ?? true,
      canCancel = j['can_cancel'] as bool? ?? true,
      createdAt = DateTime.tryParse('${j['created_at']}'),
      fee = (j['fee'] as num?)?.toInt() ?? 0,
      events = objs(j['events']).map(ApptEvent.fromJson).toList(),
      payment = j['payment'] == null ? null : ApptPayment.fromJson(j['payment'] as J),
      bill = j['bill'] == null ? null : Bill.fromJson(j['bill'] as J),
      refundPercent = ((j['policy'] as Map?)?['percent'] as num?)?.toInt() ?? 0,
      policyText = (j['policy'] as Map?)?['text'] as String? ?? '',
      refundAmount = ((j['policy'] as Map?)?['refund_amount'] as num?)?.toInt() ?? 0;
  final String id, publicId, dentistName, date, time, reason, status, bookingRef, policyText;
  final String? note, clinicName, clinicArea, clinicAddress;
  final DateTime? createdAt;

  /// What the server still allows: changing the note, and cancelling or moving it.
  final bool canEdit, canCancel;
  final int fee, refundPercent, refundAmount;
  final List<ApptEvent> events;
  final ApptPayment? payment;
  final Bill? bill;

  /// The instant, from India's fixed +05:30.
  DateTime get startsAt => DateTime.parse('${date}T$time:00+05:30');
  bool get upcoming =>
      status == 'checked_in' || ((status == 'requested' || status == 'confirmed') && startsAt.isAfter(DateTime.now()));
  bool get open => status == 'requested' || status == 'confirmed';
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

/// One appointment with everything on it (the page you open from your list).
final appointmentProvider = FutureProvider.autoDispose.family<Appointment, String>((ref, id) async {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return Appointment.fromJson(await ref.read(apiProvider).get<J>('/me/appointments/$id'));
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
    bool payOnline = false,
  }) async {
    final r = await _ref.read(apiProvider).post<J>('/me/appointments', {
      'pay': payOnline ? 'online' : 'clinic',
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

  void _changed(String id) {
    _ref.invalidate(appointmentsProvider);
    _ref.invalidate(appointmentProvider(id));
    _ref.invalidate(paymentsProvider);
  }

  /// Cancels; an online payment is refunded by the policy shown before. Returns the appointment with its refund.
  Future<Appointment> cancel(String id) async {
    final a = Appointment.fromJson(await _ref.read(apiProvider).post<J>('/me/appointments/$id/cancel'));
    _changed(id);
    return a;
  }

  Future<void> update(String id, {String? note, String? reason}) async {
    await _ref.read(apiProvider).patch<J>('/me/appointments/$id', {'note': note, 'reason': ?reason});
    _changed(id);
  }

  /// Demo only: pretends the visit happened, so the dentist's bill can be tried.
  Future<void> completeVisit(String id) async {
    await _ref.read(apiProvider).post<J>('/me/appointments/$id/complete');
    _changed(id);
  }
}
