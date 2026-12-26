import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/models/json.dart';
import '../../../core/models/me.dart';
import '../../../core/state.dart';
import '../../../core/widgets/ui.dart';
import '../../../shells/gates.dart';
import '../data/explore_repository.dart';
import 'explore_widgets.dart';

const _maxPhotos = 10; // the server's
const _answers = {'invited': 'asked', 'removed': 'left'};

/// Whether to offer New post: dentists, and owners of a clinic (the server says who may publish).
bool mayPost(Me? me) => me != null && (me.isDentist || me.workspaces.any((w) => w.role == 'owner'));

/// Pick photos, then write the caption. Only verified dentists and listed clinics can post.
Future<void> composePost(BuildContext context, WidgetRef ref) async {
  final me = ref.read(sessionProvider).value;
  try {
    final all = await ref.read(exploreRepoProvider).actors();
    if (!context.mounted) return;
    final actors = all.where((a) => a['ok'] == true).toList();
    if (actors.isEmpty) {
      if (requireVerified(context, me, 'post on Explore')) {
        toast(context, '${all.firstOrNull?['why'] ?? "You can't post on FMD yet."}');
      }
      return;
    }
    final photos = await _pick(_maxPhotos);
    if (photos.isEmpty || !context.mounted) return;
    await _open(context, _Composer(actors: actors, photos: photos));
  } catch (e) {
    if (context.mounted) toast(context, ApiError.from(e).message);
  }
}

/// Change your own [post]; a refused one is sent again. True when it was saved.
Future<bool> editPost(BuildContext context, J post) async => await _open(context, _Composer(post: post)) ?? false;

Future<bool?> _open(BuildContext context, Widget composer) => showModalBottomSheet<bool>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => composer,
);

Future<List<_Photo>> _pick(int room) async {
  final picked = await ImagePicker().pickMultiImage(
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 80,
    limit: room > 1 ? room : null,
  );
  return [for (final x in picked.take(room)) _Photo(path: x.path)]; // some phones ignore the limit
}

/// A photo in the composer: on the server ([id], [url]) or new ([path]).
class _Photo {
  _Photo({this.id, this.url, this.path, String alt = ''}) : alt = TextEditingController(text: alt);
  final String? id, url, path;
  final TextEditingController alt;
}

class _Composer extends ConsumerStatefulWidget {
  const _Composer({this.actors = const [], this.photos = const [], this.post});
  final List<J> actors;
  final List<_Photo> photos;
  final J? post;
  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  late final _post = widget.post;
  late final _caption = TextEditingController(text: _post?['text'] as String?);
  late final List<_Photo> _photos = _post == null
      ? [...widget.photos]
      : [
          for (final (i, p) in objs(_post['photos']).indexed)
            _Photo(id: p['id'] as String, url: strs(_post['images'])[i], alt: '${p['alt'] ?? ''}'),
        ];
  final _removed = <_Photo>[];
  late final _invites = objs(_post?['invites']);
  late final _with = TextEditingController(
    text: [
      for (final i in _invites)
        if (const ['invited', 'accepted'].contains(i['status'])) '@${i['handle']}',
    ].join(', '),
  );
  late String? _actor = widget.actors.firstOrNull?['id'] as String?;

  /// Once a post is submitted the server keeps its photos as they are.
  late final bool _submitted = const ['published', 'in_review'].contains(_post?['status']);
  bool _consent = false;
  String? _error;
  Timer? _typing;
  List<J> _flags = const [];

  @override
  void dispose() {
    _typing?.cancel();
    _caption.dispose();
    _with.dispose();
    for (final p in [..._photos, ..._removed]) {
      p.alt.dispose();
    }
    super.dispose();
  }

  /// As you type: what the server would refuse, or have FMD check first.
  void _check(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 500), () async {
      final text = _caption.text.trim();
      final repo = ref.read(exploreRepoProvider);
      try {
        final flags = text.isEmpty ? const <J>[] : await repo.check(text);
        if (mounted && text == _caption.text.trim()) setState(() => _flags = flags);
      } catch (_) {} // only a hint: the server checks again when it is sent
    });
  }

  Future<void> _addPhotos() async {
    try {
      final more = await _pick(_maxPhotos - _photos.length);
      if (mounted) setState(() => _photos.addAll(more));
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  Future<void> _save() async {
    final caption = _caption.text.trim();
    if (_photos.isEmpty) return setState(() => _error = 'Add a photo');
    if (caption.isEmpty) return setState(() => _error = 'Write a caption');
    final names = {
      for (final h in _with.text.toLowerCase().split(RegExp(r'[\s,]+')))
        if (h.replaceAll('@', '').isNotEmpty) h.replaceAll('@', ''),
    };
    if (!_submitted && names.length > 5) return setState(() => _error = 'Invite up to 5 dentists or clinics');
    if (!_submitted && !_consent) return setState(() => _error = 'Confirm that no patient can be identified.');
    setState(() => _error = null);
    try {
      final live = await ref
          .read(exploreRepoProvider)
          .savePost(
            post: _post?['id'] as String?,
            actor: _actor,
            caption: caption,
            photos: [for (final p in _photos) (id: p.id, path: p.path, alt: p.alt.text)],
            collaborators: _submitted ? null : names,
          );
      if (!mounted) return;
      toast(
        context,
        !live
            ? 'Sent to FMD for review. It shows in Explore once approved.'
            : _submitted
            ? 'Changes saved.'
            : 'Your post is live.',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  Widget _photoRow(int i, _Photo p) => Padding(
    key: ObjectKey(p),
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image(
            image: p.path != null ? FileImage(File(p.path!)) : exploreImage(p.url!),
            width: 56,
            height: 56,
            fit: BoxFit.cover,
            semanticLabel: 'Photo ${i + 1}',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: p.alt,
            maxLength: 300,
            style: T.body.copyWith(fontSize: 14),
            decoration: const InputDecoration(counterText: '', hintText: 'Describe this photo'),
          ),
        ),
        if (!_submitted) ...[
          if (i > 0)
            IconButton(
              tooltip: 'Move photo ${i + 1} earlier',
              onPressed: () => setState(() => _photos.insert(i - 1, _photos.removeAt(i))),
              icon: const FmdIcon('up', size: 18, color: T.muted),
            ),
          IconButton(
            tooltip: 'Remove photo ${i + 1}',
            onPressed: () => setState(() => _removed.add(_photos.removeAt(i))),
            icon: const FmdIcon('trash', size: 18, color: T.muted),
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_post == null ? 'New post' : 'Edit post', style: T.cardTitle),
          const Gap(12),
          if (_post?['reason'] != null) Notice("FMD's note: ${_post!['reason']}", color: T.warning),
          if (widget.actors.length > 1)
            SelectField<String>(
              label: 'Post as',
              items: {for (final a in widget.actors) a['id'] as String: a['name'] as String},
              value: _actor,
              onChanged: (v) => setState(() => _actor = v),
            ),
          for (final (i, p) in _photos.indexed) _photoRow(i, p),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('Descriptions are read out to people who can\'t see the photos.', style: T.small),
          ),
          if (!_submitted && _photos.length < _maxPhotos)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: LinkText('Add photos (${_photos.length} of $_maxPhotos)', onTap: _addPhotos),
            ),
          Field(
            label: 'Caption',
            controller: _caption,
            maxLength: 2200,
            maxLines: 6,
            hint: 'Use #tags so people can find it',
            onChanged: _check,
          ),
          for (final f in _flags)
            Notice(
              '${f['level'] == 'block' ? "Can't post" : 'FMD will check this first'}: "${f['match']}". ${f['message']}',
              color: f['level'] == 'block' ? T.error : T.warning,
              icon: 'alert',
            ),
          Text('No prices, offers, contact details, before-and-after photos or patient reviews.', style: T.small),
          const Gap(14),
          if (!_submitted)
            Field(
              label: 'Collaborators',
              optional: true,
              controller: _with,
              hint: '@smile-studio, @dr-vikram-mehta',
              help:
                  'Up to 5 dentists or clinics, by the @name on their posts. If they accept, the post shows on their '
                  'profile too.',
            )
          else if (_invites.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Collaborators: ${[for (final i in _invites) '${i['name']} (${_answers[i['status']] ?? i['status']})'].join(', ')}',
                style: T.small,
              ),
            ),
          if (!_submitted)
            CheckRow(
              value: _consent,
              onChanged: (v) => setState(() => _consent = v),
              label: Text(
                _photos.length == 1
                    ? 'I may share this photo, and no patient can be identified in this post'
                    : 'I may share these photos, and no patient can be identified in this post',
              ),
            ),
          const Gap(8),
          ErrorBox(_error),
          Btn(_submitted ? 'Save' : 'Publish', busyLabel: _submitted ? 'Saving…' : 'Publishing…', onPressed: _save),
        ],
      ),
    ),
  );
}
