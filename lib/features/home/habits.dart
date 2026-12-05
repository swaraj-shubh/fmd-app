// Today's smile habits: brush in the morning, floss, brush at night. A tick is saved on the phone; a day counts toward
// the streak when at least two of the three are done.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/state.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/ui.dart';

String _key(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class Habits {
  const Habits(this.days);

  /// "yyyy-mm-dd" → bits (1 morning brush, 2 floss, 4 night brush).
  final Map<String, int> days;

  int today(DateTime now) => days[_key(now)] ?? 0;

  int streak(DateTime now) {
    var n = 0;
    var d = DateTime(now.year, now.month, now.day);
    // Today still has time to count, so an unfinished today doesn't break it.
    if (_bits(days[_key(d)] ?? 0) < 2) d = d.subtract(const Duration(days: 1));
    while (_bits(days[_key(d)] ?? 0) >= 2) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  static int _bits(int v) => (v & 1) + ((v >> 1) & 1) + ((v >> 2) & 1);
  static int count(int v) => _bits(v);
}

class HabitsNotifier extends Notifier<Habits> {
  static const _store = FlutterSecureStorage();
  String get _slot => 'fmd_habits_${ref.read(sessionProvider).value?.id ?? 'guest'}';

  @override
  Habits build() {
    _load();
    return const Habits({});
  }

  Future<void> _load() async {
    try {
      final raw = await _store.read(key: _slot);
      if (raw == null) return;
      final m = (jsonDecode(raw) as Map).cast<String, dynamic>();
      state = Habits({for (final e in m.entries) e.key: e.value as int});
    } catch (_) {
      // No saved habits (or no storage in a test): start fresh.
    }
  }

  Future<void> toggle(int bit) async {
    final k = _key(DateTime.now());
    final days = {...state.days, k: (state.days[k] ?? 0) ^ bit};
    state = Habits(days);
    try {
      await _store.write(key: _slot, value: jsonEncode(days));
    } catch (_) {}
  }
}

final habitsProvider = NotifierProvider<HabitsNotifier, Habits>(HabitsNotifier.new);

const _items = [(1, '🪥', 'Morning brush'), (2, '🧵', 'Floss'), (4, '🌙', 'Night brush')];

class HabitsCard extends ConsumerWidget {
  const HabitsCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final h = ref.watch(habitsProvider);
    final now = DateTime.now();
    final today = h.today(now);
    final done = Habits.count(today);
    final streak = h.streak(now);
    return CardBox(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text("Today's smile habits", style: T.h3.copyWith(fontSize: 16))),
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: streak > 0 ? const Color(0x26FF9F43) : T.surface2,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: CountUp(
                  streak,
                  builder: (n) => Text(
                    n == 0 ? 'Start a streak' : '🔥 $n day${n == 1 ? '' : 's'}',
                    style: TextStyle(
                      color: streak > 0 ? const Color(0xFFFFB066) : T.muted,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const Gap(14),
          Row(
            children: [
              for (final (bit, emoji, label) in _items)
                Expanded(
                  child: _Habit(
                    emoji: emoji,
                    label: label,
                    on: today & bit != 0,
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      ref.read(habitsProvider.notifier).toggle(bit);
                    },
                  ),
                ),
            ],
          ),
          const Gap(14),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: done / 3),
              duration: const Duration(milliseconds: 600),
              curve: fmdEase,
              builder: (_, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 7,
                backgroundColor: T.surface2,
                valueColor: AlwaysStoppedAnimation(done == 3 ? T.ok : T.accent),
              ),
            ),
          ),
          const Gap(8),
          Swap(
            alignment: Alignment.centerLeft,
            child: Text(
              switch (done) {
                0 => 'Tap each one as you do it.',
                1 => 'Nice start. Keep going!',
                2 => 'Streak safe for today. One more for a perfect day.',
                _ => 'Perfect day! Your smile says thank you. 🎉',
              },
              key: ValueKey(done),
              style: T.small.copyWith(color: done == 3 ? T.ok : T.muted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _Habit extends StatelessWidget {
  const _Habit({required this.emoji, required this.label, required this.on, required this.onTap});
  final String emoji, label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    checked: on,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        children: [
          Pop(
            on: on,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: fmdEase,
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? const Color(0x3322C55E) : T.surface2,
                border: Border.all(color: on ? T.ok : T.border, width: 2),
              ),
              alignment: Alignment.center,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: on
                    ? const FmdIcon('check', key: ValueKey('on'), size: 26, color: T.ok)
                    : Text(emoji, key: const ValueKey('off'), style: const TextStyle(fontSize: 24)),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            textAlign: TextAlign.center,
            style: T.small.copyWith(color: on ? T.fg : T.muted, fontWeight: FontWeight.w600, fontSize: 12),
          ),
        ],
      ),
    ),
  );
}
