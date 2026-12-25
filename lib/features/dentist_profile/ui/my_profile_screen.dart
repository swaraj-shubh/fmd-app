import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/format.dart';
import '../../../core/models/me.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/state.dart';
import '../../../core/widgets/profile_header.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../account/ui/account_screen.dart' show OwnAvatar;
import '../../find/ui/find_screen.dart' show ChipList;
import 'registration_form.dart';

/// Section copy (ProfileHub.tsx / sections.tsx).
const rowSections = {
  'experience': (
    title: 'Experience',
    hint: "Where you've worked: clinics, hospitals and teaching posts.",
    empty: "Add where you work now and where you've worked before.",
    add: 'Add a position',
  ),
  'award': (
    title: 'Awards and recognitions',
    hint: 'Awards, certifications and recognitions, with who gave them.',
    empty: 'Add awards or certifications, e.g. a certified implant course.',
    add: 'Add an award',
  ),
  'membership': (
    title: 'Memberships',
    hint: 'Professional associations, e.g. Indian Dental Association.',
    empty: "Add the associations you're a member of.",
    add: 'Add a membership',
  ),
};

/// B7 My profile.
class MyProfileScreen extends ConsumerWidget {
  const MyProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).value;
    final dp = me?.dentistProfile;
    if (me == null || dp == null) return const SizedBox.shrink();
    final exp = rules.hubExperienceLine(dp.experienceYears, dp.specialistYears);
    final degreeLine = [
      if (dp.degrees.isNotEmpty) dp.degrees.map((d) => d.degree).join(', '),
      if (dp.specialties.isNotEmpty) dp.specialties.join(', '),
    ].join(' · ');
    return TabPage(
      onRefresh: () => ref.read(sessionProvider.notifier).reload(),
      children: [
        if (dp.suspendedReason != null)
          ErrorBox(
            "FMD has suspended your profile, so patients can't see it. Reason: ${dp.suspendedReason}\n"
            'You can still edit it. Contact FMD support if you have questions.',
          ),
        if (dp.hiddenForRenewal || dp.renewalDueBy != null)
          Notice(
            dp.hiddenForRenewal
                ? "Your registration has expired, so patients can't see your profile. Your verification is kept. Send FMD "
                      "your renewal receipt and your profile is visible again once it's approved."
                : 'Your dental council registration has passed its renewal date. Send FMD your renewal receipt by '
                      '${fmtDateIso(dp.renewalDueBy!)} to keep your profile visible to patients.',
            color: dp.hiddenForRenewal ? T.error : T.warning,
            icon: 'alert',
            child: LinkText('Send your renewal →', onTap: () => context.go('/verify')),
          ),
        ProfileHeader(
          name: rules.drName(me.fullName),
          avatar: OwnAvatar(me: me, size: 108),
          badges: [statusBadge(dp.verificationStatus), Pill(degreeLine.isEmpty ? 'Dentist' : degreeLine)],
          lines: [?exp],
          actions: [
            Expanded(
              child: Btn(
                me.photoUrl != null ? 'Change photo' : 'Add photo',
                icon: 'camera',
                onPressed: () => context.go('/account'),
              ),
            ),
          ],
        ),
        const Gap(14),
        CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (dp.photoHiddenReason != null) _hidden('Your photo: ${dp.photoHiddenReason}'),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('FMD Dentist ID', style: T.small),
                  SelectableText(dp.publicId, style: T.body.copyWith(fontWeight: FontWeight.w700, letterSpacing: .5)),
                  Btn.small(
                    'Copy',
                    icon: 'copy',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: dp.publicId));
                      toast(context, 'Copied');
                    },
                  ),
                ],
              ),
              if (dp.verified && dp.suspendedReason == null && !dp.hiddenForRenewal)
                LinkText('View your public profile →', onTap: () => context.push('/dentists/${dp.publicId}')),
              const Gap(10),
              Row(
                children: [
                  Expanded(child: Text('Profile strength', style: T.small)),
                  Text('${dp.percent}%', style: T.label),
                ],
              ),
              const Gap(6),
              Semantics(label: 'Profile strength ${dp.percent}%', child: ProgressBar(dp.percent / 100)),
              if (dp.missing.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Still to add: ${dp.missing.join(', ')}.', style: T.small),
                ),
            ],
          ),
        ),
        const Gap(12),
        _Section(
          title: 'Registration',
          hint: 'Your State Dental Council registration. Our team confirms it with the council.',
          verified: true,
          onEdit: dp.council != null ? () => context.push('/profile/registration') : null,
          child: dp.council != null
              ? Column(
                  children: [
                    InfoRow('Council', dp.councilName),
                    InfoRow('Registration no.', dp.registrationNo),
                    InfoRow('Year', dp.registrationYear?.toString() ?? 'Not added yet'),
                    // Wraps instead of overflowing with large text.
                    Wrap(
                      children: [
                        SizedBox(width: 130, child: Text('Status', style: T.bodyMuted)),
                        statusBadge(dp.verificationStatus),
                      ],
                    ),
                    if (dp.pendingRegistration case final p?)
                      InfoRow(
                        'Waiting for FMD',
                        '${p.number}: patients see the number above until FMD approves this one.',
                      ),
                    LinkText(
                      dp.verified ? 'View verification' : 'Go to verification',
                      onTap: () => context.go('/verify'),
                    ),
                  ],
                )
              : RegistrationForm(dp: dp, onSaved: () => context.go('/verify')),
        ),
        _Section(
          title: 'Education and specialties',
          hint: 'Only degrees our team checked against your certificates. Add an MDS through verification.',
          verified: true,
          child: dp.degrees.isEmpty
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _empty(
                      dp.verified
                          ? 'No degrees confirmed yet. Send your BDS (and any MDS) certificate for review.'
                          : 'Your degrees appear here once your verification is approved.',
                    ),
                    LinkText(dp.verified ? 'Add a degree' : 'Go to verification', onTap: () => context.go('/verify')),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final d in dp.degrees)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text.rich(
                          TextSpan(
                            style: T.bodyMuted,
                            children: [
                              TextSpan(
                                text: rules.degreeTitle(d.degree, d.specialtyName),
                                style: const TextStyle(color: T.fg, fontWeight: FontWeight.w700),
                              ),
                              TextSpan(text: ' · ${d.institute}, ${d.year}'),
                            ],
                          ),
                        ),
                      ),
                    if (dp.specialties.isNotEmpty)
                      Text('Specialist in ${dp.specialties.join(', ')}', style: T.bodyMuted),
                  ],
                ),
        ),
        _Section(
          title: 'About',
          hint: 'A few lines in your own words: your training, how you work and what patients can expect.',
          onEdit: () => context.push('/profile/about'),
          child: dp.about != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dp.about!, style: T.body),
                    _hidden(dp.aboutHiddenReason),
                  ],
                )
              : _empty('Tell patients about yourself. Profiles with an About section get more trust.'),
        ),
        _Section(
          title: 'Areas of practice',
          hint:
              'What you do a lot of, up to 10. Specialist titles come only from a verified MDS, shown under Education.',
          onEdit: () => context.push('/profile/areas'),
          child: _items(dp.practiceAreas, 'Pick the kinds of dentistry you practise most.'),
        ),
        _Section(
          title: 'Treatments offered',
          hint: "The procedures you do. Up to 60; add any that aren't in the list.",
          onEdit: () => context.push('/profile/treatments'),
          child: _items(
            dp.treatments,
            'List the treatments you offer, like root canal treatment, implants or aligners.',
          ),
        ),
        _rows(context, dp, 'experience'),
        _Section(
          title: 'Languages you speak',
          hint: 'Patients often look for a dentist who speaks their language.',
          onEdit: () => context.push('/profile/languages'),
          child: dp.languageOptions.isEmpty
              ? _empty('Add the languages you can consult in.')
              : ChipList([for (final l in dp.languageOptions) l.display]),
        ),
        _rows(context, dp, 'award'),
        _rows(context, dp, 'membership'),
      ],
    );
  }

  Widget _items(List<ProfileItem> items, String empty) => items.isEmpty
      ? _empty(empty)
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChipList([for (final i in items) i.label]),
            for (final i in items.where((i) => i.hiddenReason != null)) _hidden('${i.label}: ${i.hiddenReason}'),
          ],
        );

  Widget _rows(BuildContext context, DentistProfile dp, String kind) {
    final m = rowSections[kind]!;
    final items = dp.section(kind);
    String? years(ProfileItem i) => switch (kind) {
      'experience' => '${i.startYear} – ${i.endYear ?? 'present'}',
      'membership' => i.startYear != null ? 'since ${i.startYear}' : null,
      _ => i.startYear?.toString(),
    };
    return _Section(
      title: m.title,
      hint: m.hint,
      onEdit: () => context.push('/profile/rows/$kind'),
      child: items.isEmpty
          ? _empty(m.empty)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final i in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          kind == 'experience' ? '${i.title} at ${i.organisation}' : i.label,
                          style: T.body.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          [
                            if (kind == 'award') i.organisation,
                            if (kind == 'experience') i.city,
                            years(i),
                          ].whereType<String>().join(' · '),
                          style: T.small,
                        ),
                        _hidden(i.hiddenReason),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

Widget _empty(String t) => Text(t, style: T.bodyMuted.copyWith(fontStyle: FontStyle.italic));

Widget _hidden(String? reason) => reason == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('Hidden from patients by FMD: $reason', style: T.small.copyWith(color: T.warning)),
      );

class _Section extends StatelessWidget {
  const _Section({required this.title, this.hint, this.verified = false, this.onEdit, required this.child});
  final String title;
  final String? hint;
  final bool verified;
  final VoidCallback? onEdit;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: CardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Semantics(header: true, child: Text(title, style: T.h3)),
                        verified
                            ? const Pill('Verified by FMD', color: T.ok)
                            : const Pill('Provided by you', color: T.muted),
                      ],
                    ),
                    if (hint != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(hint!, style: T.small),
                      ),
                  ],
                ),
              ),
              if (onEdit != null) ...[const SizedBox(width: 8), Btn.small('Edit', onPressed: onEdit)],
            ],
          ),
          const Gap(12),
          child,
        ],
      ),
    ),
  );
}
