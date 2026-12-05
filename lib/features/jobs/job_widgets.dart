import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../core/models/json.dart';
import '../../core/widgets/ui.dart';
import '../business/business_repository.dart' show rupees;

// The website's lists (src/sample/jobs.ts), same words and same order.
const dentistRoles = {
  'associate': 'Associate dentist',
  'specialist': 'Specialist (MDS)',
  'locum': 'Locum dentist',
  'educator': 'Clinical educator',
};
const teamRoles = {
  'intern': 'Internship',
  'assistant': 'Dental assistant',
  'hygienist': 'Dental hygienist',
  'front_desk': 'Front desk / coordinator',
  'manager': 'Clinic manager',
  'other': 'Other roles',
};
const allRoles = {...dentistRoles, ...teamRoles};
const jobTypes = {'full_time': 'Full time', 'part_time': 'Part time', 'contract': 'Contract'};
const jobExperience = {'0': 'Freshers welcome', '2': '2+ years', '5': '5+ years'};
const jobQualifications = {'BDS': 'BDS', 'MDS': 'MDS', 'Diploma': 'Diploma', 'Any': 'Any'};
const jobCities = ['Bengaluru', 'Mumbai', 'Delhi NCR', 'Hyderabad', 'Chennai', 'Pune'];
const jobSpaces = {
  'dentist': ('Dentist roles', 'Associates, specialists and locums. For verified dentists.'),
  'team': ('Clinic team', 'Assistants, hygienists, front desk, interns and more.'),
};
const jobReports = {
  'fake': 'Looks fake or a scam',
  'fees': 'Asks applicants to pay',
  'misleading': 'Misleading pay or details',
  'discrimination': 'Discriminatory',
  'expired': 'Job is already filled',
  'other': 'Something else',
};
const applicationLabels = {'sent': 'Sent', 'seen': 'Seen', 'shortlisted': 'Shortlisted', 'declined': 'Not this time'};
Color applicationColor(String s) => switch (s) {
  'shortlisted' => T.ok,
  'declined' => T.error,
  'seen' => T.info,
  _ => T.accent,
};

/// "₹50,000 to ₹75,000" and "a month": the number leads.
(String, String) payParts(J j) {
  final s = j['salary'] as J?;
  if (s == null) return ('Pay at interview', '');
  return ('${rupees(s['min'] as int)} to ${rupees(s['max'] as int)}', j['role'] == 'locum' ? 'a day' : 'a month');
}

String payLine(J j) {
  final (a, b) = payParts(j);
  return b.isEmpty ? a : '$a $b';
}

String postedAgo(String iso) {
  final d = DateTime.now().difference(DateTime.parse(iso)).inDays;
  return d < 1
      ? 'Today'
      : d == 1
      ? 'Yesterday'
      : '$d days ago';
}

String experienceLabel(J j) => (j['min_years'] as int) > 0 ? '${j['min_years']}+ years' : 'Freshers welcome';

/// The employer's mark: initials on a tile (dark in listings, soft blue elsewhere).
class EmployerLogo extends StatelessWidget {
  const EmployerLogo(this.e, {super.key, this.size = 52, this.dark = false, this.hero});
  final J e;
  final double size;
  final bool dark;

  /// A Hero tag: the logo flies from a card to the page it opens.
  final String? hero;
  @override
  Widget build(BuildContext context) {
    final tile = _tile();
    return hero == null
        ? tile
        : Hero(
            tag: hero!,
            child: Material(type: MaterialType.transparency, child: tile),
          );
  }

  Widget _tile() => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF131C36) : T.soft,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Text(
        '${e['logo']}',
        style: TextStyle(
          fontSize: size * 0.34,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: dark ? Colors.white : T.accent,
        ),
      ),
    ),
  );
}

class VerifiedMark extends StatelessWidget {
  const VerifiedMark({super.key, this.size = 15});
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Verified by FMD',
    child: FmdIcon('verified', size: size, color: T.accent),
  );
}

/// One of the sample photos (assets/img/jobs/KEY.webp).
class JobPhoto extends StatelessWidget {
  const JobPhoto(this.photo, {super.key, this.fit = BoxFit.cover});
  final String photo;
  final BoxFit fit;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/img/jobs/$photo.webp',
    fit: fit,
    width: double.infinity,
    height: double.infinity,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => const ColoredBox(color: T.surface2),
  );
}

class JobFact extends StatelessWidget {
  const JobFact(this.icon, this.text, {super.key});
  final String icon, text;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      FmdIcon(icon, size: 15, color: T.accent),
      const SizedBox(width: 6),
      Flexible(
        child: Text(text, style: T.body.copyWith(fontSize: 13.5, color: const Color(0xFFC9D0DF))),
      ),
    ],
  );
}

List<Widget> _badges(J j) {
  final app = j['application'] as J?;
  final fresh = DateTime.now().difference(DateTime.parse(j['posted_at'] as String)).inDays <= 2;
  return [
    if (fresh && j['state'] == 'active') const Pill('New', color: T.ok),
    if (app != null) Pill('Applied · ${applicationLabels[app['status']]}', color: applicationColor('${app['status']}')),
    if (j['saved'] == true) const Pill('Kept', color: T.accent, icon: 'bookmarked'),
  ];
}

/// A listing: who, how much, and the facts that decide a tap.
class JobCard extends StatelessWidget {
  const JobCard(this.j, {super.key});
  final J j;
  @override
  Widget build(BuildContext context) {
    final e = j['employer'] as J;
    final (amount, per) = payParts(j);
    return CardBox(
      onTap: () => context.push('/jobs/${j['id']}'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              EmployerLogo(e, size: 48, dark: true, hero: 'job-logo-${j['id']}'),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${j['title']}',
                      style: T.h3.copyWith(fontSize: 16.5, fontWeight: FontWeight.w600, height: 1.25),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${e['name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: T.bodyMuted.copyWith(fontSize: 13.5),
                          ),
                        ),
                        if (e['verified'] == true) ...[const SizedBox(width: 5), const VerifiedMark(size: 14)],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_badges(j).isNotEmpty) ...[const Gap(12), Wrap(spacing: 6, runSpacing: 6, children: _badges(j))],
          const Gap(12),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: amount, style: T.title.copyWith(fontSize: 20, letterSpacing: -0.3)),
                if (per.isNotEmpty) TextSpan(text: '  $per', style: T.bodyMuted),
              ],
            ),
          ),
          const Gap(10),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              JobFact('pin', '${j['area']}, ${j['city']}'),
              JobFact('brief', jobTypes[j['type']] ?? '${j['type']}'),
              JobFact('clock', experienceLabel(j)),
            ],
          ),
          const Gap(12),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${j['specialization'] ?? jobQualifications[j['qualification']]}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.small.copyWith(fontSize: 12.5),
                ),
              ),
              Text(postedAgo(j['posted_at'] as String), style: T.small.copyWith(fontSize: 12.5)),
            ],
          ),
        ],
      ),
    );
  }
}

/// A round-cornered chip, the website's pills.
class JobChip extends StatelessWidget {
  const JobChip(this.label, {super.key, this.on = false, this.onTap, this.icon});
  final String label;
  final bool on;
  final VoidCallback? onTap;
  final String? icon;
  @override
  Widget build(BuildContext context) => PressScale(
    child: Semantics(
      button: onTap != null,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: fmdEase,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? T.primary : T.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? T.primary : T.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                FmdIcon(icon!, size: 15, color: on ? T.onPrimary : T.muted),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: on ? T.onPrimary : const Color(0xFFC9D0DF),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A bottom sheet with one choice per row (the website's selects). `''` is "any".
Future<String?> pickOption(BuildContext context, String title, Map<String, String> options, String current) =>
    showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16),
            children: [
              Text(title, style: T.cardTitle),
              const Gap(8),
              for (final e in options.entries)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(c, e.key),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            e.value,
                            style: T.body.copyWith(
                              fontSize: 15,
                              fontWeight: e.key == current ? FontWeight.w700 : FontWeight.w500,
                              color: e.key == current ? T.accent : T.fg,
                            ),
                          ),
                        ),
                        if (e.key == current) const FmdIcon('check', size: 18, color: T.accent),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
