import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/config.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/models/json.dart';
import '../../../core/models/me.dart';
import '../../../core/state.dart';
import '../../../core/widgets/profile_kit.dart';
import '../../../core/widgets/ui.dart';
import '../../../shells/gates.dart';
import '../../explore/data/explore_repository.dart';
import '../../explore/ui/explore_screen.dart' show MomentViewer, composePost;
import '../../explore/ui/clips_view.dart' show openReels;
import '../../explore/ui/explore_widgets.dart';
import '../../verification/ui/verification_banner.dart';
import '../data/account_repository.dart';

const _ink2 = Color(0xFFC4CBDA);

/// The Me tab, laid out as the website's account profile on a phone: cover, photo in its ring, one primary action,
/// counts, highlights, then Posts | Videos | Saved | About. Settings are behind the gear.
class MeProfileScreen extends ConsumerStatefulWidget {
  const MeProfileScreen({super.key});
  @override
  ConsumerState<MeProfileScreen> createState() => _MeProfileScreenState();
}

/// Little saved stories from a patient's dental year (the website's demo highlights).
const _highlights = [
  (
    'Check-ups',
    'hl-checkups',
    'Six-monthly check-up',
    'Scaling and polish at Demo Dental Studio. All clear, next visit in September. (Demo)',
  ),
  ('Aligners', 'hl-aligners', 'Week 12 of my aligners', 'Tray 12 of 30 and the gap is closing. (Demo)'),
  ('Whitening', 'hl-whitening', 'Whitening day', 'Two shades lighter after one session. (Demo)'),
  ('Implants', 'hl-implants', 'Implant check', 'Healing well, crown fitted next month. (Demo)'),
];

class _MeProfileScreenState extends ConsumerState<MeProfileScreen> {
  String _tab = Config.demo ? 'posts' : 'about';

  ImageProvider? _cover(Me me) {
    final c = me.raw['cover'] as String?;
    if (c == null || !c.startsWith('data:')) return null;
    return MemoryImage(base64Decode(c.substring(c.indexOf(',') + 1)));
  }

  Future<void> _editCover(Me me) async {
    final has = me.raw['cover'] != null;
    final pick = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Cover photo', style: T.cardTitle),
              const Gap(14),
              Btn('Choose a photo', icon: 'camera', onPressed: () => Navigator.pop(c, 'pick')),
              if (has) ...[
                const Gap(10),
                Btn.secondary('Remove cover', icon: 'trash', onPressed: () => Navigator.pop(c, 'remove')),
              ],
            ],
          ),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    try {
      if (pick == 'remove') {
        await ref.read(exploreRepoProvider).setCover(null);
        return;
      }
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 600,
        imageQuality: 60,
      );
      if (f == null) return;
      await ref.read(exploreRepoProvider).setCover('data:image/jpeg;base64,${base64Encode(await f.readAsBytes())}');
    } catch (e) {
      if (mounted) toast(context, ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value;
    if (me == null) return const SizedBox.shrink();
    final dp = me.dentistProfile;
    final kind = me.raw['account_kind'] as String? ?? (dp != null ? 'dentist' : 'patient');
    final clinic = me.workspaces.firstOrNull?.clinicName;
    final canPost = Config.demo && me.canManage;
    final mine = Config.demo ? ref.watch(myPostsProvider('mine')).value : null;
    final savedPosts = Config.demo ? ref.watch(myPostsProvider('saved')).value : null;
    final following = Config.demo ? ref.watch(followingProvider).value : null;
    final savedDentists = Config.demo ? ref.watch(savedDentistsProvider).value : null;

    final tabs = [
      if (Config.demo) ...[('posts', 'Posts', 'grid'), ('reels', 'Videos', 'videos'), ('saved', 'Saved', 'bookmark')],
      ('about', 'About', 'user'),
    ];
    final headline = [
      dp?.specialties.firstOrNull,
      clinic,
      me.city,
    ].whereType<String>().where((s) => s.isNotEmpty).join(', ');

    return ProfilePage(
      tabs: tabs,
      tab: _tab,
      onTab: (t) => setState(() => _tab = t),
      onRefresh: () async {
        await ref.read(sessionProvider.notifier).reload();
        ref
          ..invalidate(myPostsProvider)
          ..invalidate(followingProvider)
          ..invalidate(savedDentistsProvider);
      },
      head: ProfileHead(
        name: me.fullName,
        trust: dp?.verificationStatus == 'verified'
            ? Trust.verified
            : dp?.verificationStatus == 'pending' || dp?.verificationStatus == 'in_review'
            ? Trust.pending
            : null,
        cover: _cover(me),
        coverChild: Config.demo
            ? CoverButton(me.raw['cover'] == null ? 'Add cover photo' : 'Change cover', onTap: () => _editCover(me))
            : null,
        photo: _MePhoto(me),
        role: _Role(kind, dp != null),
        headline: headline,
        actions: [
          if (Config.demo && me.isDentist) ...[
            HyButton(
              'New post',
              icon: 'edit',
              primary: true,
              onTap: () {
                if (requireVerified(context, me, 'post on Explore')) composePost(context);
              },
            ),
            HyButton('Edit profile', icon: 'edit', onTap: () => context.push('/account/edit')),
          ] else
            HyButton('Edit profile', icon: 'edit', primary: true, onTap: () => context.push('/account/edit')),
          HyIconButton('gear', label: 'Settings', onTap: () => context.push('/account/settings')),
        ],
        stats: Config.demo
            ? [
                Stat(
                  mine?.length ?? '–',
                  mine?.length == 1 ? 'post' : 'posts',
                  onTap: () => setState(() => _tab = 'posts'),
                ),
                Stat(following?.length ?? '–', 'following', onTap: () => setState(() => _tab = 'about')),
                Stat(savedPosts?.length ?? '–', 'saved', onTap: () => setState(() => _tab = 'saved')),
                Stat(
                  savedDentists?.length ?? '–',
                  'saved dentists',
                  onTap: () => _showSavedDentists(savedDentists ?? const []),
                ),
              ]
            : const [],
        highlights: Config.demo
            ? Highlights(
                items: [
                  for (final h in _highlights)
                    HighlightItem(
                      name: h.$1,
                      face: Image.asset(
                        'assets/img/${h.$2}.webp',
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                      ),
                      onTap: () => Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute<void>(
                          builder: (_) => MomentViewer({
                            'creator': {'name': h.$1, 'handle': h.$1, 'book': null},
                            'items': [
                              {
                                'image': 'asset:assets/img/${h.$2}.webp',
                                'caption': '${h.$3}\n${h.$4}',
                                'at': DateTime.now().toUtc().toIso8601String(),
                              },
                            ],
                          }),
                        ),
                      ),
                    ),
                ],
              )
            : null,
      ),
      panel: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const VerificationBanner(),
          switch (_tab) {
            'posts' => _grid(
              mine,
              'grid',
              'No posts yet',
              canPost
                  ? 'Share dental tips with patients. Your posts show here and in Explore.'
                  : 'Posts and videos are shared by verified dentists on FMD.',
              canPost ? 'Create your first post' : 'Go to Explore',
              canPost ? () => composePost(context) : () => context.go('/explore'),
            ),
            'reels' => _reels(me.id, canPost),
            'saved' => _grid(
              savedPosts,
              'bookmark',
              'Save posts',
              'Tap the bookmark on a post in Explore to keep it here. Only you can see what you save.',
              'Go to Explore',
              () => context.go('/explore'),
            ),
            _ => _About(me: me, kind: kind, clinic: clinic, following: following),
          },
        ],
      ),
    );
  }

  Widget _reels(String id, bool canPost) {
    final list = ref.watch(clipsProvider(id));
    return list.when(
      loading: () => const SkeletonList(count: 1, height: 160),
      error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(clipsProvider(id))),
      data: (clips) => clips.isEmpty
          ? _empty(
              'videos',
              'No videos yet',
              canPost
                  ? 'Share a short video of dental tips. It shows here and in Explore’s Videos.'
                  : 'Posts and videos are shared by verified dentists on FMD.',
              'Go to Explore',
              () => context.go('/explore'),
            )
          : ReelTiles(
              clips,
              onOpen: (i) => openReels(context, by: id, start: i),
            ),
    );
  }

  Widget _grid(List<J>? posts, String icon, String title, String body, String link, VoidCallback onLink) {
    if (posts == null) return const SkeletonList(count: 1, height: 160);
    if (posts.isEmpty) return _empty(icon, title, body, link, onLink);
    return PostTiles(posts);
  }

  Widget _empty(String icon, String title, String body, String link, VoidCallback onLink) => HyCard(
    child: SizedBox(
      width: double.infinity,
      child: Column(
        children: [
          const SizedBox(height: 16),
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: const Color(0xFF16213D), borderRadius: BorderRadius.circular(20)),
            alignment: Alignment.center,
            child: FmdIcon(icon, size: 28, color: T.accent),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: T.fg),
          ),
          const SizedBox(height: 10),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: T.muted, height: 1.5),
          ),
          const SizedBox(height: 14),
          LinkText(link, onTap: onLink),
          const SizedBox(height: 40),
        ],
      ),
    ),
  );

  void _showSavedDentists(List<J> list) => showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Saved dentists', style: T.cardTitle),
            const Gap(8),
            if (list.isEmpty) Text('Tap the bookmark on a dentist’s profile to keep them here.', style: T.bodyMuted),
            for (final d in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Monogram(d['name'] as String, size: 44),
                title: Text(d['name'] as String, style: T.h3),
                onTap: () {
                  Navigator.pop(c);
                  context.push('/dentists/${d['public_id']}');
                },
              ),
          ],
        ),
      ),
    ),
  );
}

class _MePhoto extends ConsumerWidget {
  const _MePhoto(this.me);
  final Me me;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = me.photoUrl;
    final bytes = url == null ? null : ref.watch(ownPhotoProvider(url)).value;
    if (bytes != null) return Image.memory(bytes, fit: BoxFit.cover, excludeFromSemantics: true);
    final words = me.fullName.replaceFirst(RegExp(r'^Dr\.?\s+'), '').trim().split(RegExp(r'\s+'));
    final initials = words.take(2).map((w) => w.isEmpty ? '' : w[0].toUpperCase()).join();
    return Container(
      color: const Color(0xFF151A28),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w600, color: T.fg),
      ),
    );
  }
}

class _Role extends StatelessWidget {
  const _Role(this.kind, this.dentist);
  final String kind;
  final bool dentist;
  @override
  Widget build(BuildContext context) => switch (kind) {
    'student' => const RolePill(icon: 'graduation', label: 'Dental student'),
    'company' => const RolePill(icon: 'building', label: 'Dental company'),
    _ when dentist => const RolePill(icon: 'stethoscope', label: 'Dentist'),
    _ => const RolePill(icon: 'heart', label: 'Patient', color: Color(0xFFFB7185)),
  };
}

class _About extends StatelessWidget {
  const _About({required this.me, required this.kind, required this.clinic, required this.following});
  final Me me;
  final String kind;
  final String? clinic;
  final List<J>? following;

  String _phone() {
    final p = me.phone;
    return p.startsWith('+91') && p.length == 13 ? '+91 ${p.substring(3, 8)} ${p.substring(8)}' : p;
  }

  Widget _line(String icon, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        FmdIcon(icon, size: 20, color: T.muted),
        const SizedBox(width: 12),
        Expanded(
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontSize: 15, color: _ink2, height: 1.4),
            child: child,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final dp = me.dentistProfile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HyCard(
          title: 'Intro',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (dp?.specialties.firstOrNull != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Center(
                    child: Text(dp!.specialties.first, style: const TextStyle(fontSize: 15, color: T.fg)),
                  ),
                ),
              if (clinic != null)
                _line(
                  'building',
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Works at '),
                        TextSpan(
                          text: clinic,
                          style: const TextStyle(fontWeight: FontWeight.w600, color: T.fg),
                        ),
                      ],
                    ),
                  ),
                ),
              if (dp?.councilName != null)
                _line(
                  'verified',
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Registered with '),
                        TextSpan(
                          text: dp!.councilName,
                          style: const TextStyle(fontWeight: FontWeight.w600, color: T.fg),
                        ),
                      ],
                    ),
                  ),
                ),
              if (me.city != null)
                _line(
                  'pin',
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Lives in '),
                        TextSpan(
                          text: me.city,
                          style: const TextStyle(fontWeight: FontWeight.w600, color: T.fg),
                        ),
                      ],
                    ),
                  ),
                ),
              _line('phone', Text(_phone())),
              if (me.email != null) _line('mail', Text(me.email!)),
              _Role(kind, dp != null),
              const SizedBox(height: 14),
              Material(
                color: const Color(0x14FFFFFF),
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => context.push('/account/edit'),
                  child: const SizedBox(
                    height: 44,
                    child: Center(
                      child: Text(
                        'Edit details',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: T.fg),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (Config.demo) _Following(following),
      ],
    );
  }
}

class _Following extends StatelessWidget {
  const _Following(this.list);
  final List<J>? list;
  @override
  Widget build(BuildContext context) {
    final n = list?.length ?? 0;
    return HyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Following',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: T.fg),
          ),
          Text('$n dentists', style: const TextStyle(fontSize: 15, color: T.muted)),
          const SizedBox(height: 12),
          if (n == 0)
            Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 15, color: T.muted),
                children: [
                  const TextSpan(text: 'Follow dentists from '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: InkWell(
                      onTap: () => context.go('/explore'),
                      child: const Text('Explore', style: TextStyle(fontSize: 15, color: T.accent)),
                    ),
                  ),
                  const TextSpan(text: ' to see them here.'),
                ],
              ),
            )
          else
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: .85,
              children: [
                for (final c in list!.take(9))
                  InkWell(
                    onTap: () => c['book'] == null ? null : context.push('/dentists/${c['book']}'),
                    child: Column(
                      children: [
                        Monogram(c['name'] as String, size: 64),
                        const SizedBox(height: 6),
                        Text(
                          c['name'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: _ink2),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
