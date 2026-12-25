// The dentist preview that rises from the bottom when a result card is tapped, as on the website's phone view
// (fmd-website/web, Search.tsx DentistSheet): two thirds of the screen, a grab handle, drag down to close, drag up
// to open the full profile, tap outside to close.
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/config.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/models/providers.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/widgets/profile_kit.dart' show HyButton;
import '../../../core/widgets/ui.dart';
import '../../booking/data/booking_repository.dart' show fmtDay, fmtTime;
import '../data/find_repository.dart';
import 'find_screen.dart' show publicPhoto;

const _rise = Cubic(0.22, 1, 0.36, 1);

/// Opens the preview over [context]'s screen. [profilePath] is where "Full profile" and a pull-up lead.
Future<void> showDentistSheet(
  BuildContext context,
  ProviderCard d, {
  required String profilePath,
  String? sid,
  int? pos,
}) {
  final still = MediaQuery.disableAnimationsOf(context);
  HapticFeedback.lightImpact();
  return showGeneralDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: const Color(0x99000000),
    transitionDuration: still ? Duration.zero : const Duration(milliseconds: 600),
    pageBuilder: (_, _, _) => _DentistSheet(d, profilePath: profilePath, parent: context, sid: sid, pos: pos),
    transitionBuilder: (_, a, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: a, curve: _rise, reverseCurve: Curves.easeInCubic)),
      child: child,
    ),
  );
}

class _DentistSheet extends ConsumerStatefulWidget {
  const _DentistSheet(this.d, {required this.profilePath, required this.parent, this.sid, this.pos});
  final ProviderCard d;
  final String profilePath;
  final BuildContext parent;
  final String? sid;
  final int? pos;
  @override
  ConsumerState<_DentistSheet> createState() => _DentistSheetState();
}

class _DentistSheetState extends ConsumerState<_DentistSheet> {
  double _drag = 0; // negative: pulled up
  bool _dragging = false, _expanded = false, _armed = false;

  /// Opens [path] from the sheet: the page goes on top, then the sheet is dropped without a second animation.
  void _open(String path) {
    final route = ModalRoute.of(context)!;
    final nav = Navigator.of(context, rootNavigator: true);
    widget.parent.push(path);
    nav.removeRoute(route);
  }

  void _expand(bool still) {
    HapticFeedback.mediumImpact();
    setState(() => _expanded = true);
    Future.delayed(still ? Duration.zero : const Duration(milliseconds: 480), () {
      if (mounted) _open(widget.profilePath);
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final d = widget.d;
    final grow = _expanded ? 0.0 : math.max(0.0, -_drag);
    final detail = ref.watch(providerDetailProvider((id: d.publicId, sid: widget.sid, pos: widget.pos)));
    return Align(
      alignment: Alignment.bottomCenter,
      child: Transform.translate(
        offset: Offset(0, math.max(0, _drag)),
        child: AnimatedContainer(
          duration: still || _dragging ? Duration.zero : Duration(milliseconds: _expanded ? 480 : 260),
          curve: Curves.easeOutCubic,
          height: _expanded ? size.height : size.height * 0.67 + grow,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: T.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(_expanded ? 0 : 28)),
            border: const Border(top: BorderSide(color: T.border)),
            boxShadow: const [BoxShadow(color: Color(0xA6000000), blurRadius: 60, offset: Offset(0, -20))],
          ),
          child: Material(
            color: Colors.transparent,
            child: Column(
              children: [
                // The grab handle: down closes, up opens the full profile.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) => setState(() => _dragging = true),
                  onVerticalDragUpdate: (e) {
                    final next = math.max(-size.height * 0.33, _drag + e.delta.dy);
                    final armed = next < -70;
                    if (armed != _armed) HapticFeedback.selectionClick();
                    setState(() {
                      _drag = next;
                      _armed = armed;
                    });
                  },
                  onVerticalDragEnd: (_) {
                    final end = _drag;
                    setState(() {
                      _dragging = false;
                      _armed = false;
                      if (end <= 110) _drag = 0;
                    });
                    if (end > 110) {
                      Navigator.of(context).pop(); // keeps its offset: no jump
                    } else if (end < -70) {
                      _expand(still);
                    }
                  },
                  child: SizedBox(
                    width: double.infinity,
                    height: 40,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 44,
                          height: 6,
                          decoration: BoxDecoration(
                            color: const Color(0x40FFFFFF),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 150),
                          opacity: _drag < -20 ? 1 : 0,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              _armed ? 'Release to open the profile' : 'Pull up for the full profile',
                              style: T.small.copyWith(fontSize: 11),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                    physics: const ClampingScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Hero(d, onClose: () => Navigator.of(context).pop(), onOpen: () => _open(widget.profilePath)),
                        const Gap(14),
                        _Facts(d),
                        const Gap(14),
                        detail.when(
                          loading: () => const _DetailSkeleton(),
                          error: (_, _) => const SizedBox.shrink(),
                          data: (p) => _Detail(p),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + MediaQuery.paddingOf(context).bottom),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: T.border)),
                  ),
                  child: Row(
                    children: [
                      HyButton('Full profile', primary: !Config.full, onTap: () => _open(widget.profilePath)),
                      if (Config.full) ...[
                        const SizedBox(width: 8),
                        HyButton('Book', primary: true, onTap: () => _open('/book/${d.publicId}')),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero(this.d, {required this.onClose, required this.onOpen});
  final ProviderCard d;
  final VoidCallback onClose, onOpen;

  Widget _round(String icon, String label, VoidCallback onTap) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: const BoxDecoration(color: Color(0x8C000000), shape: BoxShape.circle),
        child: Center(child: FmdIcon(icon, size: 18, color: Colors.white)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final photo = publicPhoto(d.photoUrl);
    final exp = d.experienceYears == null ? '' : ' · ${d.experienceYears} yrs experience';
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (photo != null)
              Image(image: photo, fit: BoxFit.cover, alignment: const Alignment(0, -0.55), excludeFromSemantics: true)
            else
              ColoredBox(
                color: T.surface2,
                child: Center(child: Avatar(name: d.name, size: 84)),
              ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xCC000000)],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: Row(
                children: [
                  _round('external', 'Open the full profile', onOpen),
                  const SizedBox(width: 8),
                  _round('x', 'Close preview', onClose),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          rules.drName(d.name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const FmdIcon('verified', size: 20, color: T.accent),
                    ],
                  ),
                  Text(
                    '${d.specialties.isEmpty ? 'Dentist' : d.specialties.join(', ')}$exp',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the search result already carries, so the sheet has content the moment it opens.
class _Facts extends StatelessWidget {
  const _Facts(this.d);
  final ProviderCard d;
  @override
  Widget build(BuildContext context) {
    Widget row(String icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: FmdIcon(icon, size: 16, color: T.muted),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: T.body.copyWith(fontSize: 13.5))),
        ],
      ),
    );
    final where = [d.clinicArea, d.clinicCity].whereType<String>().where((s) => s.isNotEmpty).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Pill('Verified', color: T.ok, icon: 'check'),
        ),
        if (d.clinicName != null) row('pin', '${d.clinicName}${where.isEmpty ? '' : '\n$where'}'),
        if (d.clinicNow != null) row('clock', d.clinicNow!),
        if (Config.full)
          row(
            'cal',
            d.nextDate != null ? 'Next: ${fmtDay(d.nextDate!)}, ${fmtTime(d.nextTime!)}' : 'Clinic will confirm a time',
          ),
        if (d.languages.isNotEmpty) row('chat', d.languages.join(', ')),
      ],
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.p);
  final ProviderDetail p;
  @override
  Widget build(BuildContext context) {
    final things = (p.treatments.isNotEmpty ? p.treatments : p.practiceAreas).take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (p.about != null && p.about!.isNotEmpty)
          Text(
            p.about!,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: T.body.copyWith(fontSize: 13.5, height: 1.5),
          ),
        if (things.isNotEmpty) ...[
          const Gap(14),
          Text('TREATMENTS', style: T.small.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1)),
          const Gap(6),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: T.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                for (final (i, t) in things.indexed)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      border: i == 0 ? null : const Border(top: BorderSide(color: T.border)),
                    ),
                    child: Text(t, style: T.body.copyWith(fontSize: 13)),
                  ),
              ],
            ),
          ),
        ],
        if (p.degrees.isNotEmpty) ...[const Gap(12), Text(p.degrees.map((x) => x.degree).join(', '), style: T.small)],
      ],
    );
  }
}

/// The shape of the details while they load: the sheet opens on the tap, never waiting.
class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();
  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Skeleton(height: 14),
      Gap(8),
      Skeleton(height: 14),
      Gap(8),
      Skeleton(height: 14, width: 220),
      Gap(18),
      Skeleton(height: 96, radius: 12),
    ],
  );
}
