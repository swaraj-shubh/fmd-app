// Phases 7 and 8: jobs, memberships (demo payments), clinic billing and reports, suppliers, company pages and
// FMD Scholar. The backend has NO such API yet; these are the proposed endpoints (docs/apis-phase7-8.md),
// answered only by the demo backend and shown in demo builds only.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/json.dart';
import '../../core/state.dart';

J _j(Object? v) => v as J;

final plansProvider = FutureProvider.autoDispose<J>((ref) => ref.read(apiProvider).get<J>('/me/membership'));
final billsProvider = FutureProvider.autoDispose.family<J, String>(
  (ref, c) => ref.read(apiProvider).get<J>('/clinics/$c/bills'),
);
final reportsProvider = FutureProvider.autoDispose.family<J, String>(
  (ref, c) => ref.read(apiProvider).get<J>('/clinics/$c/reports'),
);
final suppliersProvider = FutureProvider.autoDispose.family<J, String>(
  (ref, c) => ref.read(apiProvider).get<J>('/clinics/$c/suppliers'),
);
final companyProvider = FutureProvider.autoDispose<J>((ref) => ref.read(apiProvider).get<J>('/company'));
final scholarProvider = FutureProvider.autoDispose<J>((ref) => ref.read(apiProvider).get<J>('/scholar'));
final scholarTopicProvider = FutureProvider.autoDispose.family<J, String>(
  (ref, id) => ref.read(apiProvider).get<J>('/scholar/$id'),
);

final businessRepoProvider = Provider((ref) => BusinessRepository(ref));

class BusinessRepository {
  BusinessRepository(this._ref);
  final Ref _ref;
  Future<Object?> _post(String path, [Object? body]) => _ref.read(apiProvider).post<dynamic>(path, body);

  /// Opens a payment order for a plan (the server decides the amount). The plan is active only once the checkout
  /// page has been paid and verified: call [refreshAfterPay] when it closes.
  Future<String> checkout(String plan) async =>
      _j(await _post('/me/membership/checkout', {'plan': plan}))['order_id'] as String;

  Future<void> refreshAfterPay() async {
    _ref.invalidate(plansProvider);
    await _ref.read(sessionProvider.notifier).reload();
  }

  Future<void> bill(String clinic, J body) async {
    await _post('/clinics/$clinic/bills', body);
    _ref
      ..invalidate(billsProvider(clinic))
      ..invalidate(reportsProvider(clinic));
  }

  Future<void> requestQuote(String clinic, J body) async {
    await _post('/clinics/$clinic/suppliers/quotes', body);
    _ref.invalidate(suppliersProvider(clinic));
  }

  Future<void> addProduct(String name, String price) async {
    await _post('/company/products', {'name': name, 'price': price});
    _ref.invalidate(companyProvider);
  }

  Future<void> saveAbout(String about) async {
    await _ref.read(apiProvider).patch<dynamic>('/company', {'about': about});
    _ref.invalidate(companyProvider);
  }

  Future<void> replyQuote(String quote, String text) async {
    await _post('/company/quotes/$quote/reply', {'text': text});
    _ref.invalidate(companyProvider);
  }

  Future<J> submitQuiz(String topic, List<int?> answers) async {
    final r = _j(await _post('/scholar/$topic/quiz', {'answers': answers}));
    _ref.invalidate(scholarProvider);
    return r;
  }
}

String rupees(num n) {
  if (n < 0) return '−${rupees(-n)}';
  final paise = (n * 100).round();
  if (paise % 100 != 0) return '${rupees(paise ~/ 100)}.${'${paise % 100}'.padLeft(2, '0')}';
  final s = '${paise ~/ 100}';
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '₹${parts.join(',')},$last3';
}
