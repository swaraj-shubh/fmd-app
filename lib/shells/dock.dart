import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme/tokens.dart';
import '../core/widgets/ui.dart';

class DockTab {
  const DockTab(this.icon, this.label, this.branch);
  final String icon, label;

  /// Index of the StatefulShellRoute branch this tab opens.
  final int branch;
}

/// The floating dock of the phone_prototype draft.
class DockScaffold extends StatelessWidget {
  const DockScaffold({super.key, required this.shell, required this.tabs});
  final StatefulNavigationShell shell;
  final List<DockTab> tabs;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      extendBody: true,
      // No cross-fade: the shell holds a GlobalKey and can't be in the tree twice.
      body: shell,
      // phone_prototype/phone.css .nav-dock: 14 from the sides, 20 up, radius 26, icons only, a soft pill
      // behind the active tab, laid out on five columns whatever the number of tabs.
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(14, 0, 14, bottom > 20 ? bottom : 20),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: T.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: T.border),
            boxShadow: const [
              BoxShadow(color: Color(0x80000000), blurRadius: 30, spreadRadius: -12, offset: Offset(0, 16)),
            ],
          ),
          child: Row(
            children: [
              for (final t in tabs)
                Expanded(
                  child: Semantics(
                    label: t.label,
                    selected: shell.currentIndex == t.branch,
                    button: true,
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        if (t.branch != shell.currentIndex) HapticFeedback.selectionClick();
                        shell.goBranch(t.branch, initialLocation: t.branch == shell.currentIndex);
                      },
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                            decoration: BoxDecoration(
                              color: shell.currentIndex == t.branch ? T.dockSoft : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: FmdIcon(
                              t.icon,
                              size: 21,
                              color: shell.currentIndex == t.branch ? T.dockAccent : T.muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              for (var i = tabs.length; i < 5; i++) const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}
