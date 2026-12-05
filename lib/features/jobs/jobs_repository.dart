// FMD Jobs: the website's listings, applications and your own listings. The backend has NO jobs API yet; these are
// the proposed endpoints (see core/api/demo/demo_jobs.dart), answered only by the demo backend.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/json.dart';
import '../../core/state.dart';

/// The filters of a board, as the website has them in its query string.
class JobFilters {
  const JobFilters({
    this.space = 'dentist',
    this.q = '',
    this.role = '',
    this.city = '',
    this.type = '',
    this.exp = '',
  });
  final String space, q, role, city, type, exp;

  JobFilters copy({String? q, String? role, String? city, String? type, String? exp}) => JobFilters(
    space: space,
    q: q ?? this.q,
    role: role ?? this.role,
    city: city ?? this.city,
    type: type ?? this.type,
    exp: exp ?? this.exp,
  );

  bool get any => q.isNotEmpty || role.isNotEmpty || city.isNotEmpty || type.isNotEmpty || exp.isNotEmpty;

  Map<String, String> get query => {
    'space': space,
    if (q.isNotEmpty) 'q': q,
    if (role.isNotEmpty) 'role': role,
    if (city.isNotEmpty) 'city': city,
    if (type.isNotEmpty) 'type': type,
    if (exp.isNotEmpty) 'experience': exp,
  };

  @override
  bool operator ==(Object other) => other is JobFilters && other.query.toString() == query.toString();
  @override
  int get hashCode => query.toString().hashCode;
}

final jobsHomeProvider = FutureProvider.autoDispose<J>((ref) => ref.read(apiProvider).get<J>('/jobs/home'));
final jobsListProvider = FutureProvider.autoDispose.family<List<J>, JobFilters>((ref, f) async {
  final r = await ref.read(apiProvider).get<J>('/jobs', query: f.query);
  return objs(r['items']);
});
final jobProvider = FutureProvider.autoDispose.family<J, String>(
  (ref, id) => ref.read(apiProvider).get<J>('/jobs/$id'),
);
final employerProvider = FutureProvider.autoDispose.family<J, String>(
  (ref, id) => ref.read(apiProvider).get<J>('/jobs/employers/$id'),
);
final myApplicationsProvider = FutureProvider.autoDispose<List<J>>(
  (ref) async => objs((await ref.read(apiProvider).get<J>('/jobs/applications'))['items']),
);
final myListingsProvider = FutureProvider.autoDispose<J>((ref) => ref.read(apiProvider).get<J>('/jobs/mine'));
final applicantsProvider = FutureProvider.autoDispose.family<List<J>, String>(
  (ref, id) async => objs((await ref.read(apiProvider).get<J>('/jobs/$id/applicants'))['items']),
);
final careerProvider = FutureProvider.autoDispose<J>((ref) => ref.read(apiProvider).get<J>('/jobs/career'));

final jobsRepoProvider = Provider((ref) => JobsRepo(ref));

class JobsRepo {
  JobsRepo(this._ref);
  final Ref _ref;

  void _refresh([String? id]) {
    _ref
      ..invalidate(jobsHomeProvider)
      ..invalidate(myApplicationsProvider)
      ..invalidate(myListingsProvider);
    if (id != null) _ref.invalidate(jobProvider(id));
  }

  Future<void> apply(String id, String note) async {
    await _ref.read(apiProvider).post<J>('/jobs/$id/apply', {'note': note});
    _refresh(id);
  }

  Future<bool> toggleSaved(String id) async {
    final r = await _ref.read(apiProvider).post<J>('/jobs/$id/save');
    _ref.invalidate(jobProvider(id));
    return r['saved'] == true;
  }

  Future<void> report(String id, String reason, String note) async {
    await _ref.read(apiProvider).post<J>('/jobs/$id/report', {'reason': reason, 'note': note});
  }

  Future<J> saveCareer(J body) async {
    final r = await _ref.read(apiProvider).put<J>('/jobs/career', body);
    _ref.invalidate(careerProvider);
    return r;
  }

  Future<J> post(J body) async {
    final r = await _ref.read(apiProvider).post<J>('/jobs', body);
    _refresh();
    return r;
  }

  Future<void> close(String id) async {
    await _ref.read(apiProvider).post<J>('/jobs/$id/close');
    _refresh(id);
  }

  Future<void> renew(String id) async {
    await _ref.read(apiProvider).post<J>('/jobs/$id/renew');
    _refresh(id);
  }

  Future<void> setStatus(String job, String application, String status) async {
    await _ref.read(apiProvider).patch<J>('/jobs/$job/applicants/$application', {'status': status});
    _ref.invalidate(applicantsProvider(job));
  }

  /// A chat with the employer of a job; returns its id.
  Future<String> message(String employerId, String name) async =>
      (await _ref.read(apiProvider).post<J>('/me/chats', {'employer_id': employerId, 'name': name}))['id'] as String;
}
