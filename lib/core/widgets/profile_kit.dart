import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import 'icons.dart';
import 'ui.dart' show TabSwitch;

// The website's profile layout (fmd-website/web/src/components/main/ProfileHybrid.tsx), for phones: a cover, the
// photo in a ring that says how far FMD's checks have got, one primary action, counts, a short bio, highlights, a
// pinned tab bar. Sizes are the website's.

const _ink2 = Color(0xFFC4CBDA);
const _accentButton = Color(0xFF476DC7); // the accent at 78% over black
const _lightBlue = Color(0xFF8FB0FF);
const _verifiedGreen = Color(0xFF059669);
const _pendingAmber = Color(0xFFFCD34D);

enum Trust { verified, pending }

/// The site's wide picture, or its quiet default (a soft glow).
class ProfileCover extends StatelessWidget {
  const ProfileCover({super.key, this.image, this.child});
  final ImageProvider? image;
  final Widget? child;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 128,
    width: double.infinity,
    child: Stack(
      fit: StackFit.expand,
      children: [
        image != null
            ? Image(image: image!, fit: BoxFit.cover, excludeFromSemantics: true)
            : const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-0.7, -1),
                    radius: 1.3,
                    colors: [Color(0x3838BDF8), Color(0x0038BDF8)],
                  ),
                ),
              ),
        ?child,
      ],
    ),
  );
}

/// A cover button on the picture ("Add cover photo").
class CoverButton extends StatelessWidget {
  const CoverButton(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Positioned(
    right: 12,
    bottom: 12,
    child: Material(
      color: const Color(0x8C000000),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const FmdIcon('camera', size: 16, color: Colors.white),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The whole head: cover, photo ring, name, role, headline, actions, counts, bio, highlights.
class ProfileHead extends StatelessWidget {
  const ProfileHead({
    super.key,
    required this.name,
    required this.photo,
    this.trust,
    this.cover,
    this.coverChild,
    this.badges,
    this.role,
    this.headline,
    this.actions = const [],
    this.stats = const [],
    this.bio,
    this.highlights,
  });
  final String name;

  /// The photo, 112 px.
  final Widget photo;
  final Trust? trust;
  final ImageProvider? cover;
  final Widget? coverChild;
  final Widget? badges, role, bio, highlights;
  final String? headline;
  final List<Widget> actions, stats;

  @override
  Widget build(BuildContext context) {
    final ring = switch (trust) {
      Trust.verified => T.accent,
      Trust.pending => _pendingAmber,
      null => const Color(0x26FFFFFF),
    };
    return ColoredBox(
      color: T.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                children: [
                  ProfileCover(image: cover, child: coverChild),
                  const SizedBox(height: 68 + 16),
                ],
              ),
              Positioned(
                left: 16,
                top: 128 - 56,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: ring),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: T.surface),
                        child: ClipOval(child: SizedBox(width: 112, height: 112, child: photo)),
                      ),
                    ),
                    if (trust != null)
                      Positioned(
                        bottom: -8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(
                            color: trust == Trust.verified ? _verifiedGreen : _pendingAmber,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: T.surface, width: 2),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FmdIcon(
                                trust == Trust.verified ? 'verified' : 'clock',
                                size: 14,
                                color: trust == Trust.verified ? Colors.white : const Color(0xFF2A1A00),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                trust == Trust.verified ? 'Verified' : 'In review',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: trust == Trust.verified ? Colors.white : const Color(0xFF2A1A00),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        name,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                          letterSpacing: -.28,
                          color: T.fg,
                        ),
                      ),
                    ),
                    ?badges,
                  ],
                ),
                if (role != null) ...[const SizedBox(height: 6), role!],
                if (headline != null && headline!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(headline!, style: const TextStyle(fontSize: 15, color: _ink2, height: 1.4)),
                ],
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      for (final (i, a) in actions.indexed) ...[if (i > 0) const SizedBox(width: 8), a],
                    ],
                  ),
                ],
                if (stats.isNotEmpty) ...[const SizedBox(height: 4), Wrap(spacing: 24, children: stats)],
                if (bio != null) ...[const SizedBox(height: 8), bio!],
                if (highlights != null) ...[const SizedBox(height: 20), highlights!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Demo" and other small tags beside the name.
class ProfileTag extends StatelessWidget {
  const ProfileTag(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(99)),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: T.muted),
    ),
  );
}

/// A role in a tinted pill, and a detail after it (a specialty).
class RolePill extends StatelessWidget {
  const RolePill({super.key, required this.icon, required this.label, this.detail, this.color});
  final String icon, label;
  final String? detail;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final base = color ?? T.accent;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: base.withValues(alpha: .15),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: base.withValues(alpha: .4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FmdIcon(icon, size: 16, color: color ?? _lightBlue),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: color ?? _lightBlue),
              ),
            ],
          ),
        ),
        if (detail != null && detail!.isNotEmpty)
          Text(
            detail!,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: _ink2),
          ),
      ],
    );
  }
}

/// The primary action: the accent at 78%, white text.
class HyButton extends StatelessWidget {
  const HyButton(this.label, {super.key, this.icon, required this.onTap, this.primary = false, this.pressed});
  final String label;
  final String? icon;
  final VoidCallback? onTap;
  final bool primary;
  final bool? pressed;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: true,
      toggled: pressed,
      excludeSemantics: true,
      label: label,
      child: Material(
        color: primary ? _accentButton : const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  FmdIcon(icon!, size: 18, color: primary ? Colors.white : T.fg),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: primary ? Colors.white : T.fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The square icon button beside the actions (save, settings).
class HyIconButton extends StatelessWidget {
  const HyIconButton(this.icon, {super.key, required this.label, required this.onTap, this.pressed});
  final String icon, label;
  final VoidCallback onTap;
  final bool? pressed;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    toggled: pressed,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: const Color(0x14FFFFFF),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(width: 44, height: 44, child: Center(child: FmdIcon(icon, size: 20))),
      ),
    ),
  );
}

/// A count: the number, then what it counts.
class Stat extends StatelessWidget {
  const Stat(this.n, this.label, {super.key, this.onTap});
  final Object n;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final body = Text.rich(
      TextSpan(
        style: const TextStyle(fontSize: 15, color: T.muted),
        children: [
          TextSpan(
            text: '$n',
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: T.fg,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          TextSpan(text: ' $label'),
        ],
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: onTap == null
          ? Align(widthFactor: 1, alignment: Alignment.centerLeft, child: body)
          : InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Align(widthFactor: 1, child: body),
            ),
    );
  }
}

/// A row of round highlights.
class Highlights extends StatelessWidget {
  const Highlights({super.key, required this.items});
  final List<HighlightItem> items;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 100,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 16),
      itemBuilder: (_, i) {
        final h = items[i];
        return Semantics(
          button: true,
          label: h.name,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: h.onTap,
            child: SizedBox(
              width: 76,
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: h.seen ? Colors.transparent : T.accent),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(shape: BoxShape.circle, color: T.surface),
                      child: ClipOval(
                        child: Container(
                          width: 64,
                          height: 64,
                          color: T.surface2,
                          alignment: Alignment.center,
                          child: h.face,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    h.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: _ink2),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class HighlightItem {
  const HighlightItem({required this.name, required this.face, required this.onTap, this.seen = false});
  final String name;
  final Widget face;
  final VoidCallback onTap;
  final bool seen;
}

/// A profile page: the head scrolls away, the tab bar stays, the tab's panel follows.
class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    required this.head,
    required this.tabs,
    required this.tab,
    required this.onTab,
    required this.panel,
    this.top,
    this.onRefresh,
    this.bottomPad = 110,
  });
  final Widget head;
  final Widget? top;
  final List<(String id, String label, String icon)> tabs;
  final String tab;
  final ValueChanged<String> onTab;

  /// The tab's content, with its own padding.
  final Widget panel;
  final Future<void> Function()? onRefresh;
  final double bottomPad;

  @override
  Widget build(BuildContext context) {
    final scroll = CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: head),
        if (tabs.length > 1) SliverPersistentHeader(pinned: true, delegate: _TabsDelegate(tabs, tab, onTab)),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, bottomPad),
          sliver: SliverToBoxAdapter(
            child: TabSwitch(index: tabs.indexWhere((t) => t.$1 == tab), child: panel),
          ),
        ),
      ],
    );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ?top,
            Expanded(
              child: onRefresh == null
                  ? scroll
                  : RefreshIndicator(onRefresh: onRefresh!, color: T.accent, backgroundColor: T.surface, child: scroll),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabsDelegate extends SliverPersistentHeaderDelegate {
  _TabsDelegate(this.tabs, this.tab, this.onTab);
  final List<(String, String, String)> tabs;
  final String tab;
  final ValueChanged<String> onTab;

  @override
  double get minExtent => 56;
  @override
  double get maxExtent => 56;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final still = MediaQuery.disableAnimationsOf(context);
    final dur = still ? Duration.zero : const Duration(milliseconds: 280);
    final n = tabs.length;
    final sel = tabs.indexWhere((t) => t.$1 == tab);
    return Container(
      decoration: const BoxDecoration(
        color: T.bg,
        border: Border(bottom: BorderSide(color: T.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Stack(
        children: [
          Row(
            children: [
              for (final (id, label, icon) in tabs)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: tab == id,
                    label: label,
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        if (id != tab) HapticFeedback.selectionClick();
                        onTab(id);
                      },
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AnimatedScale(
                            scale: tab == id ? 1.12 : 1,
                            duration: dur,
                            curve: fmdEase,
                            child: TweenAnimationBuilder<Color?>(
                              tween: ColorTween(end: tab == id ? T.accent : T.muted),
                              duration: dur,
                              builder: (_, c, _) => FmdIcon(icon, size: 20, color: c ?? T.muted),
                            ),
                          ),
                          const SizedBox(height: 4),
                          AnimatedDefaultTextStyle(
                            duration: dur,
                            style: TextStyle(
                              fontFamily: T.font,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              height: 1.1,
                              color: tab == id ? T.fg : T.muted,
                            ),
                            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          // One underline that slides from tab to tab.
          Positioned.fill(
            child: AnimatedAlign(
              duration: dur,
              curve: fmdEase,
              alignment: Alignment(n < 2 || sel < 0 ? 0 : -1 + 2 * sel / (n - 1), 1),
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Container(
                    height: 3,
                    decoration: const BoxDecoration(
                      color: T.accent,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(99)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_TabsDelegate old) => old.tab != tab || old.tabs != tabs;
}

// ───────────────────────── panel pieces ─────────────────────────

/// The website's card: 16 px corners, a line, 20 px inside.
class HyCard extends StatelessWidget {
  const HyCard({super.key, required this.child, this.title, this.bottom = 16});
  final Widget child;
  final String? title;
  final double bottom;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: EdgeInsets.only(bottom: bottom),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: T.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: T.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Semantics(
            header: true,
            child: Text(
              title!,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: T.fg),
            ),
          ),
          const SizedBox(height: 16),
        ],
        child,
      ],
    ),
  );
}

/// One entry: a square tile, a title, lines under it.
class HyEntry extends StatelessWidget {
  const HyEntry({
    super.key,
    required this.icon,
    required this.title,
    this.lines = const [],
    this.extra,
    this.first = false,
  });
  final String icon, title;
  final List<String> lines;
  final Widget? extra;
  final bool first;
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.only(top: first ? 0 : 16),
    margin: EdgeInsets.only(top: first ? 0 : 16),
    decoration: BoxDecoration(
      border: first ? null : const Border(top: BorderSide(color: T.border)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: const Color(0x12FFFFFF), borderRadius: BorderRadius.circular(8)),
          alignment: Alignment.center,
          child: FmdIcon(icon, size: 24, color: _ink2),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: T.fg, height: 1.3),
              ),
              for (final (i, l) in lines.indexed)
                Text(
                  l,
                  style: TextStyle(fontSize: i == 0 ? 14.5 : 14, color: i == 0 ? _ink2 : T.muted, height: 1.4),
                ),
              ?extra,
            ],
          ),
        ),
      ],
    ),
  );
}

/// A list of entries separated by lines.
class HyEntries extends StatelessWidget {
  const HyEntries(this.entries, {super.key});
  final List<HyEntry> entries;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (i, e) in entries.indexed)
        i == 0 ? HyEntry(icon: e.icon, title: e.title, lines: e.lines, extra: e.extra, first: true) : e,
    ],
  );
}

/// A labelled row: icon, what it is, then the value.
class HyRow extends StatelessWidget {
  const HyRow({super.key, required this.icon, required this.label, required this.child});
  final String icon, label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: FmdIcon(icon, size: 20, color: T.muted),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 13.5, color: T.muted)),
              DefaultTextStyle.merge(
                style: const TextStyle(fontSize: 15, color: T.fg, height: 1.4),
                child: child,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Soft chips on a tinted tile.
class HyChips extends StatelessWidget {
  const HyChips(this.items, {super.key});
  final List<String> items;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final x in items)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: const Color(0x0FFFFFFF), borderRadius: BorderRadius.circular(8)),
          child: Text(x, style: const TextStyle(fontSize: 14, color: T.fg)),
        ),
    ],
  );
}
