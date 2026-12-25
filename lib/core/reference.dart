import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/json.dart';
import 'state.dart';

/// Fixed lists from /reference (cached for the app's life). `{code: name}` keeps the server order.
typedef Options = Map<String, String>;

Options _codeName(List<dynamic> list) => {for (final o in list.cast<J>()) o['code'] as String: o['name'] as String};

final councilsProvider = FutureProvider<Options>(
  (ref) async => _codeName(await ref.read(apiProvider).get<List<dynamic>>('/reference/dental-councils')),
);
final statesProvider = FutureProvider<Options>(
  (ref) async => _codeName(await ref.read(apiProvider).get<List<dynamic>>('/reference/indian-states')),
);
final specialtiesProvider = FutureProvider<Options>(
  (ref) async => _codeName(await ref.read(apiProvider).get<List<dynamic>>('/reference/mds-specialties')),
);
final practiceAreasProvider = FutureProvider<Options>(
  (ref) async => _codeName(await ref.read(apiProvider).get<List<dynamic>>('/reference/practice-areas')),
);
final countriesProvider = FutureProvider<List<String>>(
  (ref) async => (await ref.read(apiProvider).get<List<dynamic>>('/reference/countries')).cast<String>(),
);

class Treatment {
  const Treatment(this.code, this.name, this.group);
  final String code, name, group;
}

final treatmentsProvider = FutureProvider<List<Treatment>>(
  (ref) async => [
    for (final t in (await ref.read(apiProvider).get<List<dynamic>>('/reference/treatments')).cast<J>())
      Treatment(t['code'] as String, t['name'] as String, t['group'] as String? ?? ''),
  ],
);

/// Language search is the server's (`/reference/languages?q=`): same order as the web.
final languageSearchProvider = FutureProvider.family<List<J>, String>(
  (ref, q) async =>
      (await ref
              .read(apiProvider)
              .get<List<dynamic>>('/reference/languages', query: {'q': q, 'limit': q.isEmpty ? 50 : 20}))
          .cast<J>(),
);

/// `/reference/colleges` answers `{name, state}`; the form only needs the name.
final collegeSearchProvider = FutureProvider.autoDispose.family<List<String>, String>((ref, q) async {
  if (q.trim().length < 2) return const [];
  // Debounce, as in suggestProvider: a newer keystroke disposes this one before the call goes out.
  var disposed = false;
  ref.onDispose(() => disposed = true);
  await Future<void>.delayed(const Duration(milliseconds: 220));
  if (disposed) return const [];
  return [
    for (final c in await ref.read(apiProvider).get<List<dynamic>>('/reference/colleges', query: {'q': q}))
      (c as J)['name'] as String,
  ];
});
