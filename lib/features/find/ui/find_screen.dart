import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/config.dart';
import '../../../app/theme/tokens.dart';
import '../../booking/data/booking_repository.dart' show areasProvider;
import '../../../core/api/api_error.dart';
import '../../../core/models/providers.dart';
import '../../../core/reference.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../verification/ui/verification_banner.dart';
import '../data/find_repository.dart';
import 'dentist_sheet.dart';
import 'web_widgets.dart';

const _sorts = {'relevance': 'Best match', 'experience': 'Most experienced', 'name': 'Name (A–Z)'};

/// B2 Find a dentist. Public: visitors see Log in / Create account on top.
class FindScreen extends ConsumerStatefulWidget {
  const FindScreen({super.key, this.visitor = false});
  final bool visitor;
  @override
  ConsumerState<FindScreen> createState() => _FindScreenState();
}

class _FindScreenState extends ConsumerState<FindScreen> {
  final _q = TextEditingController();
  final _focus = FocusNode();
  SearchParams _s = emptySearch;
  String _typing = '';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _run(SearchParams s) {
    _focus.unfocus();
    setState(() {
      _s = s;
      _typing = '';
    });
  }

  void _search() => _run((
    q: _q.text.trim().length > 100 ? _q.text.trim().substring(0, 100) : _q.text.trim(),
    specialty: _s.specialty,
    treatment: _s.treatment,
    language: _s.language,
    sort: _s.sort,
    page: 1,
  ));

  void _pick(Suggestion x) {
    if (x.kind == 'dentist' && x.publicId != null) {
      _focus.unfocus();
      context.push('/dentists/${x.publicId}');
      return;
    }
    final p = x.params;
    _q.text = p['q'] ?? '';
    _run((
      q: p['q'] ?? '',
      specialty: p['specialty'],
      treatment: p['treatment'],
      language: p['language'],
      sort: p['sort'] ?? 'relevance',
      page: 1,
    ));
  }

  SearchParams _with({
    String? q,
    Object? specialty = _keep,
    Object? treatment = _keep,
    Object? language = _keep,
    String? sort,
    int? page,
  }) => (
    q: q ?? _s.q,
    specialty: specialty == _keep ? _s.specialty : specialty as String?,
    treatment: treatment == _keep ? _s.treatment : treatment as String?,
    language: language == _keep ? _s.language : language as String?,
    sort: sort ?? _s.sort,
    page: page ?? 1,
  );

  void _visit({String? area, required bool today}) {
    ref.read(visitFilterProvider.notifier).set(area: area, today: today);
    _run(_with()); // back to page 1
  }

  void _clearAll() {
    ref.read(visitFilterProvider.notifier).set(area: null, today: false);
    _q.clear();
    _run(emptySearch);
  }

  @override
  Widget build(BuildContext context) {
    final specialties = ref.watch(specialtiesProvider).value ?? const {};
    final treatments = ref.watch(treatmentsProvider).value ?? const [];
    final langs = ref.watch(filterLanguagesProvider).value ?? const {};
    final tName = {for (final t in treatments) t.code: t.name};
    final chips = <(String, String, VoidCallback)>[
      if (_s.q.isNotEmpty)
        (
          'q',
          '“${_s.q}”',
          () {
            _q.clear();
            _run(_with(q: ''));
          },
        ),
      if (_s.specialty != null)
        ('specialty', specialties[_s.specialty] ?? _s.specialty!, () => _run(_with(specialty: null))),
      if (_s.treatment != null) ('treatment', tName[_s.treatment] ?? _s.treatment!, () => _run(_with(treatment: null))),
      if (_s.language != null) ('language', langs[_s.language] ?? _s.language!, () => _run(_with(language: null))),
    ];
    final visit = ref.watch(visitFilterProvider);
    final preset = ref.watch(findPresetProvider);
    if (preset != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(findPresetProvider.notifier).set(null);
        _q.clear();
        _run((
          q: '',
          specialty: preset.specialty,
          treatment: preset.treatment,
          language: null,
          sort: 'relevance',
          page: 1,
        ));
      });
    }
    final suggestions = _focus.hasFocus && _typing.length >= 2 ? ref.watch(suggestProvider(_typing)).value : null;

    final body = <Widget>[
      if (widget.visitor)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            children: [
              RoundIconButton(
                'back',
                label: 'Back',
                onTap: () => context.canPop() ? context.pop() : context.go('/welcome'),
              ),
              const Spacer(),
              Btn.small('Log in', onPressed: () => context.push('/login')),
              const SizedBox(width: 8),
              Btn.small('Create account', kind: BtnKind.primary, onPressed: () => context.push('/join')),
            ],
          ),
        )
      else
        const VerificationBanner(),
      const Heading(
        'Find a dentist',
        sub: 'Every dentist here has had their registration checked with their State Dental Council by FMD.',
      ),
      // The website's search card: area, what you need, Search.
      CardBox(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (Config.full)
              SelectField<String?>(
                key: ValueKey('area-${visit.area}'),
                label: 'City or area',
                hint: Config.demo ? 'Anywhere in Bengaluru' : 'Anywhere',
                items: {
                  null: Config.demo ? 'Anywhere in Bengaluru' : 'Anywhere',
                  for (final a in ref.watch(areasProvider).value ?? const <String>[]) a: a,
                },
                value: visit.area,
                onChanged: (v) => _visit(area: v, today: visit.today),
              ),
            const FieldLabel('What do you need help with?'),
            TextField(
              controller: _q,
              focusNode: _focus,
              maxLength: 100,
              textInputAction: TextInputAction.search,
              onChanged: (v) => setState(() => _typing = v.trim().toLowerCase().split(RegExp(r'\s+')).join(' ')),
              onSubmitted: (_) => _search(),
              style: T.body.copyWith(fontSize: 15),
              decoration: const InputDecoration(
                counterText: '',
                hintText: 'e.g. bleeding gums, braces, Dr. Iyer',
                prefixIcon: Padding(
                  padding: EdgeInsets.all(12),
                  child: FmdIcon('search', size: 18, color: T.muted),
                ),
              ),
            ),
            if (suggestions != null && suggestions.isNotEmpty) _Suggestions(suggestions, onPick: _pick),
            const Gap(10),
            Btn('Search', onPressed: _search),
          ],
        ),
      ),
      const Gap(18),
      if (Config.full) ...[
        VisitTabs(
          today: visit.today,
          onChanged: (t) => _visit(area: visit.area, today: t),
        ),
        const Gap(18),
      ],
      Text('Find by treatment', style: T.cardTitle),
      const Gap(12),
      TreatmentCircles(
        selected: _s.treatment,
        onPick: (code) => _run(_with(treatment: code)),
      ),
      const Gap(16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Btn.small(
            'Filters${chips.where((c) => c.$1 != 'q').isEmpty ? '' : ' (${chips.where((c) => c.$1 != 'q').length})'}',
            icon: 'filter',
            onPressed: () => _filters(specialties, treatments, langs),
          ),
          PopupMenuButton<String>(
            tooltip: 'Sort by',
            color: T.surface2,
            onSelected: (v) => _run(_with(sort: v)),
            itemBuilder: (_) => [
              for (final e in _sorts.entries)
                CheckedPopupMenuItem(value: e.key, checked: e.key == _s.sort, child: Text(e.value)),
            ],
            child: IgnorePointer(
              child: Btn.small('Sort: ${_sorts[_s.sort]}', icon: 'down', onPressed: () {}),
            ),
          ),
        ],
      ),
      if (chips.isNotEmpty) ...[
        const Gap(10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final c in chips)
              Semantics(
                button: true,
                label: 'Remove filter ${c.$2}',
                excludeSemantics: true,
                child: ActionChip(
                  onPressed: c.$3,
                  backgroundColor: T.soft,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  label: Text(
                    '${c.$2}  ×',
                    style: const TextStyle(color: T.accent, fontWeight: FontWeight.w600, fontSize: 12.5),
                  ),
                ),
              ),
            LinkText('Clear all', onTap: _clearAll),
          ],
        ),
      ],
      const Gap(18),
      _Results(
        params: _s,
        filtered: _s.q.isNotEmpty || _s.specialty != null || _s.treatment != null || _s.language != null,
        dropLabel: (drop) => switch (drop) {
          'q' => 'without “${_s.q}”',
          'specialty' => 'without the ${specialties[_s.specialty] ?? ''} filter',
          'treatment' => 'without the ${tName[_s.treatment] ?? ''} filter',
          _ => 'without the ${langs[_s.language] ?? ''} filter',
        },
        onRelax: (drop) {
          if (drop == 'q') _q.clear();
          _run(
            _with(
              q: drop == 'q' ? '' : null,
              specialty: drop == 'specialty' ? null : _keep,
              treatment: drop == 'treatment' ? null : _keep,
              language: drop == 'language' ? null : _keep,
            ),
          );
        },
        onClear: _clearAll,
        onPage: (p) => _run(_with(page: p)),
      ),
    ];

    return widget.visitor
        ? Scaffold(
            body: SafeArea(
              child: ListView(padding: const EdgeInsets.fromLTRB(T.pad, 8, T.pad, 32), children: body),
            ),
          )
        : TabPage(children: body);
  }

  Future<void> _filters(Map<String, String> specialties, List<Treatment> treatments, Map<String, String> langs) async {
    final groups = <String, Map<String, String>>{};
    for (final t in treatments) {
      (groups[t.group] ??= {})[t.code] = t.name;
    }
    var sp = _s.specialty, tr = _s.treatment, la = _s.language;
    final apply = await showModalBottomSheet<bool>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16 + MediaQuery.viewInsetsOf(c).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Filters', style: T.cardTitle),
                const Gap(14),
                SelectField<String?>(
                  label: 'Specialty',
                  items: {null: 'Any', ...specialties},
                  value: sp,
                  onChanged: (v) => set(() => sp = v),
                ),
                _TreatmentSelect(groups: groups, value: tr, onChanged: (v) => set(() => tr = v)),
                SelectField<String?>(
                  label: 'Language',
                  items: {null: 'Any', ...langs},
                  value: la,
                  onChanged: (v) => set(() => la = v),
                ),
                Btn('Show results', onPressed: () => Navigator.pop(c, true)),
              ],
            ),
          ),
        ),
      ),
    );
    if (apply == true) _run(_with(specialty: sp, treatment: tr, language: la));
  }
}

const _keep = Object();

class _TreatmentSelect extends StatelessWidget {
  const _TreatmentSelect({required this.groups, required this.value, required this.onChanged});
  final Map<String, Map<String, String>> groups;
  final String? value;
  final ValueChanged<String?> onChanged;
  @override
  Widget build(BuildContext context) {
    final items = <DropdownMenuItem<String?>>[
      const DropdownMenuItem(value: null, child: Text('Any')),
      for (final g in groups.entries) ...[
        DropdownMenuItem(
          enabled: false,
          value: '__${g.key}',
          child: Text(g.key.toUpperCase(), style: T.eyebrow),
        ),
        for (final t in g.value.entries)
          DropdownMenuItem(
            value: t.key,
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(t.value, overflow: TextOverflow.ellipsis),
            ),
          ),
      ],
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FieldLabel('Treatment'),
          DropdownButtonFormField<String?>(
            initialValue: value,
            isExpanded: true,
            dropdownColor: T.surface2,
            menuMaxHeight: 420,
            icon: const FmdIcon('down', size: 18, color: T.muted),
            items: items,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _Suggestions extends StatelessWidget {
  const _Suggestions(this.items, {required this.onPick});
  final List<Suggestion> items;
  final ValueChanged<Suggestion> onPick;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: CardBox(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (final x in items)
            InkWell(
              onTap: () => onPick(x),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: x.label,
                            style: T.body.copyWith(fontWeight: FontWeight.w700),
                            children: [
                              if (x.hint != null)
                                TextSpan(
                                  text: ' · ${x.hint}',
                                  style: T.bodyMuted.copyWith(fontWeight: FontWeight.w400),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(x.kindLabel, style: T.small),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Results extends ConsumerWidget {
  const _Results({
    required this.params,
    required this.filtered,
    required this.dropLabel,
    required this.onRelax,
    required this.onClear,
    required this.onPage,
  });
  final SearchParams params;
  final bool filtered;
  final String Function(String drop) dropLabel;
  final ValueChanged<String> onRelax;
  final VoidCallback onClear;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(searchProvider(params));
    return r.when(
      skipLoadingOnReload: false,
      loading: () => const SkeletonList(count: 4, height: 150),
      error: (e, _) {
        final err = ApiError.from(e);
        return err.status == 429
            ? StateView(icon: 'clock', title: err.message)
            : ErrorView(e, onRetry: () => ref.invalidate(searchProvider(params)));
      },
      data: (r) {
        final corrected = r.correctedQuery == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text.rich(
                  TextSpan(
                    text: 'Showing results for ',
                    style: T.bodyMuted,
                    children: [
                      TextSpan(
                        text: r.correctedQuery,
                        style: const TextStyle(color: T.fg, fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: '. You typed “${params.q}”.'),
                    ],
                  ),
                ),
              );
        if (r.total == 0) {
          return CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ?corrected,
                Text(
                  filtered ? 'No verified dentists match that yet' : 'No verified dentists are listed yet',
                  style: T.h3,
                ),
                const Gap(8),
                for (final x in r.relax)
                  LinkText(
                    '${x.total == 1 ? '1 dentist' : '${x.total} dentists'} ${dropLabel(x.drop)}',
                    onTap: () => onRelax(x.drop),
                  ),
                if (filtered) ...[
                  for (final t in const [
                    'Describe the problem in a few words, like “tooth pain” or “missing tooth”.',
                    'Try a treatment instead of a specialty, or remove a filter.',
                  ])
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('•  $t', style: T.bodyMuted),
                    ),
                  LinkText('See every verified dentist', onTap: onClear),
                ] else
                  Text("FMD is checking dentists' registrations now. Please check back soon.", style: T.bodyMuted),
              ],
            ),
          );
        }
        final interpreted = r.interpretedAs.map((l) => l.isEmpty ? l : l[0].toLowerCase() + l.substring(1)).join(', ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ?corrected,
            Semantics(
              liveRegion: true,
              child: Text(
                '${r.total == 1 ? '1 verified dentist' : '${r.total} verified dentists'}${interpreted.isEmpty ? '' : ' for $interpreted'}',
                style: T.h3.copyWith(fontSize: 17),
              ),
            ),
            if (r.interpretedAs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  "Suggestions are based on what you typed. They aren't a diagnosis; a dentist will advise you.",
                  style: T.small,
                ),
              ),
            const Gap(12),
            for (final (i, d) in r.items.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DentistCard(
                  d,
                  // A tap previews the dentist in a sheet; the sheet opens the full profile.
                  onTap: () => showDentistSheet(
                    context,
                    d,
                    sid: r.searchId,
                    pos: (r.page - 1) * 20 + i + 1,
                    profilePath: Uri(
                      path: '/dentists/${d.publicId}',
                      queryParameters: {'sid': ?r.searchId, 'pos': '${(r.page - 1) * 20 + i + 1}'},
                    ).toString(),
                  ),
                ),
              ),
            if (r.pages > 1)
              Row(
                children: [
                  if (r.page > 1)
                    Btn.small('Previous', onPressed: () => onPage(r.page - 1))
                  else
                    const SizedBox(width: 90),
                  Expanded(
                    child: Text('Page ${r.page} of ${r.pages}', textAlign: TextAlign.center, style: T.small),
                  ),
                  if (r.page < r.pages)
                    Btn.small('Next', onPressed: () => onPage(r.page + 1))
                  else
                    const SizedBox(width: 90),
                ],
              ),
            const Gap(14),
            Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('No dentist can pay to appear higher. ', style: T.small),
                  LinkText('How FMD orders results', onTap: () => context.push('/how')),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A dentist's public photo: a relative API URL, or the demo's `asset:` / `data:` URL.
ImageProvider? publicPhoto(String? url) {
  if (url == null) return null;
  if (url.startsWith('asset:')) return AssetImage(url.substring(6));
  if (url.startsWith('data:')) return MemoryImage(base64Decode(url.substring(url.indexOf(',') + 1)));
  return CachedNetworkImageProvider(Config.absolute(url));
}

class RegVerified extends StatelessWidget {
  const RegVerified(this.council, {super.key});
  final String? council;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Padding(
        padding: EdgeInsets.only(top: 1),
        child: FmdIcon('check', size: 14, color: T.ok),
      ),
      const SizedBox(width: 5),
      Expanded(
        child: Text(
          'Registration verified${council == null ? '' : ' with $council'}',
          style: const TextStyle(color: T.ok, fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

class ChipList extends StatelessWidget {
  const ChipList(this.items, {super.key, this.max});
  final List<String> items;
  final int? max;
  @override
  Widget build(BuildContext context) {
    final shown = max == null ? items : items.take(max!).toList();
    Widget chip(String t, {bool muted = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: T.surface2, borderRadius: BorderRadius.circular(999)),
      child: Text(t, style: TextStyle(fontSize: 12, color: muted ? T.muted : T.fg)),
    );
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final t in shown) chip(t),
        if (items.length > shown.length) chip('+${items.length - shown.length} more', muted: true),
      ],
    );
  }
}
