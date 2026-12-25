// Open times the way a cinema app lists show times: a strip of dates, then one card per clinic with that day's times on
// it. A dentist can practise at several clinics (mornings here, evenings there), so a time always belongs to a clinic.
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/ui.dart';
import '../data/booking_repository.dart';

const _partNames = ['All day', 'Morning', 'Afternoon', 'Evening'];

bool _inPart(int part, int hour) => switch (part) {
  1 => hour < 12,
  2 => hour >= 12 && hour < 16,
  3 => hour >= 16,
  _ => true,
};

class SlotPicker extends StatefulWidget {
  const SlotPicker({super.key, required this.days, required this.onPick, this.date, this.clinicId, this.time});
  final List<DaySlots> days;

  /// What is chosen now (highlighted), if anything.
  final String? date, clinicId, time;

  /// A time at a clinic was tapped.
  final void Function(String date, Venue venue, String time) onPick;
  @override
  State<SlotPicker> createState() => _SlotPickerState();
}

class _SlotPickerState extends State<SlotPicker> {
  int _day = 0, _part = 0;

  @override
  void initState() {
    super.initState();
    final i = widget.days.indexWhere((d) => d.date == widget.date);
    if (i >= 0) _day = i;
  }

  static const _open = T.ok, _few = Color(0xFFF5B14A);

  /// By the date in India, not the position: the first free day isn't always today.
  String _label(DateTime d) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    return switch (DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays) {
      0 => 'TODAY',
      1 => 'TMRW',
      _ => DateFormat('EEE').format(d).toUpperCase(),
    };
  }

  Widget _dateChip(int i, DaySlots d) {
    final dt = DateTime.parse(d.date), on = i == _day;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: PressScale(
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _day = i);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            width: 62,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: on
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF7FA6FF), T.accent, Color(0xFF3D5BD9)],
                    )
                  : null,
              color: on ? null : T.surface,
              border: Border.all(color: on ? Colors.transparent : T.border),
              boxShadow: on
                  ? [BoxShadow(color: T.accent.withValues(alpha: .45), blurRadius: 16, spreadRadius: -4)]
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _label(dt),
                  style: T.small.copyWith(fontSize: 10.5, letterSpacing: .6, color: on ? Colors.white70 : T.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  '${dt.day}',
                  style: T.title.copyWith(fontSize: 22, color: on ? Colors.white : T.fg, fontWeight: FontWeight.w700),
                ),
                Text(
                  DateFormat('MMM').format(dt).toUpperCase(),
                  style: T.small.copyWith(fontSize: 10.5, letterSpacing: .6, color: on ? Colors.white70 : T.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _legend(Color c, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: c, width: 1.6),
        ),
      ),
      const SizedBox(width: 5),
      Text(label, style: T.small.copyWith(fontSize: 11.5)),
    ],
  );

  Widget _timeChip(DaySlots day, Venue v, Slot s) {
    final chosen = widget.date == day.date && widget.clinicId == v.id && widget.time == s.time;
    final colour = !s.bookable ? T.muted.withValues(alpha: .55) : (s.state == 'few' ? _few : _open);
    return PressScale(
      enabled: s.bookable,
      child: GestureDetector(
        onTap: s.bookable
            ? () {
                HapticFeedback.selectionClick();
                widget.onPick(day.date, v, s.time);
              }
            : null,
        child: Semantics(
          button: true,
          enabled: s.bookable,
          selected: chosen,
          label:
              '${fmtTime(s.time)}${s.state == 'few'
                  ? ', filling fast'
                  : s.bookable
                  ? ''
                  : ', booked'}',
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 92,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: chosen ? colour : colour.withValues(alpha: s.bookable ? .06 : .04),
              border: Border.all(color: colour.withValues(alpha: chosen ? 1 : .8)),
              boxShadow: chosen
                  ? [BoxShadow(color: colour.withValues(alpha: .5), blurRadius: 14, spreadRadius: -4)]
                  : null,
            ),
            child: Center(
              child: Text(
                fmtTime(s.time).toLowerCase(),
                style: T.body.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: chosen ? Colors.white : colour,
                  decoration: s.bookable ? null : TextDecoration.lineThrough,
                  decorationColor: colour,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _venueCard(int index, DaySlots day, Venue v, List<Slot> slots) => Reveal(
    index: index,
    dy: 18,
    child: Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: T.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: T.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: T.soft, borderRadius: BorderRadius.circular(12)),
                child: const Center(child: FmdIcon('building', size: 19, color: T.accent)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v.name, style: T.h3.copyWith(fontSize: 15.5)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        const FmdIcon('pin', size: 13, color: T.muted),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            [
                              v.area,
                              if (v.distanceKm != null) '${v.distanceKm} km',
                            ].where((e) => e.isNotEmpty).join(' · '),
                            style: T.small.copyWith(fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (v.fee != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('₹${v.fee}', style: T.h3.copyWith(fontSize: 15)),
                    Text(
                      v.payOnline ? 'online or at clinic' : 'pay at clinic',
                      style: T.small.copyWith(fontSize: 10.5),
                    ),
                  ],
                ),
            ],
          ),
          if (v.tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in v.tags)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0x0FFFFFFF), borderRadius: BorderRadius.circular(999)),
                    child: Text(t, style: T.small.copyWith(fontSize: 11)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final s in slots) _timeChip(day, v, s)]),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.days.isEmpty) {
      return const StateView(icon: 'cal', title: 'No open times in the next week');
    }
    _day = _day.clamp(0, widget.days.length - 1);
    final day = widget.days[_day];
    final shown = [
      for (final v in day.venues)
        (
          v,
          [
            for (final s in v.slots)
              if (_inPart(_part, s.hour)) s,
          ],
        ),
    ].where((e) => e.$2.isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [for (final (i, d) in widget.days.indexed) _dateChip(i, d)]),
        ),
        const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (i, name) in _partNames.indexed)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _part = i);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: _part == i ? T.soft : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _part == i ? T.accent : T.border),
                      ),
                      child: Text(name, style: T.small.copyWith(fontSize: 13, color: _part == i ? T.accent : T.muted)),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            _legend(_open, 'Available'),
            if (day.venues.any((v) => v.slots.any((s) => s.state == 'few'))) _legend(_few, 'Filling fast'),
            if (day.venues.any((v) => v.slots.any((s) => !s.bookable))) _legend(T.muted, 'Booked'),
          ],
        ),
        if (day.venues.length > 1) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: T.accent.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: T.accent.withValues(alpha: .3)),
            ),
            child: Row(
              children: [
                const FmdIcon('info', size: 16, color: T.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Sees patients at ${day.venues.length} clinics this day. Pick the time and place that suit you.',
                    style: T.small.copyWith(fontSize: 12.5, color: const Color(0xFFBCD0FF)),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text('No ${_partNames[_part].toLowerCase()} times this day', style: T.small)),
          )
        else
          // Keyed by the day and the part so the cards rise in again when either changes.
          KeyedSubtree(
            key: ValueKey('${day.date}$_part'),
            child: Column(children: [for (final (i, e) in shown.indexed) _venueCard(i, day, e.$1, e.$2)]),
          ),
      ],
    );
  }
}
