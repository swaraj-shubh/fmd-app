// The chat menu: new chat, search, FMD AI's tools, your saved chats, you (the website's sidebar, as a phone drawer).
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/models/json.dart';
import '../../core/state.dart';
import '../../core/widgets/ui.dart';
import 'assistant_repository.dart';

/// The tools, in the website's order: where they live and what they're called.
const assistantTools = [
  ('/assistant/tools/budget', 'Treatment budget', 'wallet'),
  ('/assistant/tools/insurance', 'Insurance explainer', 'shield'),
  ('/assistant/tools/reminders', 'Reminders', 'bell'),
  ('/assistant/tools/history', 'My dental history', 'file'),
];

Future<void> showAssistantDrawer(
  BuildContext parent, {
  required String? currentId,
  required VoidCallback onNewChat,
  required ValueChanged<J> onOpen,
  required ValueChanged<String?> onDeleted,
}) {
  final still = MediaQuery.disableAnimationsOf(parent);
  final width = math.min(320.0, MediaQuery.sizeOf(parent).width * 0.86);
  return showGeneralDialog<void>(
    context: parent,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: const Color(0x99000000),
    transitionDuration: still ? Duration.zero : const Duration(milliseconds: 340),
    pageBuilder: (c, _, _) => Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        // Swipe it back to the left to close.
        onHorizontalDragEnd: (e) {
          if ((e.primaryVelocity ?? 0) < -300) Navigator.of(c).pop();
        },
        child: Container(
          width: width,
          decoration: const BoxDecoration(
            color: T.surface,
            border: Border(right: BorderSide(color: T.border)),
          ),
          child: Material(
            color: Colors.transparent,
            child: SafeArea(
              child: _Drawer(
                parent: parent,
                currentId: currentId,
                onNewChat: onNewChat,
                onOpen: onOpen,
                onDeleted: onDeleted,
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, a, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(-1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: a, curve: fmdEase, reverseCurve: Curves.easeInCubic)),
      child: child,
    ),
  );
}

class _Drawer extends ConsumerStatefulWidget {
  const _Drawer({
    required this.parent,
    required this.currentId,
    required this.onNewChat,
    required this.onOpen,
    required this.onDeleted,
  });
  final BuildContext parent;
  final String? currentId;
  final VoidCallback onNewChat;
  final ValueChanged<J> onOpen;
  final ValueChanged<String?> onDeleted;
  @override
  ConsumerState<_Drawer> createState() => _DrawerState();
}

class _DrawerState extends ConsumerState<_Drawer> {
  String _find = '';

  String _when(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    final now = DateTime.now();
    final sameDay = t.year == now.year && t.month == now.month && t.day == now.day;
    return sameDay ? 'Today, ${DateFormat('h:mm a').format(t)}' : DateFormat('d MMM, h:mm a').format(t);
  }

  Widget _row(String icon, String label, VoidCallback onTap, {Color? color}) => PressScale(
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        child: Row(
          children: [
            FmdIcon(icon, size: 18, color: color ?? T.fg),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, style: T.body.copyWith(fontSize: 14, color: color ?? T.fg)),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _heading(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
    child: Text(t, style: T.small.copyWith(fontSize: 12.5, fontWeight: FontWeight.w500)),
  );

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value;
    final chats = ref.watch(conversationsProvider);
    final history = ref.watch(aiHistoryProvider).value ?? true;
    final repo = ref.read(assistantRepoProvider);
    final list = chats.value ?? const <J>[];
    final shown = list.where((c) => '${c['title']}'.toLowerCase().contains(_find.trim().toLowerCase())).toList();
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 0, 8),
            child: Row(
              children: [
                Image.asset('assets/img/logo-mascot.webp', width: 28, height: 28, excludeFromSemantics: true),
                const SizedBox(width: 8),
                Expanded(child: Text('FMD AI', style: T.cardTitle.copyWith(fontSize: 15))),
                Semantics(
                  button: true,
                  label: 'Close',
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _close,
                    child: const SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(child: FmdIcon('x', size: 20, color: T.muted)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _row('edit', 'New chat', () {
            _close();
            widget.onNewChat();
          }),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                const FmdIcon('search', size: 18, color: T.fg),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _find = v),
                    style: T.body.copyWith(fontSize: 14, color: T.fg),
                    decoration: InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 11),
                      hintText: 'Search chats',
                      hintStyle: T.body.copyWith(fontSize: 14, color: T.fg),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Gap(10),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _heading('Tools'),
                for (final (path, label, icon) in assistantTools)
                  _row(icon, label, () {
                    _close();
                    widget.parent.push(path);
                  }, color: T.fg.withValues(alpha: 0.86)),
                const Gap(20),
                _heading('Your chats'),
                if (!history)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'Chats aren\'t saved. Turn on "Save my chats" below to keep them.',
                      style: T.small.copyWith(fontSize: 13.5),
                    ),
                  )
                else if (chats.isLoading)
                  const Padding(padding: EdgeInsets.symmetric(horizontal: 10), child: Skeleton(height: 44))
                else if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text('No saved chats yet.', style: T.small.copyWith(fontSize: 13.5)),
                  )
                else if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text('No chats match "$_find".', style: T.small.copyWith(fontSize: 13.5)),
                  )
                else
                  for (final c in shown)
                    Container(
                      margin: const EdgeInsets.only(bottom: 2),
                      decoration: BoxDecoration(
                        color: c['id'] == widget.currentId ? const Color(0x17FFFFFF) : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                _close();
                                widget.onOpen(c);
                              },
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(10, 8, 0, 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c['title'] as String,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: T.body.copyWith(fontSize: 14, color: T.fg),
                                    ),
                                    Text(_when('${c['updated_at']}'), style: T.small.copyWith(fontSize: 11.5)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Semantics(
                            button: true,
                            label: 'Delete chat: ${c['title']}',
                            excludeSemantics: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () async {
                                HapticFeedback.selectionClick();
                                await repo.deleteChat(c['id'] as String);
                                widget.onDeleted(c['id'] as String);
                              },
                              child: const SizedBox(
                                width: 44,
                                height: 44,
                                child: Center(child: FmdIcon('trash', size: 17, color: T.muted)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                if (history && list.length > 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                    child: GestureDetector(
                      onTap: () async {
                        await repo.deleteAll();
                        widget.onDeleted(null);
                      },
                      child: Text('Delete all chats', style: T.small.copyWith(fontSize: 13)),
                    ),
                  ),
                const Gap(12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Save my chats', style: T.body.copyWith(fontSize: 14, color: T.fg)),
                      ),
                      CupertinoSwitch(
                        value: history,
                        activeTrackColor: T.accent,
                        onChanged: (v) {
                          HapticFeedback.selectionClick();
                          repo.setHistory(v);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          const Gap(4),
          if (me != null)
            _AccountRow(
              name: me.fullName,
              onTap: () {
                _close();
                widget.parent.go('/account');
              },
            ),
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.name, required this.onTap});
  final String name;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(10),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          Avatar(name: name, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.body.copyWith(fontSize: 14, color: T.fg),
            ),
          ),
        ],
      ),
    ),
  );
}
