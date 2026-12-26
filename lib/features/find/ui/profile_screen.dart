import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/config.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/api/demo/demo_backend.dart' show UnionBackend;
import '../../../core/models/me.dart' show ProfileItem;
import '../../../core/models/providers.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/state.dart';
import '../../../core/widgets/profile_kit.dart';
import '../../../core/widgets/ui.dart';
import '../../booking/data/booking_repository.dart'
    show providerClinicProvider, publicClinicProvider, slotsProvider, venuesProvider;
import '../../booking/ui/schedule_view.dart';
import '../../booking/ui/slot_picker.dart';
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
  String _tab = Config.full ? 'posts' : 'about';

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
    final demoClinic = Config.full ? ref.watch(providerClinicProvider(id)).value : null;
    final clinicName = demoClinic?.name ?? d.clinics.firstOrNull?.name;
    final clinicCity = demoClinic?.city ?? d.clinics.firstOrNull?.city;
    final signedIn = ref.watch(sessionProvider).value != null;
    final creator = Config.full ? ref.watch(creatorProvider(id)).value : null;
    final saved =
        Config.full &&
        signedIn &&
        (ref.watch(savedDentistsProvider).value ?? const []).any((x) => x['public_id'] == id);
    final following = creator?['following'] == true;
    final exp = rules.experienceLine(d.experienceYears, d.specialistYears);
    final spec = d.specialties.isEmpty ? null : d.specialties.join(', '); // the pill already says Dentist
    final headline = [clinicName, clinicCity].whereType<String>().where((s) => s.isNotEmpty).join(', ');

    final tabs = [
      if (Config.full) ('posts', 'Posts', 'grid'),
      ('about', 'About', 'info'),
      if (Config.full) ('book', 'Book', 'cal'),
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
        cover: Config.full ? AssetImage('data/covers/c${id.hashCode.abs() % 6}.webp') : null,
        photo: _Photo(d),
        badges: Config.demo || UnionBackend.isSample(id) ? const ProfileTag('Demo') : null,
        role: RolePill(icon: 'stethoscope', label: 'Dentist', detail: spec),
        headline: headline,
        actions: Config.full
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
        bio: _Bio(d, clinicName, exp, onClinic: () => setState(() => _tab = 'clinic')),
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
        'clinic' => Config.full ? _VenuesPanel(id) : _ClinicPanel(d.clinics),
        _ => _AboutPanel(d, onBook: () => setState(() => _tab = Config.full ? 'book' : 'clinic')),
      },
    );
  }
}

String _initials(String t) {
  final w = t.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((x) => x.isNotEmpty).toList();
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
    final n = posts.value?.where((p) => p['reposted_by'] == null).length ?? 0; // reposts show, but aren't counted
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
                            Config.full ? 'Book' : 'Clinic',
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
  @override
  Widget build(BuildContext context) {
    final r = ref.watch(slotsProvider(widget.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HyCard(
          title: 'Choose a clinic and time',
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
              return SlotPicker(
                days: open,
                onPick: (date, v, time) => context.push('/book/${widget.id}?clinic=${v.id}&date=$date&time=$time'),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              HyButton(
                'Book an appointment',
                icon: 'cal',
                primary: true,
                onTap: () => context.push('/book/${widget.id}'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Clinic ─────────────────────────

/// The dentist's listed clinics, each with its address and hours.
class _ClinicPanel extends ConsumerWidget {
  const _ClinicPanel(this.clinics);
  final List<ClinicLink> clinics;
  @override
  Widget build(BuildContext context, WidgetRef ref) => clinics.isEmpty
      ? const StateView(icon: 'pin', title: 'No clinic listed yet')
      : Column(
          children: [
            for (final l in clinics)
              HyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.name,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: T.fg),
                    ),
                    const SizedBox(height: 12),
                    ref
                        .watch(publicClinicProvider(l.id))
                        .when(
                          loading: () => const Skeleton(height: 160, radius: 16),
                          error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(publicClinicProvider(l.id))),
                          data: ScheduleView.new,
                        ),
                  ],
                ),
              ),
          ],
        );
}

/// Every clinic this dentist sees patients at, with the days and hours at each (demo).
class _VenuesPanel extends ConsumerWidget {
  const _VenuesPanel(this.id);
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(venuesProvider(id))
      .when(
        loading: () => const Skeleton(height: 160, radius: 16),
        error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(venuesProvider(id))),
        data: (venues) => venues.isEmpty
            ? const StateView(icon: 'pin', title: 'No clinic listed yet')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (venues.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text('Sees patients at ${venues.length} clinics', style: T.small),
                    ),
                  for (final v in venues)
                    HyCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            v.name,
                            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: T.fg),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: FmdIcon('pin', size: 14, color: T.muted),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  [v.address, v.area, v.city].where((e) => e.isNotEmpty).join(', '),
                                  style: const TextStyle(fontSize: 14, color: T.muted),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: FmdIcon('clock', size: 14, color: T.muted),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(v.timing, style: const TextStyle(fontSize: 14, color: T.fg)),
                              ),
                            ],
                          ),
                          if (v.fee != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              'Consultation from ₹${v.fee} · pay at the clinic',
                              style: const TextStyle(fontSize: 13, color: T.muted),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
      );
}
