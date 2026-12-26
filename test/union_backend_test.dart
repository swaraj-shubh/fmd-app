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

typedef Routes = Map<String, (int, Object?, Map<String, List<String>>) Function(RequestOptions)>;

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
  Routes explore = const {},
}) {
  final asks = <J>[];
  final visits = <J>[];
  late final FakeAdapter server;
  server = FakeAdapter({
    '/public/content/topics': (_) => (404, err('not_found', 'Not found'), {}), // the feed is off, unless [explore]
    '/content/me/following': (_) => (404, err('not_found', 'Not found'), {}),
    ...explore,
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
    if (body != null) {
      final text = await utf8.decodeStream(body);
      _sent[o] = text.startsWith('{') ? jsonDecode(text) as J : {'raw': text};
    }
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
    expect(server.calls.toSet(), {'GET /public/content/topics', 'GET /auth/me'}); // asks only whether the feed is on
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

  group('Explore on the real feed', () {
    J actor(String handle, String kind, String link) => {
      'id': 'actor-$handle',
      'kind': kind,
      'handle': handle,
      'name': 'Dr $handle',
      'subtitle': 'BDS',
      'avatar_url': null,
      'profile_link': link,
      'followers_count': 3,
    };
    final asha = actor('asha', 'dentist', '/dentists/$_dentist');
    J post(int n, J author, String caption, {String status = 'published'}) => {
      'id': _id(n),
      'status': status,
      'author': author,
      'caption': caption,
      'topics': ['root_canal'],
      'hashtags': ['molar'],
      'media': [
        {'id': 'm$n', 'url': '/api/v1/public/media/m$n/large', 'alt_text': 'A molar'},
      ],
      'like_count': 4,
      'comment_count': 2,
      'published_at': '2026-12-25T10:00:00Z',
      // The second author has closed comments.
      'viewer': {
        'liked': true,
        'saved': false,
        'can_manage': false,
        'can_comment': n != 2,
        'comment_block': n == 2 ? 'Comments are off for this post.' : null,
      },
    };
    final posts = [
      post(1, asha, 'Saving a tooth. #molar'),
      post(2, actor('clinic', 'clinic', '/clinics/${_id(7)}'), 'Our new chair'),
    ];
    Routes feed({List<RequestOptions>? seen, int submit = 200}) => {
      '/public/content/topics': (_) => (
        200,
        [
          {'code': 'root_canal', 'label': 'Root canal & fillings'},
        ],
        {},
      ),
      '/public/feed': (o) {
        seen?.add(o);
        final tag = o.uri.queryParameters['tag'];
        if (tag != null) {
          // Older than what the app reads of the feed.
          return (
            200,
            {
              'items': [
                if (tag == 'braces') {'post': post(4, asha, 'Rubber bands')},
              ],
              'next_cursor': null,
            },
            {},
          );
        }
        // Two pages; the clinic's repost brings the first post back on the second.
        final second = o.uri.queryParameters['cursor'] == 'next';
        final by = second ? null : {'reposted_by': actor('clinic', 'clinic', '/clinics/${_id(7)}')};
        return (
          200,
          {
            'items': [
              {'post': posts[second ? 1 : 0], ...?by, 'repost_note': second ? '' : 'Worth a read'},
              if (second) {'post': posts[0], 'repost_note': ''},
            ],
            'next_cursor': second ? null : 'next',
          },
          {},
        );
      },
      '/content/me/following': (_) => (200, [asha], {}),
      '/public/dentists/$_dentist/feed-profile': (_) => (200, {...asha, 'post_count': 1, 'following': true}, {}),
      '/content/actors/asha/follow': (_) => (200, 2, {}),
      '/content/posts/${_id(1)}/like': (_) => (200, 5, {}),
      '/content/posts/${_id(1)}/save': (_) => (204, null, {}),
      '/public/posts/${_id(1)}/comments': (_) => (
        200,
        {
          'items': [
            {
              'id': 'k1',
              'body': 'Does it hurt?',
              'reply_count': 1,
              'author': {'name': 'Rahul T.'},
              'like_count': 2,
              'pinned': true,
              'status': 'visible',
              'is_post_author': false,
              'viewer': {'liked': true, 'can_delete': true, 'can_moderate': false},
            },
          ],
          'next_cursor': null,
        },
        {},
      ),
      '/public/comments/k1/replies': (_) => (
        200,
        [
          {
            'id': 'k3',
            'body': 'You are numb throughout.',
            'reply_count': 0,
            'author': {'name': 'Dr asha'},
            'like_count': 0,
            'pinned': false,
            'status': 'hidden',
            'is_post_author': true,
            'viewer': {'liked': false, 'can_delete': false, 'can_moderate': false},
          },
        ],
        {},
      ),
      '/content/me/actors': (_) => (
        200,
        [
          {'id': 'actor-asha', 'kind': 'dentist', 'can_publish': true, 'blocked_reason': null},
        ],
        {},
      ),
      '/content/posts': (_) => (201, {...post(3, asha, '', status: 'draft'), 'media': <J>[]}, {}),
      '/content/posts/${_id(3)}': (_) => (200, post(3, asha, '', status: 'draft'), {}),
      '/content/posts/${_id(3)}/media': (_) => (200, post(3, asha, '', status: 'draft'), {}),
      '/content/posts/${_id(3)}/submit': (_) => submit == 200
          ? (200, post(3, asha, '', status: 'in_review'), {})
          : (submit, err('content_blocked', 'Prices and discounts can\'t go in posts.'), {}),
    };

    test('posts read as the screens expect, from every page, by topic and by words', () async {
      final seen = <RequestOptions>[];
      final (api, _, _) = _app(data, db, explore: feed(seen: seen));
      final all = objs((await api.get<J>('/explore/feed', query: {'tab': 'foryou', 'q': ''}))['posts']);
      expect(all.map((p) => p['id']), [_id(1), _id(2)]);
      expect(all.first, {
        'id': _id(1),
        'creator': {
          'id': _dentist,
          'handle': 'asha',
          'name': 'Dr asha',
          'line': 'BDS',
          'book': _dentist,
          'photo': null,
          'following': true,
          'chat': false,
        },
        'images': ['/api/v1/public/media/m1/large'],
        'photos': [
          {'id': 'm1', 'alt': 'A molar'},
        ],
        'label': 'Root canal & fillings',
        'caption': 'Saving a tooth.',
        'tags': ['molar'],
        'at': '2026-12-25T10:00:00Z',
        'likes': 4,
        'liked': true,
        'kept': false,
        'comment_count': 2,
        'mine': false,
        'reposted_by': 'Dr clinic',
        'repost_note': 'Worth a read',
      });
      expect(all.last['comment_block'], 'Comments are off for this post.');
      final clinic = all.last['creator'] as J;
      expect((clinic['book'], clinic['following']), (null, false));

      final topic = objs(await api.get<List<dynamic>>('/explore/topics')).single;
      expect(topic['tag'], 'rootcanal');
      seen.clear();
      await api.get<J>('/explore/feed', query: {'tab': 'foryou', 'q': 'rootcanal'});
      expect(seen.first.uri.queryParameters['topic'], 'root_canal');
      final words = await api.get<J>('/explore/feed', query: {'tab': 'foryou', 'q': 'chair'});
      expect(objs(words['posts']).map((p) => p['id']), [_id(2)]);
      final tagged = await api.get<J>('/explore/feed', query: {'tab': 'foryou', 'q': '#Braces'});
      expect(objs(tagged['posts']).map((p) => p['id']), [_id(4)]);
    });

    test('likes, saves, follows and comments go to the server as what they now are', () async {
      final (api, server, _) = _app(data, db, explore: feed());
      await api.post<dynamic>('/explore/posts/${_id(1)}/like', {'on': true});
      await api.post<dynamic>('/explore/posts/${_id(1)}/keep', {'on': false});
      await api.post<dynamic>('/explore/creators/$_dentist/follow');
      expect(server.calls, [
        'PUT /content/posts/${_id(1)}/like',
        'DELETE /content/posts/${_id(1)}/save',
        'GET /public/dentists/$_dentist/feed-profile',
        'DELETE /content/actors/asha/follow', // followed already
      ]);
      expect(objs(await api.get<List<dynamic>>('/explore/posts/${_id(1)}/comments')), [
        {
          'id': 'k1',
          'name': 'Rahul T.',
          'text': 'Does it hurt?',
          'reply': false,
          'likes': 2,
          'liked': true,
          'pinned': true,
          'hidden': false,
          'by_author': false,
          'mine': true,
          'moderate': false,
        },
        {
          'id': 'k3',
          'name': 'Dr asha',
          'text': 'You are numb throughout.',
          'reply': true,
          'likes': 0,
          'liked': false,
          'pinned': false,
          'hidden': true,
          'by_author': true,
          'mine': false,
          'moderate': false,
        },
      ]);
    });

    test('reports and deletions go to the server; those of sample posts stay on the phone', () async {
      final sent = <Object?>[];
      final (api, server, _) = _app(
        data,
        db,
        explore: {
          ...feed(),
          '/public/content/report-reasons': (_) => (
            200,
            [
              {'code': 'spam', 'label': 'Spam', 'hint': 'Fake.'},
            ],
            {},
          ),
          '/content/reports': (o) {
            sent.add(_sent[o]);
            return (204, null, {});
          },
          '/content/posts/${_id(1)}': (_) => (204, null, {}),
          '/content/comments/${_id(5)}': (_) => (204, null, {}),
        },
      );
      expect(objs(await api.get<List<dynamic>>('/explore/report-reasons')).single['code'], 'spam');
      final report = {'post_id': _id(1), 'reason': 'spam', 'message': ''};
      await api.post<dynamic>('/explore/reports', report);
      expect(sent, [report]);
      await api.delete<dynamic>('/explore/posts/${_id(1)}');
      await api.delete<dynamic>('/explore/comments/${_id(5)}');
      expect(server.calls.skip(2), ['DELETE /content/posts/${_id(1)}', 'DELETE /content/comments/${_id(5)}']);
      await api.post<dynamic>('/explore/reports', {'post_id': 'post1', 'reason': 'spam', 'message': ''});
      expect(sent, hasLength(1));
    });

    test('a new post is drafted, filled and submitted; a refused one leaves no draft', () async {
      FormData form() => FormData.fromMap({
        'caption': 'Why we use a rubber dam #rootcanal',
        'photos': '[{"file": 0, "alt": "A dam"}]',
        'file': MultipartFile.fromBytes([1, 2, 3], filename: 'p.jpg'),
      });
      final (api, server, _) = _app(data, db, explore: feed());
      expect((await api.post<J>('/explore/posts', form()))['status'], 'in_review');
      final draft = '/content/posts/${_id(3)}';
      expect(server.calls.where((c) => c.contains(draft)), ['PATCH $draft', 'POST $draft/media', 'POST $draft/submit']);

      final (refused, server2, _) = _app(data, db, explore: feed(submit: 422));
      await expectLater(
        refused.post<J>('/explore/posts', form()),
        throwsA(isA<ApiError>().having((e) => e.message, 'message', contains('Prices'))),
      );
      expect(server2.calls.last, 'DELETE $draft');
    });

    test('editing: a live post sends only the words that changed; a refused one its photos too, in order', () async {
      final sent = <List<Object?>>[];
      final path = '/content/posts/${_id(3)}';
      Future<Object?> edit(String status, String caption, List<J> photos) async {
        sent.clear();
        var media = [
          for (final m in ['a', 'b']) {'id': m, 'url': '/x', 'alt_text': ''},
        ];
        (int, Object?, Map<String, List<String>>) answer(RequestOptions o, [String? now]) {
          if (o.method != 'GET') sent.add(['${o.method} ${o.path.replaceFirst(path, '')}', _sent[o]]);
          return (200, {...post(3, asha, 'Old words', status: now ?? status), 'media': media}, {});
        }

        final (api, _, _) = _app(
          data,
          db,
          explore: {
            ...feed(),
            path: answer,
            '$path/media/a': answer,
            '$path/media/b': (o) {
              media = media.where((m) => m['id'] != 'b').toList();
              return answer(o);
            },
            '$path/media': (o) {
              media = [
                ...media,
                {'id': 'c', 'url': '/x', 'alt_text': 'New'},
              ];
              return answer(o);
            },
            '$path/media-order': answer,
            '$path/submit': (o) => answer(o, 'published'),
          },
        );
        final form = FormData.fromMap({
          'caption': caption,
          'photos': jsonEncode(photos),
          'file': MultipartFile.fromBytes([1], filename: 'c.jpg'),
        });
        return (await api.post<J>('/explore/posts/${_id(3)}', form))['status'];
      }

      final kept = [
        {'id': 'a', 'alt': 'Front teeth'},
        {'id': 'b', 'alt': ''},
      ];
      expect(await edit('published', 'Old words', kept), 'published');
      expect(sent, [
        [
          'PATCH /media/a',
          {'alt_text': 'Front teeth'},
        ],
      ]);
      await edit('published', 'New words', [
        {'id': 'a', 'alt': ''},
        {'id': 'b', 'alt': ''},
      ]);
      expect(sent, [
        [
          'PATCH ',
          {
            'caption': 'New words',
            'topics': ['root_canal'],
          },
        ],
      ]);
      expect(
        await edit('rejected', 'Old words', [
          {'file': 0, 'alt': 'New'},
          {'id': 'a', 'alt': ''},
        ]),
        'published',
      );
      expect(sent.map((s) => s.first), ['DELETE /media/b', 'POST /media', 'PUT /media-order', 'POST /submit']);
      expect(sent[2].last, {
        'ids': ['c', 'a'],
      });
    });

    test('you answer as the dentist on your own post; comments are liked, pinned and hidden', () async {
      final bodies = <Object?>[];
      final k = '/content/comments/${_id(5)}';
      final (api, server, _) = _app(
        data,
        db,
        explore: {
          ...feed(),
          '/content/posts/${_id(1)}/comments': (o) {
            bodies.add(_sent[o]);
            return (201, null, {});
          },
          for (final what in ['like', 'pinned', 'hidden']) '$k/$what': (_) => (204, null, {}),
        },
      );
      final path = '/explore/posts/${_id(1)}/comments';
      await api.post<dynamic>(path, {'text': 'Thanks'});
      await api.post<dynamic>(path, {'text': 'Yes', 'parent': _id(5), 'as': 'actor-asha'});
      await api.post<dynamic>(path, {'text': 'Yes', 'as': 'actor-clinic'}); // may not publish for it
      expect(bodies, [
        {'body': 'Thanks'},
        {'body': 'Yes', 'parent_id': _id(5), 'as_actor': 'actor-asha'},
        {'body': 'Yes'},
      ]);
      for (final (what, on) in [('like', true), ('pinned', true), ('hidden', false)]) {
        await api.post<dynamic>('/explore/comments/${_id(5)}/$what', {'on': on});
      }
      expect(server.calls.reversed.take(3).toList().reversed, ['PUT $k/like', 'PUT $k/pinned', 'DELETE $k/hidden']);
    });

    test('your posts: the clinic\'s too, and those FMD refused, with why', () async {
      final (api, _, _) = _app(
        data,
        db,
        explore: {
          ...feed(),
          '/content/me/actors': (_) => (
            200,
            [
              {'id': 'actor-asha', 'handle': 'asha', 'can_publish': true},
              {'id': 'actor-clinic', 'handle': 'smile', 'can_publish': true},
            ],
            {},
          ),
          '/public/actors/asha/posts': (_) => (404, err('not_found', 'Not found'), {}), // not public yet
          '/public/actors/smile/posts': (o) => (
            200,
            {
              'items': [
                if (o.uri.queryParameters['tab'] == 'reposts')
                  for (final n in [1, 2])
                    {
                      'post': post(n, asha, 'Saving a tooth'),
                      'reposted_by': {'name': 'Smile Clinic'},
                      'repost_note': '',
                      'at': '2026-12-26T10:00:00Z',
                    },
              ],
              'next_cursor': null,
            },
            {},
          ),
          '/content/posts': (o) => (
            200,
            o.uri.queryParameters['as_actor'] == 'actor-clinic'
                ? [
                    {...post(4, asha, 'Best in town #a', status: 'rejected'), 'moderation_reason': 'Too much praise'}
                      ..['viewer'] = {'liked': false, 'saved': false, 'can_manage': true},
                    post(5, asha, 'Half written', status: 'draft'),
                  ]
                : [post(1, asha, 'Saving a tooth')],
            {},
          ),
          '/public/media/m4/small': (_) => (200, 'x', {}),
        },
      );
      final mine = objs((await api.get<J>('/explore/feed', query: {'tab': 'mine'}))['posts']);
      // The clinic reposted the dentist's own post too (it stays theirs) and one by someone else.
      expect(mine.map((p) => (p['id'], p['reposted_by'])).toSet(), {
        (_id(1), null),
        (_id(4), null),
        (_id(2), 'Smile Clinic'),
      });
      final refused = mine.firstWhere((p) => p['id'] == _id(4));
      expect(
        (refused['label'], refused['reason'], refused['status'], refused['text']),
        ('Not published', 'Too much praise', 'rejected', 'Best in town #a'),
      );
      expect(strs(refused['images']).single, startsWith('data:'));
    });

    test('reposting: only as someone who may publish and isn\'t on the post; done and undone on the server', () async {
      final bodies = <Object?>[];
      final clinic = {'id': 'actor-clinic', 'name': 'Smile Clinic'};
      final shared = {
        ...post(1, asha, 'Saving a tooth'),
        'reposts_allowed': true,
        'repost_count': 1,
        'collaborators': [
          {...actor('clinic', 'clinic', '/clinics/${_id(7)}'), 'name': 'Smile Clinic', 'id': 'actor-clinic'},
        ],
        'viewer': {
          ...post(1, asha, '')['viewer'] as J,
          'reposted_as': ['actor-asha'],
        },
      };
      final (api, server, _) = _app(
        data,
        db,
        explore: {
          ...feed(),
          '/public/feed': (_) => (
            200,
            {
              'items': [
                {'post': shared},
                {
                  'post': {...post(2, asha, 'No reposts'), 'reposts_allowed': false},
                },
              ],
              'next_cursor': null,
            },
            {},
          ),
          '/content/me/actors': (_) => (
            200,
            [
              {'id': 'actor-asha', 'name': 'Dr asha', 'can_publish': true},
              {...clinic, 'can_publish': true},
              {'id': 'actor-new', 'name': 'New Clinic', 'can_publish': false},
            ],
            {},
          ),
          '/content/posts/${_id(1)}/reposts': (o) {
            bodies.add(_sent[o]);
            return (201, null, {});
          },
          '/content/posts/${_id(1)}/reposts/actor-asha': (_) => (204, null, {}),
          '/content/posts/${_id(1)}/collaborators/actor-clinic': (_) => (204, null, {}),
        },
      );
      final [p, closed] = objs((await api.get<J>('/explore/feed', query: {'tab': 'foryou'}))['posts']);
      expect(p['with'], ['Smile Clinic']);
      expect((p['reposts'], p['collab']), (1, 'actor-clinic'));
      expect(p['repost_as'], [
        {'id': 'actor-asha', 'name': 'Dr asha', 'on': true},
      ]);
      expect(closed.containsKey('repost_as'), isFalse);

      final path = '/explore/posts/${_id(1)}';
      await api.post<dynamic>('$path/repost', {'as': 'actor-asha', 'on': true, 'note': 'Worth a read'});
      await api.post<dynamic>('$path/repost', {'as': 'actor-asha', 'on': false});
      await api.post<dynamic>('$path/collab', {'as': 'actor-clinic', 'answer': 'leave'});
      expect(bodies, [
        {'as_actor': 'actor-asha', 'note': 'Worth a read'},
      ]);
      expect(server.calls.reversed.take(2).toList().reversed, [
        'DELETE /content/posts/${_id(1)}/reposts/actor-asha',
        'DELETE /content/posts/${_id(1)}/collaborators/actor-clinic',
      ]);
    });

    test('invites: read before FMD approves the post, then answered', () async {
      final path = '/content/posts/${_id(4)}/collaborators/actor-asha/accept';
      final (api, server, _) = _app(
        data,
        db,
        explore: {
          ...feed(),
          '/content/collab-invites': (_) => (
            200,
            [
              {
                'post': {...post(4, actor('clinic', 'clinic', '/clinics/${_id(7)}'), 'Hi', status: 'in_review')}
                  ..['published_at'] = null,
                'as_actor': {'id': 'actor-asha', 'name': 'Dr asha'},
                'invited_by': 'Karthik Iyer',
              },
            ],
            {},
          ),
          '/public/media/m4/small': (_) => (200, 'x', {}),
          path: (_) => (200, null, {}),
        },
      );
      final i = objs(await api.get<List<dynamic>>('/explore/invites')).single;
      final p = i['post'] as J;
      expect(i['by'], 'Karthik Iyer');
      expect(i['as'], {'id': 'actor-asha', 'name': 'Dr asha'});
      expect((p['label'], p['status'], p['mine']), ('Waiting for FMD review', 'in_review', false));
      expect(DateTime.tryParse(p['at'] as String), isNotNull);
      expect(strs(p['images']).single, startsWith('data:')); // its pictures aren't public yet
      await api.post<dynamic>('/explore/posts/${_id(4)}/collab', {'as': 'actor-asha', 'answer': 'accept'});
      expect(server.calls.last, 'POST $path');
    });

    test('inviting: the names go with the draft; an unknown one is said, and nothing is posted on the phone', () async {
      FormData form(String names) => FormData.fromMap({
        'caption': 'Together',
        'with': names,
        'photos': '[{"file": 0, "alt": ""}]',
        'file': MultipartFile.fromBytes([1], filename: 'p.jpg'),
      });
      final bodies = <Object?>[];
      final draft = '/content/posts/${_id(3)}';
      final (api, server, _) = _app(
        data,
        db,
        explore: {
          ...feed(),
          draft: (o) {
            if (o.method == 'DELETE') return (204, null, {});
            bodies.add(_sent[o]);
            return '${_sent[o]}'.contains('nobody')
                ? (404, err('not_found', 'No dentist or clinic called @nobody on FMD.'), {})
                : (200, post(3, asha, '', status: 'draft'), {});
          },
        },
      );
      await api.post<J>('/explore/posts', form('smile,dr-b'));
      expect((bodies.single as J)['collaborators'], ['smile', 'dr-b']);
      await expectLater(
        api.post<J>('/explore/posts', form('nobody')),
        throwsA(isA<ApiError>().having((e) => e.message, 'message', contains('@nobody'))),
      );
      expect(server.calls.last, 'DELETE $draft');
    });

    test('sample creators, moments and clips stay on the phone', () async {
      final (api, server, _) = _app(data, db, explore: feed());
      expect(await api.get<List<dynamic>>('/explore/moments'), isNotEmpty);
      expect(await api.get<List<dynamic>>('/explore/clips'), isNotEmpty);
      await api.post<dynamic>('/explore/creators/c-gums/follow');
      expect(server.calls.toSet(), {'GET /auth/me'});
      final following = objs(await api.get<List<dynamic>>('/me/following'));
      expect(following.map((c) => c['id']), [_dentist, 'c-gums']);
    });
  });
}
