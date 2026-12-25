import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/models/verification.dart';
import '../../../core/widgets/ui.dart';
import '../data/verification_repository.dart';

const maxUploadBytes = 10 * 1024 * 1024;

/// Variance of the Laplacian on a small grey copy: low = few sharp edges = probably blurry.
double sharpness(Uint8List bytes) {
  final src = img.decodeImage(bytes);
  if (src == null) return double.infinity;
  final g = img.grayscale(img.copyResize(src, width: 480));
  var sum = 0.0, sumSq = 0.0, n = 0;
  for (var y = 1; y < g.height - 1; y++) {
    for (var x = 1; x < g.width - 1; x++) {
      final l =
          4 * g.getPixel(x, y).r -
          g.getPixel(x - 1, y).r -
          g.getPixel(x + 1, y).r -
          g.getPixel(x, y - 1).r -
          g.getPixel(x, y + 1).r;
      sum += l;
      sumSq += l * l;
      n++;
    }
  }
  final mean = sum / n;
  return sumSq / n - mean * mean;
}

/// ponytail: one fixed threshold for every camera; tune on real certificate photos (a printed
/// certificate held steady scores well above it, a shaken one well below).
const blurThreshold = 60.0;

/// Upload slot: tick or arrow, label, file name once added, "Upload photo or PDF" / "Replace".
class UploadSlot extends ConsumerStatefulWidget {
  const UploadSlot({
    super.key,
    required this.kind,
    required this.label,
    this.hint,
    this.qualificationId,
    this.idType,
    required this.doc,
    required this.enabled,
  });
  final String kind, label;
  final String? hint, qualificationId, idType;
  final VDocument? doc;
  final bool enabled;
  @override
  ConsumerState<UploadSlot> createState() => _UploadSlotState();
}

class _UploadSlotState extends ConsumerState<UploadSlot> {
  bool _busy = false, _blurry = false;
  String? _error;
  ({String path, String name})? _pending;

  Future<void> _choose() async {
    final pick = await showModalBottomSheet<String>(
      useRootNavigator: true,
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Upload', style: T.cardTitle),
              const Gap(14),
              Btn('Take a photo', icon: 'camera', onPressed: () => Navigator.pop(c, 'camera')),
              const Gap(10),
              Btn.secondary('Choose a photo or PDF', icon: 'file', onPressed: () => Navigator.pop(c, 'file')),
            ],
          ),
        ),
      ),
    );
    if (pick == null) return;
    String? path, name;
    if (pick == 'camera') {
      final f = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 3000,
        maxHeight: 3000,
        imageQuality: 90,
      );
      path = f?.path;
      name = f?.name;
    } else {
      final r = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic'],
      );
      path = r?.path;
      name = r?.name;
    }
    if (path == null || name == null) return;
    final file = File(path);
    if (await file.length() > maxUploadBytes) {
      return setState(() => _error = 'That file is over 10 MB. Try a photo instead of a scan, or a smaller PDF.');
    }
    setState(() {
      _error = null;
      _blurry = false;
    });
    if (!name.toLowerCase().endsWith('.pdf')) {
      final score = await compute(sharpness, await file.readAsBytes());
      if (score < blurThreshold) {
        return setState(() {
          _pending = (path: path!, name: name!);
          _blurry = true;
        });
      }
    }
    await _upload(path, name);
  }

  Future<void> _upload(String path, String name) async {
    setState(() {
      _busy = true;
      _blurry = false;
      _error = null;
    });
    try {
      await ref
          .read(verificationProvider.notifier)
          .upload(
            kind: widget.kind,
            path: path,
            filename: name,
            qualificationId: widget.qualificationId,
            idType: widget.idType,
          );
      if (mounted) toast(context, 'Uploaded');
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.doc;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(T.radiusSm),
              border: Border.all(color: d != null ? T.tint(T.ok) : T.border, width: 1.5),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: d != null ? T.tint(T.ok) : T.surface2, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: FmdIcon(d != null ? 'check' : 'upload', size: 16, color: d != null ? T.ok : T.muted),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.label, style: T.body.copyWith(fontWeight: FontWeight.w600)),
                      if (d != null)
                        Text(
                          d.filename,
                          style: T.small.copyWith(color: T.accent),
                          overflow: TextOverflow.ellipsis,
                        )
                      else if (widget.hint != null)
                        Text(widget.hint!, style: T.small),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (widget.enabled)
                  Btn.small(
                    _busy ? 'Uploading…' : (d != null ? 'Replace' : 'Upload photo or PDF'),
                    onPressed: _busy ? null : _choose,
                  ),
              ],
            ),
          ),
          if (_blurry && _pending != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Notice(
                'This photo looks blurry, so our team may not be able to read it. Retake it in good light, holding the '
                'phone steady over the document.',
                color: T.warning,
                icon: 'alert',
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      Btn.small('Retake', onPressed: _choose),
                      Btn.small(
                        'Upload anyway',
                        kind: BtnKind.primary,
                        onPressed: () => _upload(_pending!.path, _pending!.name),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: ErrorBox(_error)),
        ],
      ),
    );
  }
}
