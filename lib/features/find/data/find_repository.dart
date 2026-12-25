import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/json.dart';
import '../../../core/models/providers.dart';
import '../../../core/state.dart';

/// A search as the API takes it. A record, so equal searches share one cached answer.
typedef SearchParams = ({String q, String? specialty, String? treatment, String? language, String sort, int page});

/// Where, and "Available today". Sent to the server, never applied here.
final visitFilterProvider = NotifierProvider<VisitFilter, ({String? area, bool today})>(VisitFilter.new);

class VisitFilter extends Notifier<({String? area, bool today})> {
  @override
  ({String? area, bool today}) build() => (area: null, today: false);
  void set({String? area, required bool today}) => state = (area: area, today: today);
}

/// Filters another screen (FMD AI) wants Find to show.
final findPresetProvider = NotifierProvider<FindPreset, ({String? specialty, String? treatment})?>(FindPreset.new);

class FindPreset extends Notifier<({String? specialty, String? treatment})?> {
  @override
  ({String? specialty, String? treatment})? build() => null;
  void set(({String? specialty, String? treatment})? v) => state = v;
}

const emptySearch = (q: '', specialty: null, treatment: null, language: null, sort: 'relevance', page: 1);

/// GET /providers. The order is the server's: never sorted, filtered or re-ranked here.
final searchProvider = FutureProvider.autoDispose.family<ProviderSearch, SearchParams>((ref, s) async {
  // Back from a profile shows the same page without a new search; dropped after 5 minutes.
  final link = ref.keepAlive();
  final timer = Timer(const Duration(minutes: 5), link.close);
  ref.onDispose(timer.cancel);
  final r = await ref
      .read(apiProvider)
      .get<J>(
        '/providers',
        query: {
          'q': s.q,
          'specialty': s.specialty,
          'treatment': s.treatment,
          'language': s.language,
          'sort': s.sort,
          'page': s.page,
        },
      );
  return ProviderSearch.fromJson(r);
});

final suggestProvider = FutureProvider.autoDispose.family<List<Suggestion>, String>((ref, q) async {
  if (q.length < 2) return const [];
  // Debounce: a newer keystroke disposes this provider before the call goes out.
  var disposed = false;
  ref.onDispose(() => disposed = true);
  await Future<void>.delayed(const Duration(milliseconds: 220));
  if (disposed) return const [];
  final r = await ref.read(apiProvider).get<List<dynamic>>('/providers/suggest', query: {'q': q});
  return r.cast<J>().map(Suggestion.fromJson).toList();
});

/// GET /providers/{id}?sid&pos: sid/pos tell the server which result was opened (anonymous).
final providerDetailProvider = FutureProvider.autoDispose.family<ProviderDetail, ({String id, String? sid, int? pos})>(
  (ref, a) async => ProviderDetail.fromJson(
    await ref.read(apiProvider).get<J>('/providers/${a.id}', query: {'sid': a.sid, 'pos': a.pos}),
  ),
);

/// Language filter: the API's own first 50 (English and India's languages).
final filterLanguagesProvider = FutureProvider<Map<String, String>>((ref) async {
  final r = await ref.read(apiProvider).get<List<dynamic>>('/reference/languages', query: {'limit': 50});
  return {
    for (final l in r.cast<J>())
      l['code'] as String: l['native'] != null && l['native'] != l['name']
          ? '${l['name']} (${l['native']})'
          : l['name'] as String,
  };
});
