import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme/tokens.dart';
import '../core/models/me.dart';
import '../core/widgets/ui.dart';

class DockTab {
  const DockTab(this.icon, this.label, this.branch);
  final String icon, label;

  /// Index of the StatefulShellRoute branch this tab opens.
  final int branch;
}

/// The floating dock of the phone_prototype draft.
class DockScaffold extends StatefulWidget {
  const DockScaffold({super.key, required this.shell, required this.tabs});
  final StatefulNavigationShell shell;
  final List<DockTab> tabs;

  @override
  State<DockScaffold> createState() => _DockScaffoldState();
}

class _DockScaffoldState extends State<DockScaffold> {
  DateTime? _lastBack;

  /// The system back button: from another tab, go to Home first; on Home, press back twice to exit.
  void _back() {
    final home = widget.tabs.first.branch;
    if (widget.shell.currentIndex != home) {
      widget.shell.goBranch(home);
      return;
    }
    final now = DateTime.now();
    if (_lastBack != null && now.difference(_lastBack!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBack = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFF4F6FB),
          duration: const Duration(seconds: 2),
          margin: const EdgeInsets.fromLTRB(60, 0, 60, 112),
          shape: const StadiumBorder(),
          content: Text(
            'Press back again to exit',
            textAlign: TextAlign.center,
            style: T.body.copyWith(color: T.bg, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell, tabs = widget.tabs;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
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
            child: GestureDetector(
              // Swipe the dock to move one tab along, as the pages slide.
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v.abs() < 250) return;
                final i = tabs.indexWhere((t) => t.branch == shell.currentIndex);
                final next = i + (v < 0 ? 1 : -1);
                if (next < 0 || next >= tabs.length) return;
                HapticFeedback.selectionClick();
                shell.goBranch(tabs[next].branch);
              },
              child: LayoutBuilder(
                builder: (context, c) {
                  final col = c.maxWidth / tabs.length;
                  final at = tabs.indexWhere((t) => t.branch == shell.currentIndex);
                  return Stack(
                    children: [
                      // One pill that glides to the active tab.
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 420),
                        curve: const Cubic(0.22, 1, 0.36, 1),
                        left: (at < 0 ? 0 : at) * col + (col - 64) / 2,
                        top: 0,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: at < 0 ? 0 : 1,
                          child: Container(
                            width: 64,
                            height: 56,
                            decoration: BoxDecoration(color: T.dockSoft, borderRadius: BorderRadius.circular(18)),
                          ),
                        ),
                      ),
                      Row(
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
                                    height: 56,
                                    child: Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AnimatedScale(
                                            duration: const Duration(milliseconds: 320),
                                            curve: Curves.easeOutBack,
                                            scale: shell.currentIndex == t.branch ? 1.14 : 1,
                                            child: FmdIcon(
                                              t.icon,
                                              size: 21,
                                              color: shell.currentIndex == t.branch ? T.dockAccent : T.muted,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          AnimatedDefaultTextStyle(
                                            duration: const Duration(milliseconds: 240),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              height: 1.1,
                                              fontWeight: shell.currentIndex == t.branch
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: shell.currentIndex == t.branch ? T.dockAccent : T.muted,
                                            ),
                                            child: Text(t.label, maxLines: 1),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bottom bar for each kind of account (branch numbers are the shell's, in router.dart). FMD AI is always the
/// middle tab. Patients: Home, Find, FMD AI, Explore, Me. Everyone else (dentists, clinic staff, students,
/// companies) has no Find tab (it's a card on Home): Home, Explore, FMD AI, Jobs, Me. Clinic desk work lives in FMD
/// Clinic OS and study in FMD Scholar. Live build (no Explore, Jobs or FMD AI yet): Home, Find, a dentist's Profile
/// and Verify, Me.
List<DockTab> dockTabsFor(Me? me, {required bool demo}) {
  const home = DockTab('home', 'Home', 0), find = DockTab('search', 'Find', 1), you = DockTab('user', 'Me', 4);
  const explore = DockTab('compass', 'Explore', 7),
      ai = DockTab('spark', 'FMD AI', 8),
      jobs = DockTab('brief', 'Jobs', 9);
  if (!demo) {
    return [
      home,
      find,
      if (me?.isDentist ?? false) ...const [DockTab('tooth', 'Profile', 2), DockTab('shield', 'Verify', 3)],
      you,
    ];
  }
  if (me == null || !(me.isDentist || me.hasClinic || me.isStudent || me.isCompany)) {
    return [home, find, ai, explore, you];
  }
  return [home, explore, ai, jobs, you];
}
