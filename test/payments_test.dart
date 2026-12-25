import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/core/api/api_client.dart';
import 'package:fmd_app/core/api/api_error.dart';
import 'package:fmd_app/core/api/demo/demo_backend.dart';
import 'package:fmd_app/core/api/demo/demo_data.dart';
import 'package:fmd_app/core/state.dart';
import 'package:fmd_app/features/auth/data/auth_repository.dart';
import 'package:fmd_app/features/booking/data/booking_repository.dart';
import 'package:fmd_app/features/business/business_repository.dart';
import 'package:fmd_app/features/payments/data/payments_repository.dart';

late DemoData data;

Future<ProviderContainer> app(String mobile) async {
  final b = DemoBackend(
    data,
    await DemoDb.open(data),
    latency: Duration.zero,
    asset: (p) async => File(p).readAsBytes(),
  );
  final api = ApiClient(baseUrl: 'https://demo.test/api/v1', jar: CookieJar(), userAgent: 'FMD/test', adapter: b);
  final c = ProviderContainer(overrides: [apiProvider.overrideWithValue(api)]);
  addTearDown(c.dispose);
  await c.read(authRepoProvider).loginWithPassword(mobile, 'Demo@1234');
  await c.read(sessionProvider.notifier).reload();
  return c;
}

Matcher says(String m) => throwsA(isA<ApiError>().having((e) => e.message, 'message', m));

const card = {'number': '4111111111111111', 'expiry': '12/39', 'cvv': '123', 'name': 'Priya'};

/// A visit a week ahead (so cancelling is more than a day before, and refunds in full), at the demo dentist's clinic.
Future<Appointment> bookOnline(ProviderContainer c) async {
  const id = 'FMD-D-41002171';
  final days = await c.read(slotsProvider(id).future);
  final day = days.last;
  final v = day.venues.firstWhere((v) => v.slots.any((s) => s.bookable));
  return c
      .read(bookingRepoProvider)
      .book(
        publicId: id,
        date: day.date,
        time: v.slots.firstWhere((s) => s.bookable).time,
        reason: 'consultation',
        clinicId: v.id,
        payOnline: true,
      );
}

/// The whole Razorpay-shaped journey: order, pay, OTP, then the server's signature check.
Future<PayOrder> payByCard(ProviderContainer c, String orderId) async {
  final repo = c.read(paymentsRepoProvider);
  final s = await repo.pay(orderId, {'method': 'card', ...card});
  expect(s.action, 'otp');
  final done = await repo.complete(s.attemptId!, otp: '123456');
  expect(done.authorized, isTrue);
  return repo.verify(done);
}

void main() {
  setUpAll(() async => data = await DemoData.load((p) => File(p).readAsString()));

  test(
    'pay a visit online: unpaid until the signature is verified, then confirmed; a forged signature is refused',
    () async {
      final c = await app('9000000001');
      final a = await bookOnline(c);
      expect((a.status, a.payment!.status, a.payment!.canPay), ('requested', 'unpaid', true));
      expect(a.fee, greaterThan(0));

      final repo = c.read(paymentsRepoProvider);
      final o = await repo.createOrder('consultation', a.id);
      expect(o.amount, a.fee, reason: 'the server decides the amount');
      expect((await repo.createOrder('consultation', a.id)).orderId, o.orderId, reason: 'one open order per visit');

      final s = await repo.pay(o.orderId, {'method': 'card', ...card});
      final done = await repo.complete(s.attemptId!, otp: '123456');
      // A made-up signature is not believed, and nothing is paid.
      await expectLater(
        c.read(apiProvider).post('/me/payments/verify', {
          'razorpay_order_id': o.orderId,
          'razorpay_payment_id': done.paymentId,
          'razorpay_signature': 'forged',
        }),
        says('Payment verification failed: the signature does not match. You have not been charged.'),
      );
      expect((await c.read(appointmentProvider(a.id).future)).payment!.paid, isFalse);

      final paid = await repo.verify(done);
      expect((paid.status, paid.method, paid.methodLabel), ('paid', 'card', 'Visa card •••• 1111'));
      expect(paid.receiptNo, startsWith('FMD-RCT-'));
      c.invalidate(appointmentProvider(a.id));
      final after = await c.read(appointmentProvider(a.id).future);
      expect((after.status, after.payment!.status, after.payment!.canPay), ('confirmed', 'paid', false));
      expect(after.events.map((e) => e.kind), containsAll(['requested', 'paid', 'confirmed']));
      // verifying twice (or the webhook arriving after) changes nothing; paying again is refused
      expect((await repo.verify(done)).status, 'paid');
      await expectLater(repo.createOrder('consultation', a.id), says('This appointment is already paid.'));
      expect((await c.read(paymentsProvider.future)).single.status, 'paid');
    },
  );

  test('failed payments leave the order open to retry: declined card, no funds, failing UPI, wrong OTP, cancelled bank page', () async {
    final c = await app('9000000001');
    final a = await bookOnline(c);
    final repo = c.read(paymentsRepoProvider);
    final o = await repo.createOrder('consultation', a.id);

    var s = await repo.pay(o.orderId, {'method': 'card', ...card, 'number': '4000000000000002'});
    var r = await repo.complete(s.attemptId!, otp: '123456');
    expect((r.failed, r.errorCode), (true, 'card_declined'));
    s = await repo.pay(o.orderId, {'method': 'card', ...card, 'number': '4000000000009995'});
    expect((await repo.complete(s.attemptId!, otp: '123456')).errorCode, 'insufficient_funds');
    await expectLater(
      repo.pay(o.orderId, {'method': 'card', ...card, 'number': '4111111111111112'}),
      says('Enter a valid card number.'),
    );
    await expectLater(
      repo.pay(o.orderId, {'method': 'upi', 'vpa': 'nope'}),
      says('Enter a valid UPI ID, like name@okhdfc.'),
    );

    s = await repo.pay(o.orderId, {'method': 'upi', 'vpa': 'failure@razorpay'});
    expect((s.action, s.status), ('upi', 'requires_action'));
    expect((await repo.complete(s.attemptId!, approve: true)).errorCode, 'upi_declined');

    s = await repo.pay(o.orderId, {'method': 'card', ...card});
    await expectLater(
      repo.complete(s.attemptId!, otp: '000000'),
      says('Incorrect OTP. In this demo the OTP is 123456.'),
    );
    s = await repo.pay(o.orderId, {'method': 'netbanking', 'bank': 'HDFC'});
    expect((await repo.complete(s.attemptId!, approve: false)).errorCode, 'payment_cancelled');

    expect((await c.read(orderProvider(o.orderId).future)).status, 'created', reason: 'still open');
    s = await repo.pay(o.orderId, {'method': 'upi', 'vpa': 'success@razorpay'});
    final paid = await repo.verify(await repo.complete(s.attemptId!, approve: true));
    expect((paid.status, paid.methodLabel), ('paid', 'UPI · success@razorpay'));
  });

  test('cancelling refunds by policy: a week ahead is a full refund; nothing paid means nothing to refund', () async {
    final c = await app('9000000001');
    final a = await bookOnline(c);
    expect(a.refundPercent, 100);
    final repo = c.read(paymentsRepoProvider);
    final o = await payByCard(c, (await repo.createOrder('consultation', a.id)).orderId);
    c.invalidate(appointmentProvider(a.id));
    expect((await c.read(appointmentProvider(a.id).future)).refundAmount, o.amount);

    final cancelled = await c.read(bookingRepoProvider).cancel(a.id);
    expect((cancelled.status, cancelled.payment!.status), ('cancelled', 'refunded'));
    expect((cancelled.payment!.refund!.amount, cancelled.payment!.refund!.percent), (o.amount, 100));
    final receipt = await c.read(receiptProvider(o.orderId).future);
    expect((receipt.status, receipt.refunded), ('refunded', o.amount));
    expect(receipt.refunds.single.eta, contains('5 to 7 working days'));

    final b = await bookOnline(c);
    final unpaid = await c.read(bookingRepoProvider).cancel(b.id);
    expect(unpaid.status, 'cancelled');
    expect(unpaid.payment!.refund, isNull);
    await expectLater(c.read(bookingRepoProvider).cancel(b.id), says('This appointment is already cancelled.'));
  });

  test('a treatment bill after the visit: SaveIN no-cost EMI for the big amount, schedule on the receipt, ineligible PAN refused', () async {
    final c = await app('9000000001');
    final a = await bookOnline(c);
    final repo = c.read(paymentsRepoProvider);
    await payByCard(c, (await repo.createOrder('consultation', a.id)).orderId);
    await expectLater(repo.createOrder('treatment', a.id), says('There is no bill to pay.'));
    await c.read(bookingRepoProvider).completeVisit(a.id);
    final bill = (await c.read(appointmentProvider(a.id).future)).bill!;
    expect((bill.status, bill.credit, bill.total), ('unpaid', a.fee, bill.subtotal - a.fee));

    final o = await repo.createOrder('treatment', a.id);
    expect(o.amount, bill.total);
    expect(o.emiEligible, isTrue);
    expect(o.emiPlans.map((p) => p.months).toList(), [3, 6, 9, 12]);
    expect(o.emiPlans.first.perMonth, (o.amount / 3).ceil());

    final emi = {'method': 'emi', 'months': 6, 'pan': 'ABCDE1234F', 'mobile': '9000000001', 'card': card};
    await expectLater(repo.pay(o.orderId, {...emi, 'pan': 'abc'}), says('Enter a valid PAN, like ABCDE1234F.'));
    final no = await repo.pay(o.orderId, {...emi, 'pan': 'ABCDE1234Z'});
    expect((no.failed, no.errorCode), (true, 'emi_not_eligible'));

    final s = await repo.pay(o.orderId, emi);
    expect((s.action, s.emi!.months), ('otp', 6));
    final paid = await repo.verify(await repo.complete(s.attemptId!, otp: '123456'));
    expect((paid.status, paid.method), ('paid', 'emi'));
    expect(paid.emi!.schedule, hasLength(6));
    expect(paid.emi!.schedule.fold<int>(0, (s, i) => s + i.amount), o.amount, reason: 'instalments add up exactly');
    expect(paid.emi!.loanRef, startsWith('SVN-'));
    c.invalidate(appointmentProvider(a.id));
    expect((await c.read(appointmentProvider(a.id).future)).bill!.status, 'paid');
  });

  test('EMI is not offered on a small consultation fee', () async {
    final c = await app('9000000001');
    final a = await bookOnline(c);
    final o = await c.read(paymentsRepoProvider).createOrder('consultation', a.id);
    expect(o.emiEligible, isFalse);
    expect(o.emiPlans, isEmpty);
    await expectLater(
      c.read(paymentsRepoProvider).pay(o.orderId, {
        'method': 'emi',
        'months': 3,
        'pan': 'ABCDE1234F',
        'mobile': '9000000001',
        'card': card,
      }),
      says('EMI is available on orders of ₹3000 and above.'),
    );
  });

  test('a membership is active only after it is paid through the gateway, and only for the right account', () async {
    final c = await app('9000000004');
    final orderId = await c.read(businessRepoProvider).checkout('dentist');
    expect(c.read(sessionProvider).value!.raw['membership'], isNull, reason: 'not active before paying');
    final paid = await payByCard(c, orderId);
    expect(paid.kind, 'membership');
    expect(paid.breakdown.last.label, 'GST (18%)');
    await c.read(businessRepoProvider).refreshAfterPay();
    expect((c.read(sessionProvider).value!.raw['membership'] as Map)['plan'], 'dentist');

    final patient = await app('9000000001');
    await expectLater(
      patient.read(businessRepoProvider).checkout('dentist'),
      says("This plan isn't for your account."),
    );
  });

  test('editing a visit, and what each person can see', () async {
    final c = await app('9000000001');
    final a = await bookOnline(c);
    await c.read(bookingRepoProvider).update(a.id, note: 'Sensitive tooth', reason: 'cleaning');
    final after = await c.read(appointmentProvider(a.id).future);
    expect((after.note, after.reason), ('Sensitive tooth', 'cleaning'));
    expect(after.events.last.kind, 'edited');
    await expectLater(
      c.read(bookingRepoProvider).update(a.id, reason: 'nonsense'),
      says('Choose what the visit is for'),
    );
    final other = await app('9000000004');
    await expectLater(other.read(apiProvider).get('/me/appointments/${a.id}'), says('Appointment not found'));
    await expectLater(
      other.read(paymentsRepoProvider).createOrder('consultation', a.id),
      says('Appointment not found'),
    );
  });
}
