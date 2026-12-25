// The full app on a real backend: the demo's screens' own repositories through UnionBackend, signed in as the demo
// patient of server/scripts/seed_demo.py. Books, moves, edits and cancels one visit, and pays for another
// (needs the server's PATCH /me/appointments/{id}; PAYMENTS_ENABLED=true with the `log` provider; and the demo clinic
// with a payment account and one consultation fee, 300, not a range).
// Run: FMD_API_BASE and FMD_DEMO_PASSWORD (PASSWORD in that script) as dart-defines or environment, tag `live`.
@Tags(['live'])
library;

import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fmd_app/core/api/api_client.dart';
import 'package:fmd_app/core/api/demo/demo_backend.dart';
import 'package:fmd_app/core/api/demo/demo_data.dart';
import 'package:fmd_app/core/models/json.dart';
import 'package:fmd_app/core/state.dart';
import 'package:fmd_app/features/auth/data/auth_repository.dart';
import 'package:fmd_app/features/booking/data/booking_repository.dart';
import 'package:fmd_app/features/explore/data/explore_repository.dart';
import 'package:fmd_app/features/payments/data/payments_repository.dart';
import 'package:fmd_app/features/records/data/records_repository.dart';

const _base = String.fromEnvironment('FMD_API_BASE');
const _password = String.fromEnvironment('FMD_DEMO_PASSWORD');

void main() {
  test('the demo screens on the real backend', skip: _password.isEmpty ? 'needs FMD_DEMO_PASSWORD' : null, () async {
    final data = await DemoData.load((p) => File(p).readAsString());
    final demo = DemoBackend(data, await DemoDb.open(data), latency: Duration.zero);
    final api = ApiClient(
      baseUrl: _base,
      jar: CookieJar(),
      userAgent: 'FMD/test',
      adapter: UnionBackend(IOHttpClientAdapter(), demo),
    );
    final app = ProviderContainer(retry: (_, _) => null, overrides: [apiProvider.overrideWithValue(api)]);
    addTearDown(app.dispose);
    Future<T> fresh<T>(FutureProvider<T> p) {
      app.invalidate(p);
      app.listen(p, (_, _) {});
      return app.read(p.future);
    }

    final found = await api.get<J>('/providers', query: {'q': 'Priya Sharma'});
    final priya = objs(found['items']).first;
    expect(priya['next_slot'], isNotNull);
    final id = priya['public_id'] as String;
    final areas = await api.get<List<dynamic>>('/reference/areas');
    expect(areas, contains('Vijay Nagar'));
    final near = await api.get<J>('/providers', query: {'area': 'Vijay Nagar'});
    expect(objs(near['items']).map((c) => c['public_id']), contains(id));

    await app.read(authRepoProvider).loginWithPassword('+919000000104', _password);
    await app.read(sessionProvider.notifier).reload();
    final me = app.read(sessionProvider).value!;
    expect(me.fullName, 'Rahul Gupta');

    final venue = (await fresh(venuesProvider(id))).single;
    expect((venue.name, venue.fee, venue.payOnline), ('FMD Demo Dental Clinic', 300, true));
    expect(venue.timing, contains('Mon'));
    final days = await fresh(slotsProvider(id));
    final day = days.last, slot = day.venues.first.slots.first;

    final repo = app.read(bookingRepoProvider);
    final a = await repo.book(
      publicId: id,
      date: day.date,
      time: slot.time,
      reason: 'cleaning',
      note: 'App check',
      clinicId: venue.id,
    );
    expect(
      (a.date, a.time, a.reason, a.note, a.status, a.publicId),
      (day.date, slot.time, 'cleaning', 'App check', 'requested', id),
    );
    final later = day.venues.first.slots.last;
    await repo.reschedule(a.id, date: day.date, time: later.time, clinicId: venue.id);
    await repo.update(a.id, note: 'App check, moved', reason: 'followup');
    final moved = (await fresh(appointmentsProvider)).firstWhere((x) => x.id == a.id);
    expect(
      (moved.date, moved.time, moved.status, moved.reason, moved.note),
      (day.date, later.time, 'requested', 'followup', 'App check, moved'),
    );
    final gone = await repo.cancel(a.id);
    expect([gone.status, ...gone.events.map((e) => e.kind)], ['cancelled', 'requested', 'cancelled']);

    // Paid online while booking: confirmed at once, and refunded when cancelled in time.
    final b = await repo.book(
      publicId: id,
      date: day.date,
      time: slot.time,
      reason: 'consultation',
      clinicId: venue.id,
      payOnline: true,
    );
    final pay = app.read(paymentsRepoProvider);
    final order = await pay.createOrder('consultation', b.id);
    final step = await pay.pay(order.orderId, {
      'method': 'card',
      'number': '4111 1111 1111 1111',
      'expiry': '12/39',
      'cvv': '123',
      'name': 'Rahul Gupta',
    });
    final paid = await pay.verify(await pay.complete(step.attemptId!, otp: '123456'));
    expect((paid.paid, paid.amount), (true, 300));
    expect(paid.receiptNo, startsWith('RCT-'));
    final sure = await fresh(appointmentProvider(b.id));
    expect((sure.status, sure.payment!.method, sure.payment!.canPay), ('confirmed', 'Card', false));
    expect(sure.events.map((e) => e.kind), containsAll(['requested', 'paid', 'confirmed']));
    final back = await repo.cancel(b.id);
    expect((back.status, back.payment!.refund!.amount), ('cancelled', sure.refundAmount));

    for (final p in await fresh(paymentsProvider)) {
      await fresh(receiptProvider(p.orderId));
    }
    for (final r in await fresh(recordsProvider)) {
      await fresh(recordProvider(r.id));
    }

    // On the phone, for this person.
    expect(objs((await api.get<J>('/explore/feed'))['posts']), isNotEmpty);
    await app.read(exploreRepoProvider).saveDentist(id);
    expect(objs(await api.get<List<dynamic>>('/me/saved-dentists')).single['name'], 'Priya Sharma');
    for (final path in [
      '/jobs/home',
      '/me/chats',
      '/me/edge',
      '/me/membership',
      '/assistant/conversations',
      '/me/shares',
    ]) {
      await api.get<Object?>(path);
    }
    await api.patch<J>('/me/cover', {'image': 'data:image/png;base64,AA=='});
    await app.read(sessionProvider.notifier).reload();
    expect(app.read(sessionProvider).value!.raw['cover'], startsWith('data:image/png'));
    await app.read(sessionProvider.notifier).signOut();
  });
}
