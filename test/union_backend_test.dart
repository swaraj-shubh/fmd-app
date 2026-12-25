// The demo's screens on the real backend (`UnionBackend`): what is sent to the server, and what the screens get back.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/core/api/api_client.dart';
import 'package:fmd_app/core/api/api_error.dart';
import 'package:fmd_app/core/api/demo/demo_backend.dart';
import 'package:fmd_app/core/api/demo/demo_data.dart';
import 'package:fmd_app/core/models/json.dart';
import 'package:fmd_app/features/booking/data/booking_repository.dart';
import 'package:fmd_app/features/business/business_repository.dart' show rupees;
import 'package:fmd_app/features/payments/data/payments_repository.dart';

import 'support/fake_api.dart';

const _dentist = 'FMD-D-12345678';
const _clinic = {'id': 'c1', 'name': 'Smile Test', 'address': '12 Main Road', 'city': 'Indore'};
const _files = '/me/dental-records';

/// [newer]: from a server that can change a visit (`PATCH /me/appointments/{id}`).
J _asked(String id, String startsAt, String status, String? note, {bool newer = false}) => {
  if (newer) ...{'dentist_id': _dentist, 'created_at': '2026-12-25T10:00:00Z', 'confirmed_at': null},
  'id': id,
  'starts_at': startsAt,
  'status': status,
  'note': note,
  'dentist_name': 'Asha Test',
  'clinic': _clinic,
  'can_cancel': status == 'requested',
};

/// A server holding this person's visits; [asks] are the booking requests it was sent.
(ApiClient, FakeAdapter, List<J>) _app(
  DemoData data,
  DemoDb db, {
  bool signedIn = true,
  bool newer = false,
  List<J> bills = const [],
  bool payOnline = false,
  String payKey = 'rzp_test_log',
  List<J>? confirms,
}) {
  final asks = <J>[];
  final visits = <J>[];
  late final FakeAdapter server;
  server = FakeAdapter({
    '/auth/me': (_) => signedIn
        ? (200, {'id': 'u1', 'full_name': 'Rahul Test', 'phone': null, 'email': null, 'workspaces': <J>[]}, {})
        : (401, err('unauthorized', 'Please log in.'), {}),
    '/public/clinics/c1': (_) => (
      200,
      {
        'id': 'c1',
        'name': 'Smile Test',
        'locality': 'Vijay Nagar',
        'city': 'Indore',
        'address_line1': '12 Main Road',
        'treatments': [
          {'code': 'consultation', 'fee_min': 300},
        ],
        'dentists': [
          {'name': 'Asha Test', 'public_id': _dentist},
        ],
        'hours': <J>[],
        'pay_online': payOnline,
      },
      {},
    ),
    for (final (path, paise) in [('/me/appointments/${_id(1)}/pay', 30000), ('/me/bills/$_billId/pay', 51350)])
      path: (_) => (
        201,
        {
          'online_payment_id': _id(9),
          'key': payKey,
          'order_id': 'order_T1',
          'amount_paise': paise,
          'clinic_name': 'Smile Test',
        },
        {},
      ),
    '/me/payments/${_id(9)}/confirm': (o) {
      final b = _sent[o]!;
      confirms?.add(b);
      final forVisit = visits.isNotEmpty && bills.isEmpty;
      if (forVisit) {
        visits[0] = {
          ...visits[0],
          'status': 'confirmed',
          'payment': {
            'id': _id(9),
            'amount_paise': 30000,
            'can_pay': false,
            'refund_percent': 50,
            'paid_at': '2026-12-25T10:05:00Z',
            'method': 'card',
            'payment_id': b['payment_id'],
            'receipt_number': 'RCT-1',
            'refunded_paise': 0,
          },
        };
      }
      return (200, {'id': _id(9), 'status': 'paid', 'bill_id': forVisit ? null : _billId}, {});
    },
    '/me/appointments': (_) => signedIn ? (200, visits, {}) : (401, err('unauthorized', 'Please log in.'), {}),
    _files: (_) => (
      200,
      {
        'records': [
          {
            'clinic_id': 'c1',
            'clinic': _clinic,
            'visits': <J>[],
            'bills': bills,
            'documents': <J>[],
            'pay_online': payOnline,
          },
        ],
      },
      {},
    ),
    '/public/clinics/c1/appointment-requests': (o) {
      final b = _sent[o] ?? {};
      asks.add(b);
      final v = _asked(_id(asks.length), b['starts_at'] as String, 'requested', b['note'] as String?, newer: newer);
      visits.add(v);
      return (201, v, {});
    },
    '/me/appointments/${_id(1)}': (o) {
      visits[0] = {...visits[0], ...?_sent[o]};
      return (200, visits[0], {});
    },
    '/me/appointments/${_id(1)}/cancel': (_) {
      visits[0] = {...visits[0], 'status': 'cancelled', 'can_cancel': false};
      return (200, visits[0], {});
    },
  });
  final demo = DemoBackend(data, db, latency: Duration.zero);
  final jar = CookieJar()
    ..saveFromResponse(Uri.parse('http://api.test/api/v1'), [Cookie('fmd_access', 'a')..path = '/']);
  final api = ApiClient(
    baseUrl: 'http://api.test/api/v1',
    jar: jar,
    userAgent: 'FMD/test',
    adapter: UnionBackend(_Bodies(server), demo),
  );
  return (api, server, asks);
}

/// The server's ids are UUIDs.
String _id(int n) => '00000000-0000-4000-8000-00000000000$n';

const _billId = '0b7f2c1e-1111-4222-8333-444455556666';

final _sent = Expando<J>();

/// Goes through the demo's checkout: a method, then the OTP or the approval, then the check.
Future<PayOrder> _checkout(ApiClient api, String kind, J how, J step) async {
  final order = PayOrder.fromJson(await api.post<J>('/me/payments/orders', {'kind': kind, 'ref_id': _id(1)}));
  final s = PayStep.fromJson(await api.post<J>('/me/payments/orders/${order.orderId}/pay', how));
  final done = PayStep.fromJson(await api.post<J>('/me/payments/attempts/${s.attemptId}/complete', step));
  return PayOrder.fromJson(
    await api.post<J>('/me/payments/verify', {
      'razorpay_order_id': done.orderId,
      'razorpay_payment_id': done.paymentId,
      'razorpay_signature': done.signature,
    }),
  );
}

const _card = {'method': 'card', 'number': '4111 1111 1111 1111', 'expiry': '12/39', 'cvv': '123', 'name': 'Rahul'};

/// Keeps the JSON each request really sent, which the fake server's routes can't see.
class _Bodies implements HttpClientAdapter {
  _Bodies(this.inner);
  final HttpClientAdapter inner;
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    if (body != null) _sent[o] = jsonDecode(await utf8.decodeStream(body)) as J;
    return inner.fetch(o, null, cancel);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late DemoData data;
  late DemoDb db;
  setUp(() async {
    data = await DemoData.load((p) => File(p).readAsString());
    db = await DemoDb.open(data);
  });

  test('a booking is asked of the clinic in Indian time, and moving it holds the new time first', () async {
    final (api, server, asks) = _app(data, db);
    final a = await api.post<J>('/me/appointments', {
      'public_id': _dentist,
      'clinic_id': 'c1',
      'date': '2027-01-04',
      'time': '09:30',
      'reason': 'cleaning',
      'note': 'Left side hurts',
    });
    expect(asks.single, {
      'dentist_id': _dentist,
      'starts_at': '2027-01-04T09:30:00+05:30',
      'note': 'Visit for: Teeth cleaning. Left side hurts',
      'consent': true,
    });
    expect(
      [a['date'], a['time'], a['reason'], a['note'], a['public_id'], a['fee'], a['status']],
      ['2027-01-04', '09:30', 'cleaning', 'Left side hurts', _dentist, 300, 'requested'],
    );

    final moved = await api.post<J>('/me/appointments/${_id(1)}/reschedule', {'date': '2027-01-05', 'time': '11:00'});
    expect([moved['id'], moved['date'], moved['time'], moved['reason']], [_id(2), '2027-01-05', '11:00', 'cleaning']);
    final writes = server.calls.where((c) => c.startsWith('POST')).toList();
    expect(writes.last, 'POST /me/appointments/${_id(1)}/cancel');
    expect(writes, hasLength(3));
  });

  test('a newer server moves the visit itself, and changes its note', () async {
    final (api, server, asks) = _app(data, db, newer: true);
    final a = await api.post<J>('/me/appointments', {
      'public_id': _dentist,
      'clinic_id': 'c1',
      'date': '2027-01-04',
      'time': '09:30',
      'reason': 'cleaning',
      'note': 'Left side hurts',
    });
    expect([a['can_edit'], objs(a['events']).single['kind']], [true, 'requested']);
    final edited = await api.patch<J>('/me/appointments/${_id(1)}', {'note': 'Right side hurts', 'reason': 'followup'});
    expect([edited['reason'], edited['note']], ['followup', 'Right side hurts']);
    final moved = await api.post<J>('/me/appointments/${_id(1)}/reschedule', {'date': '2027-01-04', 'time': '09:45'});
    expect([moved['id'], moved['time'], moved['reason']], [_id(1), '09:45', 'followup']);
    expect(asks, hasLength(1));
    expect(server.calls.where((c) => c.endsWith('/cancel')), isEmpty);
  });

  test("a clinic's bill adds up to the paisa, with GST, a part payment and a credit note", () async {
    const id = _billId;
    final (api, _, _) = _app(
      data,
      db,
      bills: [
        {
          'id': id,
          'invoice_number': 'INV-1',
          'appointment_id': _id(1),
          'lines': [
            {'description': 'Whitening', 'qty': 1, 'unit_fee_paise': 100000, 'amount_paise': 106200},
            {'description': 'X-ray', 'qty': 2, 'unit_fee_paise': 25050, 'amount_paise': 50100},
          ],
          'subtotal_paise': 150100,
          'discount_paise': 10000,
          'gst_paise': 16200,
          'total_paise': 156300,
          'credited_paise': 5000,
          'paid_paise': 100000,
          'refunded_paise': 0,
          'balance_paise': 51300,
          'note': null,
          'patient_name': 'Rahul Test',
          'patient_phone': null,
          'created_at': '2026-12-20T10:00:00Z',
          'payments': [
            {'mode': 'upi', 'receipt_number': 'R-1', 'received_at': '2026-12-20T10:00:00Z'},
          ],
        },
      ],
    );
    final row = objs(await api.get<List<dynamic>>('/me/payments')).first;
    expect([row['amount'], row['method_label'], row['receipt_no']], [1000, 'UPI', 'R-1']);
    final r = PayOrder.fromJson(await api.get<J>('/me/payments/$id'));
    expect(r.breakdown.map((l) => rupees(l.amount)), ['₹1,000', '₹501', '−₹100', '₹162', '−₹50', '−₹513']);
    expect(r.breakdown.fold<num>(0, (s, l) => s + l.amount), r.amount);

    await api.post<J>('/me/appointments', {
      'public_id': _dentist,
      'clinic_id': 'c1',
      'date': '2027-01-04',
      'time': '09:30',
    });
    final bill = Bill.fromJson((await api.get<J>('/me/appointments/${_id(1)}'))['bill'] as J);
    expect((bill.paid, bill.canPay, rupees(bill.total)), (false, false, '₹513'));
    expect(bill.items.fold<num>(0, (s, l) => s + l.amount), bill.total);
    expect(rupees(53.1), '₹53.10');
  });

  const booking = {'public_id': _dentist, 'clinic_id': 'c1', 'date': '2027-01-04', 'time': '09:30'};

  test('the consultation fee is paid through the server, which signs off and confirms the visit', () async {
    final confirms = <J>[];
    final (api, server, _) = _app(data, db, newer: true, payOnline: true, confirms: confirms);
    await api.post<J>('/me/appointments', booking);
    final o = await _checkout(api, 'consultation', _card, {'otp': '123456'});
    expect((o.paid, o.amount, o.receiptNo, o.kind), (true, 300, 'RCT-1', 'consultation'));
    final sent = confirms.single;
    expect(sent['order_id'], 'order_T1');
    expect(sent['payment_id'], startsWith('pay_card_'));
    expect(
      sent['signature'],
      Hmac(
        sha256,
        utf8.encode('log-checkout-secret'),
      ).convert(utf8.encode('order_T1|${sent['payment_id']}')).toString(),
    );
    final a = Appointment.fromJson(await api.get<J>('/me/appointments/${_id(1)}'));
    expect((a.status, a.payment!.paid, a.payment!.method, a.refundAmount), ('confirmed', true, 'Card', 150));
    // Listed once: the server's row, not the phone's copy of the order too.
    final rows = objs(await api.get<List<dynamic>>('/me/payments'));
    expect(rows.map((r) => r['order_id']), [_id(9)]);
    final receipt = PayOrder.fromJson(await api.get<J>('/me/payments/${_id(9)}'));
    expect((receipt.amount, receipt.paymentId, receipt.kind), (300, sent['payment_id'], 'consultation'));
    expect(server.calls.where((c) => c.endsWith('/pay')), hasLength(1));
  });

  test("a clinic's bill is paid through the server, to the paisa; a declined card never reaches it", () async {
    final confirms = <J>[];
    final bill = {
      'id': _billId,
      'appointment_id': _id(1),
      'invoice_number': 'INV-1',
      'lines': [
        {'description': 'Whitening', 'qty': 1, 'unit_fee_paise': 51350},
      ],
      for (final k in ['subtotal', 'total', 'balance']) '${k}_paise': 51350,
      for (final k in ['discount', 'gst', 'credited', 'paid', 'refunded']) '${k}_paise': 0,
      'payments': <J>[],
      'created_at': '2026-12-20T10:00:00Z',
    };
    final (api, _, _) = _app(data, db, newer: true, payOnline: true, bills: [bill], confirms: confirms);
    await api.post<J>('/me/appointments', booking);
    expect(Bill.fromJson((await api.get<J>('/me/appointments/${_id(1)}'))['bill'] as J).canPay, isTrue);
    final order = await api.post<J>('/me/payments/orders', {'kind': 'treatment', 'ref_id': _id(1)});
    final s = await api.post<J>('/me/payments/orders/${order['order_id']}/pay', {
      ..._card,
      'number': '4000000000000002',
    });
    final no = await api.post<J>('/me/payments/attempts/${s['attempt_id']}/complete', {'otp': '123456'});
    expect((no['status'], confirms.length), ('failed', 0));
    final o = await _checkout(api, 'treatment', {'method': 'upi', 'vpa': 'success@razorpay'}, {'approve': true});
    expect((o.paid, rupees(o.amount)), (true, '₹513.50'));
    expect(confirms.single['payment_id'], startsWith('pay_upi_'));
  });

  test('a real Razorpay key never gets a pretend payment', () async {
    final (api, _, _) = _app(data, db, newer: true, payOnline: true, payKey: 'rzp_live_x');
    await api.post<J>('/me/appointments', booking);
    await expectLater(
      api.post<J>('/me/payments/orders', {'kind': 'consultation', 'ref_id': _id(1)}),
      throwsA(isA<ApiError>().having((e) => e.status, 'status', 409)),
    );
  });

  test('what the backend has no API for answers for the signed-in person, and never reaches the server', () async {
    final (api, server, _) = _app(data, db);
    expect(objs((await api.get<J>('/explore/feed'))['posts']), isNotEmpty);
    for (final p in ['/me/chats', '/me/edge', '/me/membership', '/jobs/home', '/assistant/conversations']) {
      await api.get<Object?>(p);
    }
    expect(server.calls.toSet(), {'GET /auth/me'});
  });

  test("a sample dentist's profile, times and visit stay on the phone, listed beside the real visits", () async {
    final (api, server, asks) = _app(data, db);
    final id = data.cards.keys.first;
    expect(UnionBackend.isSample(id), isTrue);
    expect(UnionBackend.isSample(_dentist), isFalse);
    expect((await api.get<J>('/providers/$id'))['public_id'], id);
    final day = objs((await api.get<J>('/providers/$id/slots'))['days']).last;
    final venue = objs(day['venues']).first;
    final slot = objs(venue['slots']).firstWhere((s) => s['state'] == 'open');
    final a = await api.post<J>('/me/appointments', {
      'public_id': id,
      'clinic_id': venue['id'],
      'date': day['date'],
      'time': slot['time'],
      'reason': 'consultation',
    });
    expect(asks, isEmpty);
    expect((await api.get<J>('/me/appointments/${a['id']}'))['public_id'], id);
    expect(objs(await api.get<List<dynamic>>('/me/appointments')).map((x) => x['id']), [a['id']]);
    expect((await api.post<J>('/me/appointments/${a['id']}/cancel'))['status'], 'cancelled');
    expect(server.calls.where((c) => c.startsWith('POST')), isEmpty);
  });

  test('signed out on the server is signed out here: no demo account steps in', () async {
    final (api, _, _) = _app(data, db, signedIn: false);
    for (final p in ['/me/appointments', '/me/chats']) {
      await expectLater(api.get<Object?>(p), throwsA(isA<ApiError>().having((e) => e.status, 'status', 401)));
    }
  });
}
