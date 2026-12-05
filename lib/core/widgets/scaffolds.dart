import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import 'ui.dart';

/// Room left at the bottom of a tab page so content clears the floating dock.
const dockClearance = 124.0;

/// A tab page (inside a dock shell): edge-to-edge scroll, title block on top.
class TabPage extends StatelessWidget {
  const TabPage({super.key, required this.children, this.onRefresh, this.top, this.padding});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final Widget? top;
  final EdgeInsets? padding;
  @override
  Widget build(BuildContext context) {
    final list = ListView(
      padding: padding ?? const EdgeInsets.fromLTRB(T.pad, 12, T.pad, dockClearance),
      children: [?top, ...children],
    );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: onRefresh == null
            ? list
            : RefreshIndicator(onRefresh: onRefresh!, color: T.accent, backgroundColor: T.surface, child: list),
      ),
    );
  }
}

/// A pushed screen: round back button and title; the dock is hidden.
class PushedPage extends StatelessWidget {
  const PushedPage({super.key, required this.title, required this.children, this.bottom, this.actions, this.onBack});
  final String title;
  final List<Widget> children;
  final Widget? bottom;
  final List<Widget>? actions;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Row(
              children: [
                RoundIconButton(
                  'back',
                  label: 'Back',
                  onTap: onBack ?? () => context.canPop() ? context.pop() : context.go('/'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: T.h3.copyWith(fontSize: 17), overflow: TextOverflow.ellipsis),
                  ),
                ),
                ...?actions,
              ],
            ),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(T.pad, 10, T.pad, 24), children: children),
          ),
          if (bottom != null)
            Container(
              padding: const EdgeInsets.fromLTRB(T.pad, 10, T.pad, 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: T.border)),
              ),
              child: bottom,
            ),
        ],
      ),
    ),
  );
}

/// Screen title + subtitle block.
class Heading extends StatelessWidget {
  const Heading(this.title, {super.key, this.sub, this.eyebrow});
  final String title;
  final String? sub, eyebrow;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Eyebrow(eyebrow!)),
        Semantics(header: true, child: Text(title, style: T.title)),
        if (sub != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(sub!, style: T.bodyMuted.copyWith(fontSize: 14)),
          ),
      ],
    ),
  );
}
