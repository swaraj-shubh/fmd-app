import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/config.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/models/me.dart' show ProfileItem;
import '../../../core/models/providers.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/state.dart';
import '../../../core/widgets/profile_kit.dart';
import '../../../core/widgets/ui.dart';
import '../../booking/data/booking_repository.dart'
    show providerClinicProvider, slotsProvider, visitTypes, weekdayNames;
import '../../booking/ui/schedule_view.dart';
import '../../explore/data/explore_repository.dart';
import '../../explore/ui/clips_view.dart' show openReels;
import '../../explore/ui/explore_widgets.dart';
import '../data/find_repository.dart';
import 'find_screen.dart' show publicPhoto;

/// What patients see, laid out as the website's dentist profile on a phone: cover, photo in its ring, Book / Follow /
/// Save, counts, bio, highlights, then Posts | About | Book | Clinic. Everything comes from GET /providers/{id}.
class PublicProfileScreen extends ConsumerStatefulWidget {
  const PublicProfileScreen(this.id, {super.key, this.searchId, this.position});
  final String id;
  final String? searchId;
  final int? position;
  @override
  ConsumerState<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends ConsumerState<PublicProfileScreen> {
  String _tab = Config.demo ? 'posts' : 'about';

  Widget _back() => Align(
    alignment: Alignment.centerLeft,
    child: InkWell(
      onTap: () => context.canPop() ? context.pop() : context.go('/find'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FmdIcon('back', size: 18, color: T.muted),
              SizedBox(width: 8),
              Text('Find a dentist', style: TextStyle(fontSize: 15, color: T.muted)),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final args = (id: widget.id, sid: widget.searchId, pos: widget.position);
    final r = ref.watch(providerDetailProvider(args));
    return r.when(
      loading: () => Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _back(),
              const Skeleton(height: 128, radius: 0),
              const Padding(
                padding: EdgeInsets.all(T.pad),
                child: Column(children: [Skeleton(height: 28), Gap(12), SkeletonList(count: 3, height: 90)]),
              ),
            ],
          ),
        ),
      ),
      error: (e, _) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _back(),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(T.pad),
                  child: ApiError.from(e).notFound
                      ? const StateView(
                          icon: 'search',
                          title: 'Dentist not found',
                          body: "This profile isn't listed on FMD.",
                        )
                      : ErrorView(e, onRetry: () => ref.invalidate(providerDetailProvider(args))),
                ),
              ),
            ],
          ),
        ),
      ),
      data: (d) => _page(d),
    );
  }

  Widget _page(ProviderDetail d) {
    final id = d.publicId;
    final clinic = ref.watch(providerClinicProvider(id)).value;
    final signedIn = ref.watch(sessionProvider).value != null;
    final creator = Config.demo ? ref.watch(creatorProvider(id)).value : null;
    final saved =
        Config.demo &&
        signedIn &&
        (ref.watch(savedDentistsProvider).value ?? const []).any((x) => x['public_id'] == id);
    final following = creator?['following'] == true;
    final exp = rules.experienceLine(d.experienceYears, d.specialistYears);
    final spec = d.specialties.isEmpty ? 'Dentist' : d.specialties.join(', ');
    final headline = [clinic?.name, clinic?.city].whereType<String>().where((s) => s.isNotEmpty).join(', ');

    final tabs = [
      if (Config.demo) ('posts', 'Posts', 'grid'),
      ('about', 'About', 'info'),
      if (Config.demo) ('book', 'Book', 'cal'),
      ('clinic', 'Clinic', 'building'),
    ];

    return ProfilePage(
      top: _back(),
      tabs: tabs,
      tab: _tab,
      onTab: (t) => setState(() => _tab = t),
      head: ProfileHead(
        name: rules.drName(d.name),
        trust: Trust.verified,
        cover: Config.demo ? AssetImage('data/covers/c${id.hashCode.abs() % 6}.webp') : null,
        photo: _Photo(d),
        badges: Config.demo ? const ProfileTag('Demo') : null,
        role: RolePill(icon: 'stethoscope', label: 'Dentist', detail: spec),
        headline: headline,
        actions: Config.demo
            ? [
                HyButton('Book', icon: 'cal', primary: true, onTap: () => context.push('/book/$id')),
                HyButton(
                  following ? 'Following' : 'Follow',
                  icon: following ? null : 'plus',
                  pressed: following,
                  onTap: () async {
                    if (!requireSignIn(context, ref)) return;
                    await ref.read(exploreRepoProvider).follow(creator?['id'] as String? ?? id);
                  },
                ),
                HyIconButton(
                  saved ? 'bookmarked' : 'bookmark',
                  label: saved ? 'Saved' : 'Save',
                  pressed: saved,
                  onTap: () async {
                    if (!requireSignIn(context, ref)) return;
                    await ref.read(exploreRepoProvider).saveDentist(id);
                  },
                ),
              ]
            : const [],
        stats: [
          if (creator != null)
            Stat(
              creator['posts'] as int,
              creator['posts'] == 1 ? 'post' : 'posts',
              onTap: () => setState(() => _tab = 'posts'),
            ),
          if (d.experienceYears != null) Stat(d.experienceYears!, 'yrs exp.'),
        ],
        bio: _Bio(d, clinic?.name, exp, onClinic: () => setState(() => _tab = 'clinic')),
        highlights: d.treatments.isEmpty
            ? null
            : Highlights(
                items: [
                  for (final t in d.treatments.take(8))
                    HighlightItem(
                      name: t,
                      onTap: () => setState(() => _tab = 'about'),
                      face: Text(
                        _initials(t),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: T.fg),
                      ),
                    ),
                ],
              ),
      ),
      panel: switch (_tab) {
        'posts' => _PostsPanel(id),
        'book' => _BookPanel(id),
        'clinic' => _ClinicPanel(id),
        _ => _AboutPanel(d, onBook: () => setState(() => _tab = Config.demo ? 'book' : 'clinic')),
      },
    );
  }
}

String _initials(String t) {
  final w = t.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  if (w.isEmpty) return '?';
  return w.length == 1 ? w[0][0].toUpperCase() : (w[0][0] + w[1][0]).toUpperCase();
}

class _Photo extends StatelessWidget {
  const _Photo(this.d);
  final ProviderDetail d;
  @override
  Widget build(BuildContext context) {
    final img = publicPhoto(d.photoUrl);
    return img != null
        ? Image(image: img, fit: BoxFit.cover, excludeFromSemantics: true)
        : Container(
            color: T.surface2,
            alignment: Alignment.center,
            child: Text(
              _initials(d.name.replaceFirst(RegExp(r'^dr\.?\s+', caseSensitive: false), '')),
              style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w600, color: T.fg),
            ),
          );
  }
}

class _Bio extends StatelessWidget {
  const _Bio(this.d, this.clinicName, this.exp, {required this.onClinic});
  final ProviderDetail d;
  final String? clinicName, exp;
  final VoidCallback onClinic;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (d.about != null)
        Text(
          d.about!,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, height: 1.6, color: Color(0xFFC4CBDA)),
        ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 16,
        runSpacing: 4,
        children: [
          if (d.languages.isNotEmpty)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const FmdIcon('languages', size: 16, color: T.muted),
                const SizedBox(width: 6),
                Text(d.languages.join(', '), style: const TextStyle(fontSize: 14, color: T.muted)),
              ],
            ),
          if (clinicName != null)
            InkWell(
              onTap: onClinic,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const FmdIcon('building', size: 16, color: T.accent),
                  const SizedBox(width: 6),
                  Text(clinicName!, style: const TextStyle(fontSize: 14, color: T.accent)),
                ],
              ),
            ),
        ],
      ),
    ],
  );
}

// ───────────────────────── Posts ─────────────────────────

class _PostsPanel extends ConsumerStatefulWidget {
  const _PostsPanel(this.id);
  final String id;
  @override
  ConsumerState<_PostsPanel> createState() => _PostsPanelState();
}

class _PostsPanelState extends ConsumerState<_PostsPanel> {
  bool _reels = false;

  @override
  Widget build(BuildContext context) {
    final posts = ref.watch(postsByProvider(widget.id));
    final reels = ref.watch(clipsProvider(widget.id));
    final n = posts.value?.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final (reels, icon, label, count) in [
              (false, 'grid', 'Posts', n),
              (true, 'videos', 'Reels', reels.value?.length ?? 0),
            ])
              Expanded(
                child: Semantics(
                  button: true,
                  selected: _reels == reels,
                  excludeSemantics: true,
                  label: '$label $count',
                  child: InkWell(
                    onTap: () => setState(() => _reels = reels),
                    child: Container(
                      height: 48,
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: _reels == reels ? T.fg : T.border, width: _reels == reels ? 2 : 1),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FmdIcon(icon, size: 16, color: _reels == reels ? T.fg : T.muted),
                          const SizedBox(width: 8),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: _reels == reels ? T.fg : T.muted,
                            ),
                          ),
                          Text(' $count', style: const TextStyle(fontSize: 14, color: T.muted)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TabSwitch(
          index: _reels ? 1 : 0,
          child: _reels
              ? reels.when(
                  loading: () => const SkeletonList(count: 1, height: 160),
                  error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(clipsProvider(widget.id))),
                  data: (list) => list.isEmpty
                      ? const StateView(icon: 'videos', title: 'No reels yet')
                      : ReelTiles(
                          list,
                          onOpen: (i) => openReels(context, by: widget.id, start: i),
                        ),
                )
              : posts.when(
                  loading: () => const SkeletonList(count: 1, height: 160),
                  error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(postsByProvider(widget.id))),
                  data: (list) => list.isEmpty
                      ? const StateView(
                          icon: 'grid',
                          title: 'No posts yet',
                          body: "Posts this dentist shares will show here.",
                        )
                      : PostTiles(list),
                ),
        ),
      ],
    );
  }
}

// ───────────────────────── About ─────────────────────────

String? _years(ProfileItem i) => i.startYear == null
    ? null
    : i.endYear == i.startYear
    ? '${i.startYear}'
    : '${i.startYear} – ${i.endYear ?? 'present'}';

class _AboutPanel extends StatefulWidget {
  const _AboutPanel(this.d, {required this.onBook});
  final ProviderDetail d;
  final VoidCallback onBook;
  @override
  State<_AboutPanel> createState() => _AboutPanelState();
}

class _AboutPanelState extends State<_AboutPanel> {
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (d.about != null)
          HyCard(
            title: 'About',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.about!,
                  maxLines: _more ? null : 3,
                  overflow: _more ? TextOverflow.visible : TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15.5, height: 1.6, color: Color(0xFFC4CBDA)),
                ),
                if (!_more && d.about!.length > 180)
                  TextButton(
                    onPressed: () => setState(() => _more = true),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: EdgeInsets.zero,
                      foregroundColor: const Color(0xFFC4CBDA),
                    ),
                    child: const Text('…see more', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
          ),
        if (d.experience.isNotEmpty)
          HyCard(
            title: 'Experience',
            child: HyEntries([
              for (final x in d.experience)
                HyEntry(
                  icon: 'building',
                  title: x.label,
                  lines: [
                    [x.organisation, x.city].whereType<String>().join(', '),
                    ?_years(x),
                  ].where((s) => s.isNotEmpty).toList(),
                ),
            ]),
          ),
        if (d.degrees.isNotEmpty)
          HyCard(
            title: 'Education',
            child: HyEntries([
              for (final x in d.degrees)
                HyEntry(
                  icon: 'graduation',
                  title: rules.degreeTitle(x.degree, x.specialtyName),
                  lines: [x.institute, '${x.year}'],
                ),
            ]),
          ),
        HyCard(
          title: 'Licenses & certifications',
          child: HyEntries([
            HyEntry(
              icon: 'shield',
              title: 'Dental council registration',
              lines: [
                'Checked by FMD',
                [
                  d.councilName,
                  if (d.registrationNo != null) 'Reg. no. ${d.registrationNo}',
                  if (d.registrationYear != null) 'registered ${d.registrationYear}',
                ].whereType<String>().join(' · '),
                'FMD Dentist ID ${d.publicId}',
              ],
              extra: const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Pill('Registration verified', color: T.ok, icon: 'check'),
              ),
            ),
          ]),
        ),
        if (d.treatments.isNotEmpty)
          HyCard(
            title: 'Skills',
            child: Column(
              children: [
                for (final (i, t) in d.treatments.indexed)
                  Container(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 12, bottom: 12),
                    decoration: BoxDecoration(
                      border: i == 0 ? null : const Border(top: BorderSide(color: T.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            t,
                            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: T.fg),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: widget.onBook,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            shape: const StadiumBorder(),
                            side: const BorderSide(color: T.border),
                            foregroundColor: const Color(0xFFC4CBDA),
                          ),
                          child: Text(
                            Config.demo ? 'Book' : 'Clinic',
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (d.practiceAreas.isNotEmpty) HyCard(title: 'Areas of practice', child: HyChips(d.practiceAreas)),
        if (d.awards.isNotEmpty)
          HyCard(
            title: 'Awards and recognitions',
            child: HyEntries([
              for (final x in d.awards) HyEntry(icon: 'check', title: x.label, lines: [?x.organisation, ?_years(x)]),
            ]),
          ),
        if (d.memberships.isNotEmpty)
          HyCard(
            title: 'Memberships',
            child: HyEntries([
              for (final x in d.memberships)
                HyEntry(icon: 'users', title: x.label, lines: [?x.organisation, ?_years(x)]),
            ]),
          ),
        if (d.languages.isNotEmpty)
          HyCard(
            title: 'Languages',
            child: Column(
              children: [
                for (final (i, l) in d.languages.indexed)
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 12, bottom: 12),
                    decoration: BoxDecoration(
                      border: i == 0 ? null : const Border(top: BorderSide(color: T.border)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l,
                          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: T.fg),
                        ),
                        Text('Consults in $l', style: const TextStyle(fontSize: 14, color: T.muted)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const Text(
          'FMD checks registrations and degrees. Everything else is the dentist’s own description. FMD doesn’t give medical advice.',
          style: TextStyle(fontSize: 12, color: T.muted, height: 1.4),
        ),
      ],
    );
  }
}

// ───────────────────────── Book ─────────────────────────

class _BookPanel extends ConsumerStatefulWidget {
  const _BookPanel(this.id);
  final String id;
  @override
  ConsumerState<_BookPanel> createState() => _BookPanelState();
}

class _BookPanelState extends ConsumerState<_BookPanel> {
  int _day = 0;

  String _dayLabel(String iso) {
    final d = DateTime.parse(iso);
    return '${weekdayNames[d.weekday - 1].substring(0, 3)}, ${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';
  }

  String _time(String hm) {
    final p = hm.split(':');
    final h = int.parse(p[0]);
    return '${h % 12 == 0 ? 12 : h % 12}:${p[1]} ${h < 12 ? 'am' : 'pm'}';
  }

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(slotsProvider(widget.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HyCard(
          title: 'When would you like to come?',
          child: r.when(
            loading: () => const SkeletonList(count: 2, height: 56),
            error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(slotsProvider(widget.id))),
            data: (days) {
              final open = days.where((d) => d.slots.isNotEmpty).toList();
              if (open.isEmpty) {
                return const Text(
                  'No open times in the next few days. Pick a day when you book.',
                  style: TextStyle(fontSize: 14, color: T.muted),
                );
              }
              final day = open[_day.clamp(0, open.length - 1)];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      FmdIcon('cal', size: 14, color: T.muted),
                      SizedBox(width: 6),
                      Text('Live from the clinic’s calendar', style: TextStyle(fontSize: 13, color: T.muted)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 66,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final (i, d) in open.indexed)
                          InkWell(
                            onTap: () => setState(() => _day = i),
                            child: Container(
                              width: 112,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: _day == i ? T.soft : Colors.transparent,
                                border: Border(
                                  bottom: BorderSide(color: _day == i ? T.accent : T.border, width: _day == i ? 2 : 1),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _dayLabel(d.date),
                                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: T.fg),
                                  ),
                                  Text(
                                    '${d.slots.length} times',
                                    style: TextStyle(fontSize: 13, color: _day == i ? T.accent : T.muted),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in day.slots.take(12))
                        OutlinedButton(
                          onPressed: () => context.push('/book/${widget.id}'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(96, 44),
                            backgroundColor: const Color(0x0FFFFFFF),
                            side: BorderSide.none,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            foregroundColor: T.fg,
                          ),
                          child: Text(_time(s), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        HyCard(
          title: 'Choose your visit',
          child: Column(
            children: [
              for (final e in visitTypes.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => context.push('/book/${widget.id}'),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: T.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.value.$1,
                            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: T.fg),
                          ),
                          Text(e.value.$2, style: const TextStyle(fontSize: 13.5, color: T.muted)),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              Row(
                children: [
                  HyButton(
                    'Book an appointment',
                    icon: 'cal',
                    primary: true,
                    onTap: () => context.push('/book/${widget.id}'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Clinic ─────────────────────────

class _ClinicPanel extends ConsumerWidget {
  const _ClinicPanel(this.id);
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(providerClinicProvider(id))
      .when(
        loading: () => const Skeleton(height: 160, radius: 16),
        error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(providerClinicProvider(id))),
        data: (c) => c == null
            ? const StateView(icon: 'pin', title: 'No clinic listed yet')
            : HyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.name ?? 'Clinic',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: T.fg),
                    ),
                    const SizedBox(height: 12),
                    ScheduleView(c),
                  ],
                ),
              ),
      );
}
