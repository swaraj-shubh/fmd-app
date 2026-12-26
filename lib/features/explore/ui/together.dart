import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/models/json.dart';
import '../../../core/widgets/ui.dart';
import '../data/explore_repository.dart';
import 'explore_widgets.dart';

// Posts shared between profiles: reposting, and answering an invite to be on someone's post.

/// Put [post] on your (or your clinic's) profile, or take it off. True when that changed.
Future<bool> showRepost(BuildContext context, J post) async =>
    await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _Repost(post),
    ) ??
    false;

class _Repost extends ConsumerStatefulWidget {
  const _Repost(this.post);
  final J post;
  @override
  ConsumerState<_Repost> createState() => _RepostState();
}

class _RepostState extends ConsumerState<_Repost> {
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _set(J who, bool on) async {
    setState(() => _error = null);
    try {
      await ref
          .read(exploreRepoProvider)
          .repost(widget.post['id'] as String, who['id'] as String, on, on ? _note.text.trim() : '');
      if (!mounted) return;
      toast(context, on ? 'Reposted as ${who['name']}.' : 'Repost removed.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = objs(widget.post['repost_as']);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Repost', style: T.cardTitle),
            const Gap(6),
            Text('It shows on that profile and to its followers, with the name above it.', style: T.bodyMuted),
            const Gap(14),
            if (all.any((a) => a['on'] != true))
              Field(
                label: 'Add a note',
                optional: true,
                controller: _note,
                maxLength: 280,
                maxLines: 3,
                hint: 'Why it\'s worth reading',
                capitalization: TextCapitalization.sentences,
              ),
            ErrorBox(_error),
            for (final a in all)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: a['on'] == true
                    ? Btn.secondary('Undo repost as ${a['name']}', onPressed: () => _set(a, false))
                    : Btn('Repost as ${a['name']}', onPressed: () => _set(a, true)),
              ),
          ],
        ),
      ),
    );
  }
}

/// On the Me tab while someone waits for an answer.
class InvitesCard extends ConsumerWidget {
  const InvitesCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(collabInvitesProvider).value?.length ?? 0;
    if (n == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: CardBox(
        padding: const EdgeInsets.all(14),
        edge: T.accent,
        onTap: () => showModalBottomSheet<void>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => const _Invites(),
        ),
        child: MergeSemantics(
          child: Row(
            children: [
              const FmdIcon('mail', size: 20, color: T.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(n == 1 ? '1 invite to a post' : '$n invites to posts', style: T.h3),
                    const Gap(3),
                    Text('Read it, then accept or decline.', style: T.bodyMuted),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Invites extends ConsumerWidget {
  const _Invites();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invites = ref.watch(collabInvitesProvider).value ?? const <J>[];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Invites', style: T.cardTitle),
          const Gap(6),
          Text(
            'Accepting puts the post on your profile too, with your name on it. Read it first: it then speaks for you as well.',
            style: T.bodyMuted,
          ),
          const Gap(16),
          for (final i in invites)
            _Invite(i, last: invites.length == 1, key: ValueKey('${(i['post'] as J)['id']}-${(i['as'] as J)['id']}')),
        ],
      ),
    );
  }
}

class _Invite extends ConsumerStatefulWidget {
  const _Invite(this.invite, {super.key, required this.last});
  final J invite;
  final bool last;
  @override
  ConsumerState<_Invite> createState() => _InviteState();
}

class _InviteState extends ConsumerState<_Invite> {
  String? _error;

  Future<void> _answer(String answer) async {
    final post = widget.invite['post'] as J;
    setState(() => _error = null);
    try {
      await ref
          .read(exploreRepoProvider)
          .collab(post['id'] as String, (widget.invite['as'] as J)['id'] as String, answer);
      if (!mounted) return;
      toast(
        context,
        answer == 'decline'
            ? 'Invite declined.'
            : post['status'] == null
            ? 'Accepted. The post is on your profile too.'
            : 'Accepted. It goes on your profile once FMD approves it.',
      );
      if (widget.last) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.invite['post'] as J;
    final by = '${widget.invite['by'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${by.isEmpty ? (post['creator'] as J)['name'] : by} invited ${(widget.invite['as'] as J)['name']}',
            style: T.h3,
          ),
          const Gap(10),
          PostCard(post),
          ErrorBox(_error),
          Row(
            children: [
              Expanded(child: Btn('Accept', onPressed: () => _answer('accept'))),
              const SizedBox(width: 10),
              Expanded(child: Btn.secondary('Decline', onPressed: () => _answer('decline'))),
            ],
          ),
        ],
      ),
    );
  }
}
