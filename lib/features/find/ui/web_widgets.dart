// The Find page's pieces, laid out as in the website's phone view (fmd-website/web, /dentists).
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/models/providers.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/widgets/ui.dart';
import '../../booking/data/booking_repository.dart' show fmtDay, fmtTime;
import 'find_screen.dart' show publicPhoto;

/// Round "Find by treatment" shortcuts: treatment code → label, picture.
const _circles = <(String?, String, String?)>[
  (null, 'All treatments', null),
  ('scaling', 'Teeth cleaning', 'tx-cleaning'),
  ('implant_single', 'Implants', 'tx-implants'),
  ('aligners', 'Aligners', 'tx-aligners'),
  ('whitening', 'Whitening', 'tx-whitening'),
  ('filling_composite', 'Fillings', null),
  ('rct', 'Root canal', null),
];

class TreatmentCircles extends StatelessWidget {
  const TreatmentCircles({super.key, required this.selected, required this.onPick});
  final String? selected;
  final ValueChanged<String?> onPick;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (code, label, asset) in _circles)
          Semantics(
            button: true,
            selected: selected == code,
            child: InkWell(
              borderRadius: BorderRadius.circular(40),
              onTap: () => onPick(code),
              child: SizedBox(
                width: 86,
                child: Column(
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: selected == code ? T.accent : Colors.transparent, width: 2),
                      ),
                      child: ClipOval(
                        child: asset != null
                            ? Image.asset('assets/img/$asset.png', fit: BoxFit.cover)
                            : ColoredBox(
                                color: T.surface2,
                                child: Center(child: FmdIcon(code == null ? 'tooth' : 'spark', size: 28)),
                              ),
                      ),
                    ),
                    const Gap(8),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: T.small.copyWith(color: selected == code ? T.accent : T.fg),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// "All dentists | Available today" with the website's icon tabs.
class VisitTabs extends StatelessWidget {
  const VisitTabs({super.key, required this.today, required this.onChanged});
  final bool today;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (isToday, icon, label) in [(false, 'tooth', 'All dentists'), (true, 'cal', 'Available today')])
        Expanded(
          child: Semantics(
            button: true,
            selected: today == isToday,
            child: InkWell(
              onTap: () => onChanged(isToday),
              child: Container(
                padding: const EdgeInsets.only(bottom: 10, top: 4),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: today == isToday ? T.accent : T.border, width: today == isToday ? 2 : 1),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: today == isToday ? T.soft : T.surface, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: FmdIcon(icon, size: 20, color: today == isToday ? T.accent : T.muted),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(label, style: T.h3.copyWith(color: today == isToday ? T.accent : T.muted)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.color = const Color(0xB3000000), this.fg = T.fg, this.icon});
  final String text;
  final Color color, fg;
  final String? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: FmdIcon(icon!, size: 13, color: fg),
          ),
        Text(
          text,
          style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

/// The large dentist card: photo with next slot and experience on it, then name, line, clinic,
/// languages, treatments. Only what the server sent.
class DentistCard extends StatelessWidget {
  const DentistCard(this.d, {super.key, required this.onTap});
  final ProviderCard d;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final photo = publicPhoto(d.photoUrl);
    final specialty = d.specialties.isEmpty ? 'Dentist' : d.specialties.join(', ');
    final exp = rules.experienceLine(d.experienceYears, d.specialistYears);
    final reasons = d.reasons.where((r) => r != 'New on FMD').toList();
    Widget line(String icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          FmdIcon(icon, size: 14, color: T.muted),
          const SizedBox(width: 7),
          Expanded(
            child: Text(text, style: T.bodyMuted, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
    return CardBox(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (photo != null)
                    Image(image: photo, fit: BoxFit.cover, alignment: Alignment.topCenter, excludeFromSemantics: true)
                  else
                    ColoredBox(
                      color: T.surface2,
                      child: Center(child: Avatar(name: d.name, size: 84)),
                    ),
                  if (d.newOnFmd) const Positioned(top: 10, left: 10, child: _Tag('New on FMD')),
                  if (d.nextDate != null)
                    Positioned(
                      left: 0,
                      bottom: 10,
                      child: _Tag(
                        'Next: ${fmtDay(d.nextDate!)}, ${fmtTime(d.nextTime!)}',
                        color: T.dockAccent,
                        icon: 'cal',
                      ),
                    ),
                  if (d.experienceYears != null)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: _Tag('${d.experienceYears} yrs', color: T.primary, fg: T.onPrimary),
                    ),
                ],
              ),
            ),
          ),
          const Gap(12),
          Row(
            children: [
              Expanded(child: Text(rules.drName(d.name), style: T.h3.copyWith(fontSize: 17))),
              const Pill('Verified', color: T.ok, icon: 'check'),
            ],
          ),
          const Gap(4),
          Text('$specialty${d.degrees.isEmpty ? '' : ' · ${d.degrees.join(', ')}'}', style: T.bodyMuted),
          if (exp != null) Text(exp, style: T.small),
          if (d.councilName != null)
            Text('Registration verified with ${d.councilName}', style: T.small.copyWith(color: T.ok)),
          if (d.clinicName != null)
            line(
              'pin',
              '${d.clinicName} · ${[d.clinicArea, d.clinicCity].whereType<String>().where((s) => s.isNotEmpty).join(', ')}',
            ),
          if (d.clinicNow != null) line('clock', d.clinicNow!),
          if (d.languages.isNotEmpty) line('chat', d.languages.join(', ')),
          for (final r in reasons)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(r, style: T.small.copyWith(color: T.fg)),
            ),
          const Gap(10),
          const Divider(),
          const Gap(10),
          Row(
            children: [
              Expanded(
                child: Text(
                  (d.treatments.isNotEmpty ? d.treatments : d.practiceAreas).join(' · '),
                  style: T.small,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text('View profile ›', style: T.label.copyWith(color: T.accent)),
            ],
          ),
        ],
      ),
    );
  }
}
