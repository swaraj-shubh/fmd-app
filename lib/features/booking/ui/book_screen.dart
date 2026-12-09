import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../find/data/find_repository.dart';
import '../../find/ui/find_screen.dart' show publicPhoto;
import '../data/booking_repository.dart';
import 'slot_picker.dart';

/// Book an appointment (the website's /book/[dentistId]): choose day, time and reason, review, booked.
class BookScreen extends ConsumerStatefulWidget {
  const BookScreen(this.publicId, {super.key, this.rescheduleId, this.clinicId, this.date, this.time});
  final String publicId;

  /// A time already chosen on the profile's Book tab.
  final String? clinicId, date, time;

  /// Set when moving an existing appointment to another time.
  final String? rescheduleId;
  @override
  ConsumerState<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends ConsumerState<BookScreen> {
  final _note = TextEditingController();
  int _step = 0; // 0 choose, 1 review, 2 booked
  String? _date, _time, _clinic, _error;
  String _reason = 'consultation';

  @override
  void initState() {
    super.initState();
    _date = widget.date;
    _time = widget.time;
    _clinic = widget.clinicId;
  }

  /// The clinic of the chosen time, from the loaded week.
  Venue? _venue(List<DaySlots>? days) =>
      days?.where((d) => d.date == _date).expand((d) => d.venues).where((v) => v.id == _clinic).firstOrNull;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() => _error = null);
    try {
      if (widget.rescheduleId != null) {
        await ref
            .read(bookingRepoProvider)
            .reschedule(widget.rescheduleId!, date: _date!, time: _time!, clinicId: _clinic);
        if (mounted) setState(() => _step = 2);
        return;
      }
      await ref
          .read(bookingRepoProvider)
          .book(
            publicId: widget.publicId,
            date: _date!,
            time: _time!,
            clinicId: _clinic,
            reason: _reason,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          );
      if (mounted) setState(() => _step = 2);
    } catch (e) {
      ref.invalidate(slotsProvider(widget.publicId));
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dentist = ref.watch(providerDetailProvider((id: widget.publicId, sid: null, pos: null))).value;
    final name = dentist == null ? '' : rules.drName(dentist.name);
    final slots = ref.watch(slotsProvider(widget.publicId));
    final picked = _date != null && _time != null;

    return PushedPage(
      title: _step == 2 ? '' : (widget.rescheduleId == null ? 'Book an appointment' : 'Reschedule'),
      onBack: _step == 1 ? () => setState(() => _step = 0) : null,
      bottom: switch (_step) {
        0 => Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(picked ? '${fmtDay(_date!)}, ${fmtTime(_time!)}' : 'Pick a time', style: T.h3),
                  if (picked && _venue(slots.value) != null)
                    Text(
                      '${_venue(slots.value)!.name}, ${_venue(slots.value)!.area}',
                      style: T.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            Btn.small('Continue', kind: BtnKind.primary, onPressed: picked ? () => setState(() => _step = 1) : null),
          ],
        ),
        1 => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ErrorBox(_error),
            Btn('Request appointment', busyLabel: 'Booking…', onPressed: _confirm),
          ],
        ),
        _ => Btn('See my appointments', onPressed: () => context.go('/appointments')),
      },
      children: [
        if (dentist != null) ...[
          Row(
            children: [
              Avatar(name: dentist.name, image: publicPhoto(dentist.photoUrl)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: T.h3.copyWith(fontSize: 16)),
                    Text(dentist.specialties.isEmpty ? 'Dentist' : dentist.specialties.join(', '), style: T.small),
                  ],
                ),
              ),
              const Pill('Demo', color: T.muted),
            ],
          ),
          const Gap(18),
        ],
        if (_step == 0) ..._choose(slots),
        if (_step == 1) ...[
          const Heading('Review'),
          CardBox(
            child: Column(
              children: [
                InfoRow('Dentist', name),
                if (_venue(slots.value) case final v?) ...[
                  InfoRow('Where', [v.name, v.address, v.area].where((s) => s.isNotEmpty).join(', ')),
                  if (v.fee != null) InfoRow('Consultation fee', '₹${v.fee} (pay at the clinic)'),
                ] else if (ref.watch(providerClinicProvider(widget.publicId)).value case final c?)
                  InfoRow(
                    'Where',
                    [c.name, c.address, c.area].whereType<String>().where((s) => s.isNotEmpty).join(', '),
                  ),
                InfoRow('When', '${fmtDay(_date!)}, ${fmtTime(_time!)} (India time)'),
                if (widget.rescheduleId == null) InfoRow('Visit for', visitTypes[_reason]!.$1),
                if (widget.rescheduleId == null) InfoRow('Note', _note.text.trim().isEmpty ? '—' : _note.text.trim()),
              ],
            ),
          ),
          const Gap(12),
          const Notice('The clinic confirms your request. You pay at the clinic.'),
        ],
        if (_step == 2)
          StateView(
            icon: 'check',
            title: 'Appointment requested',
            body:
                '$name · ${fmtDay(_date!)}, ${fmtTime(_time!)}${_venue(slots.value) == null ? '' : ' · ${_venue(slots.value)!.name}'}. You can follow it under your appointments.',
          ),
      ],
    );
  }

  List<Widget> _choose(AsyncValue<List<DaySlots>> slots) => slots.when(
    loading: () => [const SkeletonList(count: 2, height: 120)],
    error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(slotsProvider(widget.publicId)))],
    data: (days) {
      if (days.isEmpty) return [const StateView(icon: 'cal', title: 'No open times in the next week')];
      return [
        Text('Pick a clinic and time', style: T.cardTitle),
        const Gap(4),
        Text('India time, at least 2 hours ahead', style: T.small),
        const Gap(14),
        SlotPicker(
          days: days,
          date: _date,
          clinicId: _clinic,
          time: _time,
          onPick: (d, v, t) => setState(() {
            _date = d;
            _clinic = v.id;
            _time = t;
          }),
        ),
        if (widget.rescheduleId == null) ...[
          const Gap(22),
          Text('What is the visit for?', style: T.cardTitle),
          const Gap(10),
          for (final MapEntry(:key, :value) in visitTypes.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _Choice(
                selected: _reason == key,
                onTap: () => setState(() => _reason = key),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(value.$1, style: T.h3),
                      Text(value.$2, style: T.small),
                    ],
                  ),
                ),
              ),
            ),
          const Gap(8),
          Field(
            label: 'Anything the dentist should know?',
            optional: true,
            controller: _note,
            maxLength: 300,
            maxLines: 3,
          ),
        ],
      ];
    },
  );
}

class _Choice extends StatelessWidget {
  const _Choice({required this.selected, required this.onTap, required this.child});
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? T.soft : T.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(T.radiusInput),
        side: BorderSide(color: selected ? T.accent : T.border, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(T.radiusInput),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 64),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: child),
        ),
      ),
    ),
  );
}
