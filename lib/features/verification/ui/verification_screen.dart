import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/format.dart';
import '../../../core/models/json.dart';
import '../../../core/models/me.dart';
import '../../../core/models/verification.dart';
import '../../../core/reference.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/state.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../auth/ui/auth_screens.dart' show fillOut;
import '../../dentist_profile/ui/registration_form.dart';
import '../data/verification_repository.dart';
import 'upload_slot.dart';

/// The wizard's steps and which server requirements belong to each (VerificationFlow.tsx).
const steps = [
  (
    label: 'Registration',
    hint: 'Council, number and certificate',
    reqs: ['registration', 'registration_certificate', 'renewal_receipt', 'name_change_proof'],
  ),
  (label: 'Degrees', hint: 'BDS, MDS and certificates', reqs: ['bds', 'degree_certificates', 'degree_years']),
  (label: 'Identity', hint: 'Photo ID', reqs: ['identity']),
  (label: 'Review & submit', hint: 'Check and send', reqs: <String>[]),
];

List<Requirement> stepReqs(VerificationState v, int i) =>
    v.requirements.where((r) => steps[i].reqs.contains(r.key)).toList();
bool stepDone(VerificationState v, int i) => stepReqs(v, i).every((r) => r.done);

/// The furthest step you may open: you can revisit steps but not skip past the first unfinished one.
int reachableStep(VerificationState v) {
  for (var i = 0; i < 3; i++) {
    if (!stepDone(v, i)) return i;
  }
  return 3;
}

/// B10 Verification.
class VerificationScreen extends ConsumerWidget {
  const VerificationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).value;
    final dp = me?.dentistProfile;
    if (me == null || dp == null) return const SizedBox.shrink();
    final v = ref.watch(verificationProvider);
    final welcome = dp.verificationStatus == 'unverified';
    return TabPage(
      onRefresh: () async {
        ref.invalidate(verificationProvider);
        await ref.read(sessionProvider.notifier).reload();
      },
      children: [
        if (welcome) ...[
          Heading(
            'Complete your dentist verification',
            sub:
                'Welcome, ${me.firstName}. Before patients can find and book you, our team confirms your registration '
                'with your State Dental Council. Four steps, about 10 minutes, and your progress is saved as you go.',
          ),
          Text(
            'Keep ready: your council registration certificate, BDS (and any MDS) certificate, and one photo ID '
            '(masked Aadhaar, PAN, voter ID, passport or driving licence).',
            style: T.small,
          ),
          const Gap(18),
        ] else
          const Heading('Dentist verification'),
        v.when(
          loading: () => const SkeletonList(count: 3, height: 110),
          error: (e, _) => ErrorView(e, onRetry: () => ref.invalidate(verificationProvider)),
          data: (v) => _Body(v: v, me: me, dp: dp),
        ),
      ],
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.v, required this.me, required this.dp});
  final VerificationState v;
  final Me me;
  final DentistProfile dp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = v.vcase;
    // Verified before applications were kept: nothing to fill in, only a re-check by choice.
    if (c == null && dp.verified) {
      return CardBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("You're verified", style: T.cardTitle),
            const Gap(6),
            Text(
              'Your registration with the ${dp.councilName ?? 'State Dental Council'} is confirmed.',
              style: T.bodyMuted,
            ),
            const Gap(10),
            ..._recheck(ref),
          ],
        ),
      );
    }
    if (c == null) {
      return CardBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Start your application', style: T.h3),
            const Gap(6),
            Text('Four short steps, about 10 minutes.', style: T.bodyMuted),
            const Gap(14),
            _Action(
              'Start verification',
              busy: 'Starting…',
              run: () => ref.read(verificationProvider.notifier).start(),
            ),
          ],
        ),
      );
    }
    switch (c.status) {
      case 'rejected':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Decision(c),
            const Gap(12),
            CardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Apply again', style: T.h3),
                  const Gap(6),
                  Text(
                    'A new application has the same four short steps. Your progress is saved, so you can stop and come back '
                    'from any device.',
                    style: T.bodyMuted,
                  ),
                  const Gap(10),
                  for (final (i, s) in steps.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text.rich(
                        TextSpan(
                          style: T.bodyMuted,
                          children: [
                            TextSpan(
                              text: '${i + 1}. ${s.label}',
                              style: const TextStyle(color: T.fg, fontWeight: FontWeight.w700),
                            ),
                            TextSpan(text: ' · ${s.hint}'),
                          ],
                        ),
                      ),
                    ),
                  const Gap(10),
                  const Eyebrow('Keep these ready'),
                  const Gap(6),
                  for (final t in const [
                    'Your State Dental Council registration certificate',
                    'Your BDS degree certificate',
                    'An MDS certificate for each specialty you want shown',
                    'One photo ID: masked Aadhaar, PAN, voter ID, passport or driving licence',
                  ])
                    Text('•  $t', style: T.bodyMuted),
                  const Gap(10),
                  Text(
                    "Why we ask: patients only see the verified badge once our team has confirmed these, so they can trust "
                    "who they're booking.",
                    style: T.small,
                  ),
                ],
              ),
            ),
            const Gap(14),
            _Action(
              'Start a new application',
              busy: 'Starting…',
              primary: true,
              run: () => ref.read(verificationProvider.notifier).start(),
            ),
          ],
        );
      case 'approved':
        return CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("You're verified", style: T.cardTitle),
              const Gap(6),
              Text('Patients can now see what we confirmed on your profile.', style: T.bodyMuted),
              const Gap(10),
              for (final q in c.qualifications.where((q) => q.verified)) _ReqLine(done: true, label: q.title),
              const Gap(10),
              ..._recheck(ref),
            ],
          ),
        );
      case 'submitted' || 'in_review':
        return Column(
          children: [
            CardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Your documents are with our team', style: T.cardTitle),
                  const Gap(6),
                  Text(
                    '${c.submittedAt != null ? 'Submitted on ${fmtDateIso(c.submittedAt!)}. ' : ''}Reviews usually finish within 2 working days.',
                    style: T.bodyMuted,
                  ),
                  const Gap(6),
                  Text(
                    "You'll see the decision here and on your dashboard. You can keep using FMD as normal.",
                    style: T.bodyMuted,
                  ),
                ],
              ),
            ),
            const Gap(12),
            CardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('While you wait: complete your profile', style: T.h3),
                  const Gap(6),
                  Text(
                    "Add an About section, the treatments you offer, your experience and languages. Patients see it once you're verified.",
                    style: T.bodyMuted,
                  ),
                  const Gap(12),
                  Btn.small('Complete your profile', onPressed: () => context.go('/profile')),
                ],
              ),
            ),
          ],
        );
      default: // draft, needs_info
        return _Wizard(v: v, me: me, dp: dp);
    }
  }
}

List<Widget> _recheck(WidgetRef ref) => [
  Text(
    'Got a new specialty or renewed your registration? Send it for review. Your current badge stays while we check.',
    style: T.bodyMuted,
  ),
  const Gap(14),
  _Action(
    'Add a specialty or update documents',
    busy: 'Starting…',
    run: () => ref.read(verificationProvider.notifier).start(),
  ),
];

class _Decision extends StatelessWidget {
  const _Decision(this.c);
  final VCase c;
  @override
  Widget build(BuildContext context) {
    final needs = c.status == 'needs_info';
    final note = c.decisionNote ?? rules.rejectReasons[c.decisionCode];
    return Semantics(
      liveRegion: true,
      child: CardBox(
        edge: needs ? T.warning : T.error,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(needs ? 'We need one more thing' : "We couldn't verify these details", style: T.h3),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(note, style: T.body),
              ),
            if (needs)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Make that change in the steps below, then submit again. Everything else is saved.',
                  style: T.small,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReqLine extends StatelessWidget {
  const _ReqLine({required this.done, required this.label});
  final bool done;
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            done ? '✓' : '!',
            style: TextStyle(color: done ? T.ok : T.warning, fontWeight: FontWeight.w800),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: label,
                style: T.body,
                children: [if (!done) TextSpan(text: ' (still needed)', style: T.small)],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A button whose errors show under it (the API's message).
class _Action extends StatefulWidget {
  const _Action(this.label, {required this.busy, required this.run, this.primary = false});
  final String label, busy;
  final Future<void> Function() run;
  final bool primary;
  @override
  State<_Action> createState() => _ActionState();
}

class _ActionState extends State<_Action> {
  String? _error;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ErrorBox(_error),
      Btn(
        widget.label,
        busyLabel: widget.busy,
        small: !widget.primary,
        kind: BtnKind.primary,
        onPressed: () async {
          setState(() => _error = null);
          try {
            await widget.run();
          } catch (e) {
            if (mounted) setState(() => _error = ApiError.from(e).message);
          }
        },
      ),
    ],
  );
}

// ───────────────────────────── the wizard ─────────────────────────────

class _Wizard extends ConsumerStatefulWidget {
  const _Wizard({required this.v, required this.me, required this.dp});
  final VerificationState v;
  final Me me;
  final DentistProfile dp;
  @override
  ConsumerState<_Wizard> createState() => _WizardState();
}

class _WizardState extends ConsumerState<_Wizard> {
  int? _step;
  String? _error;

  VerificationState get v => widget.v;

  @override
  Widget build(BuildContext context) {
    final reachable = reachableStep(v);
    final step = (_step == null || _step! > reachable) ? reachable : _step!;
    final finished = [0, 1, 2].where((i) => stepDone(v, i)).length;
    final missing = stepReqs(v, step).where((r) => !r.done).toList();
    void go(int i) => setState(() {
      _step = i;
      _error = null;
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (v.status == 'needs_info') ...[_Decision(v.vcase!), const Gap(14)],
        // Stepper
        Semantics(
          label: 'Step ${step + 1} of 4, ${steps[step].label}. $finished of 3 steps complete.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Step ${step + 1} of 4', style: T.small),
              const Gap(2),
              Text(steps[step].label, style: T.h3.copyWith(fontSize: 17)),
              const Gap(10),
              Row(
                children: [
                  for (var i = 0; i < 4; i++)
                    Expanded(
                      child: Semantics(
                        button: i <= reachable,
                        label: steps[i].label,
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: i <= reachable ? () => go(i) : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 3),
                            child: Container(
                              height: 6,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(9),
                                color: i == step
                                    ? T.accent
                                    : (i < 3 && stepDone(v, i))
                                    ? T.ok
                                    : T.surface2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Text('$finished of 3 steps complete', style: T.small),
            ],
          ),
        ),
        const Gap(16),
        switch (step) {
          0 => _RegistrationStep(v: v, dp: widget.dp),
          1 => _DegreesStep(v: v, dp: widget.dp),
          2 => _IdentityStep(v: v),
          _ => _ReviewStep(v: v, onEdit: go),
        },
        if (step < 3) ...[
          const Gap(16),
          ErrorBox(_error),
          if (missing.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('To continue: ${missing.map((r) => r.label.toLowerCase()).join(', ')}', style: T.small),
            ),
          SizedBox(
            width: double.infinity,
            // Wraps instead of overflowing on a narrow phone or with large text.
            child: Wrap(
              alignment: step > 0 ? WrapAlignment.spaceBetween : WrapAlignment.end,
              runSpacing: 10,
              children: [
                if (step > 0) Btn.small('Back', onPressed: () => go(step - 1)),
                Btn.small(
                  'Continue to ${steps[step + 1].label.toLowerCase()}',
                  kind: BtnKind.primary,
                  onPressed: stepDone(v, step) ? () => go(step + 1) : null,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

Widget _heading(String title, String hint) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: T.cardTitle),
      const Gap(4),
      Text(hint, style: T.small),
    ],
  ),
);

Widget _sub(int n, String title, bool complete, Widget child) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: CardBox(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(color: complete ? T.tint(T.ok) : T.surface2, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: complete
              ? const FmdIcon('check', size: 14, color: T.ok)
              : Text(
                  '$n',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: T.muted),
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: T.h3),
              const Gap(8),
              child,
            ],
          ),
        ),
      ],
    ),
  ),
);

// Step 1 ──────────────────────────────────────────────────────────

class _RegistrationStep extends ConsumerWidget {
  const _RegistrationStep({required this.v, required this.dp});
  final VerificationState v;
  final DentistProfile dp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = v.vcase!;
    bool has(String k) => v.requirements.where((r) => r.key == k).every((r) => r.done);
    final showRenewal = !has('renewal_receipt') || c.doc('renewal_receipt') != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          'Your council registration',
          'Patients only see a “Registration verified” badge after our team confirms this with your State Dental Council.',
        ),
        _sub(
          1,
          'Council, registration number and year',
          dp.hasRegistration,
          dp.hasRegistration
              ? Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(dp.councilName ?? '', style: T.body),
                          Text(
                            'Registration no. ${dp.registrationNo} · registered ${dp.registrationYear}',
                            style: T.small,
                          ),
                          if (dp.pendingRegistration case final p?)
                            Text(
                              'New: ${p.number}${p.year == null ? '' : ' · registered ${p.year}'}, waiting for FMD',
                              style: T.small.copyWith(color: T.warning),
                            ),
                        ],
                      ),
                    ),
                    if (v.canEdit) LinkText('Change', onTap: () => context.push('/profile/registration')),
                  ],
                )
              : RegistrationForm(dp: dp, onSaved: () => ref.invalidate(verificationProvider)),
        ),
        if (dp.hasRegistration) ...[
          _sub(2, 'Registration details', true, _CaseDetails(c: c, enabled: v.canEdit)),
          _sub(
            3,
            'Upload your certificate',
            has('registration_certificate') && has('renewal_receipt') && has('name_change_proof'),
            Column(
              children: [
                UploadSlot(
                  kind: 'registration_certificate',
                  label: 'Registration certificate',
                  hint: 'A clear photo of the whole certificate, or the PDF your council issued.',
                  doc: c.doc('registration_certificate'),
                  enabled: v.canEdit,
                ),
                if (showRenewal)
                  UploadSlot(
                    kind: 'renewal_receipt',
                    label: 'Renewal receipt',
                    hint: "Your registration's valid-until date has passed. Upload the council's renewal receipt.",
                    doc: c.doc('renewal_receipt'),
                    enabled: v.canEdit,
                  ),
                if (c.nameDiffers)
                  UploadSlot(
                    kind: 'name_change_proof',
                    label: 'Proof of name change',
                    hint: 'Marriage certificate, gazette notification or similar.',
                    doc: c.doc('name_change_proof'),
                    enabled: v.canEdit,
                  ),
              ],
            ),
          ),
        ] else
          Text("Next you'll add a few registration details and upload your certificate.", style: T.small),
      ],
    );
  }
}

/// Registration details, saved automatically when a field is left.
class _CaseDetails extends ConsumerStatefulWidget {
  const _CaseDetails({required this.c, required this.enabled});
  final VCase c;
  final bool enabled;
  @override
  ConsumerState<_CaseDetails> createState() => _CaseDetailsState();
}

class _CaseDetailsState extends ConsumerState<_CaseDetails> {
  late String _type = widget.c.registrationType;
  late String? _until = widget.c.registrationValidUntil;
  late final _hpr = TextEditingController(text: widget.c.hprId ?? '');
  late final _dci = TextEditingController(text: widget.c.dciId ?? '');
  late bool _differs = widget.c.nameDiffers;
  late final _name = TextEditingController(text: widget.c.nameOnDocuments ?? '');
  String _status = 'idle'; // idle | dirty | saving | saved
  String? _error;

  static const _text = {
    'idle': 'Changes save automatically.',
    'dirty': 'Unsaved changes. They save when you leave the field.',
    'saving': 'Saving…',
    'saved': '✓ Saved',
  };

  @override
  void dispose() {
    for (final c in [_hpr, _dci, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  void _dirty() => setState(() => _status = 'dirty');

  Future<void> _save() async {
    final name = _name.text.trim();
    if (_differs && name.isEmpty) return; // show the name field; save once it's typed
    setState(() {
      _status = 'saving';
      _error = null;
    });
    try {
      await ref.read(verificationProvider.notifier).updateCase(<String, dynamic>{
        'registration_type': _type,
        'registration_valid_until': _until,
        'hpr_id': _hpr.text.trim().isEmpty ? null : _hpr.text.trim(),
        'dci_id': _dci.text.trim().isEmpty ? null : _dci.text.trim(),
        'name_differs': _differs,
        'name_on_documents': _differs ? name : null,
      });
      if (mounted) setState(() => _status = 'saved');
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = 'dirty';
          _error = ApiError.from(e).message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.enabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectField<String>(
          label: 'Registration type',
          items: const {'permanent': 'Permanent', 'provisional': 'Provisional (internship)'},
          value: _type,
          onChanged: on
              ? (v) {
                  setState(() => _type = v ?? 'permanent');
                  _save();
                }
              : null,
        ),
        FieldLabel('Valid until', optional: true, optionalText: '(if printed)'),
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            children: [
              Expanded(
                child: Btn.small(
                  _until == null ? 'Not set' : DateFormat('d MMM y').format(DateTime.parse(_until!)),
                  icon: 'cal',
                  expand: true,
                  onPressed: !on
                      ? null
                      : () async {
                          final d = await showDatePicker(
                            context: context,
                            firstDate: DateTime(1950),
                            lastDate: DateTime(DateTime.now().year + 30),
                            initialDate: _until != null ? DateTime.parse(_until!) : DateTime.now(),
                          );
                          if (d == null) return;
                          setState(() => _until = DateFormat('yyyy-MM-dd').format(d));
                          _save();
                        },
                ),
              ),
              if (_until != null && on)
                LinkText(
                  '  Clear',
                  onTap: () {
                    setState(() => _until = null);
                    _save();
                  },
                ),
            ],
          ),
        ),
        Field(
          label: 'HPR ID',
          optional: true,
          controller: _hpr,
          maxLength: 30,
          enabled: on,
          onChanged: (_) => _dirty(),
          onFocusLost: _save,
        ),
        Text('(optional, speeds up review)', style: T.small),
        const Gap(10),
        Field(
          label: 'DCI ID',
          optional: true,
          controller: _dci,
          maxLength: 30,
          enabled: on,
          onChanged: (_) => _dirty(),
          onFocusLost: _save,
        ),
        CheckRow(
          value: _differs,
          onChanged: (v) {
            if (!on) return;
            setState(() => _differs = v);
            _save();
          },
          label: const Text('My name on my certificates is different from my FMD account name (e.g. after marriage)'),
        ),
        if (_differs)
          Field(
            label: 'Name exactly as on your certificates',
            controller: _name,
            maxLength: 200,
            enabled: on,
            capitalization: TextCapitalization.words,
            onChanged: (_) => _dirty(),
            onFocusLost: _save,
          ),
        ErrorBox(_error),
        Semantics(
          liveRegion: true,
          child: Text(_text[_status]!, style: T.small.copyWith(color: _status == 'saved' ? T.ok : T.muted)),
        ),
      ],
    );
  }
}

// Step 2 ──────────────────────────────────────────────────────────

class _DegreesStep extends ConsumerStatefulWidget {
  const _DegreesStep({required this.v, required this.dp});
  final VerificationState v;
  final DentistProfile dp;
  @override
  ConsumerState<_DegreesStep> createState() => _DegreesStepState();
}

class _DegreesStepState extends ConsumerState<_DegreesStep> {
  String? _editing;

  @override
  Widget build(BuildContext context) {
    final c = widget.v.vcase!;
    final hasBds = c.qualifications.any((q) => q.degree == 'BDS');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          'Your degrees',
          'Add your BDS, and an MDS for each specialty you want shown. A specialty appears on your profile only after we verify its MDS certificate.',
        ),
        if (c.qualifications.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text("Start with your BDS. You'll upload its certificate once it's added.", style: T.small),
          ),
        for (final q in c.qualifications)
          Padding(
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
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(q.title, style: T.h3),
                                q.carriedOver
                                    ? const Pill('Verified earlier', color: T.ok)
                                    : c.doc('degree_certificate', q.id) != null
                                    ? const Pill('Certificate added', color: T.ok)
                                    : const Pill('Certificate needed', color: T.warning),
                              ],
                            ),
                            const Gap(3),
                            Text('${q.university}, passed ${q.year}', style: T.small),
                            if (q.carriedOver)
                              Text(
                                'Already on your profile from your last verification. No new certificate needed.',
                                style: T.small,
                              ),
                          ],
                        ),
                      ),
                      if (!q.carriedOver && _editing != q.id && widget.v.canEdit)
                        Column(
                          children: [
                            LinkText('Edit', onTap: () => setState(() => _editing = q.id)),
                            LinkText(
                              'Remove',
                              onTap: () async {
                                try {
                                  await ref.read(verificationProvider.notifier).removeQualification(q.id);
                                } catch (e) {
                                  if (context.mounted) toast(context, ApiError.from(e).message);
                                }
                              },
                            ),
                          ],
                        ),
                    ],
                  ),
                  if (_editing == q.id)
                    _QualForm(c: c, dp: widget.dp, existing: q, onDone: () => setState(() => _editing = null)),
                  if (!q.carriedOver)
                    UploadSlot(
                      kind: 'degree_certificate',
                      label: '${q.degree} degree certificate',
                      hint: 'The final degree certificate, not a mark sheet.',
                      qualificationId: q.id,
                      doc: c.doc('degree_certificate', q.id),
                      enabled: widget.v.canEdit,
                    ),
                ],
              ),
            ),
          ),
        if (widget.v.canEdit)
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(hasBds ? 'Add an MDS (optional)' : 'Add your BDS', style: T.h3),
                const Gap(10),
                _QualForm(key: ValueKey('add-${c.qualifications.length}'), c: c, dp: widget.dp, onDone: () {}),
              ],
            ),
          ),
      ],
    );
  }
}

/// Add or edit a degree. Client checks mirror the server (schemas/verification.py), then the server decides.
class _QualForm extends ConsumerStatefulWidget {
  const _QualForm({super.key, required this.c, required this.dp, this.existing, required this.onDone});
  final VCase c;
  final DentistProfile dp;
  final Qualification? existing;
  final VoidCallback onDone;
  @override
  ConsumerState<_QualForm> createState() => _QualFormState();
}

class _QualFormState extends ConsumerState<_QualForm> {
  late String _degree =
      widget.existing?.degree ?? (widget.c.qualifications.any((q) => q.degree == 'BDS') ? 'MDS' : 'BDS');
  late String? _specialty = widget.existing?.specialty;
  late final _college = TextEditingController(text: widget.existing?.university ?? '');
  late final _year = TextEditingController(text: widget.existing?.year.toString() ?? '');
  String? _error;

  @override
  void dispose() {
    _college.dispose();
    _year.dispose();
    super.dispose();
  }

  String? _problem() {
    final year = int.tryParse(_year.text.trim());
    if (_degree == 'MDS' && _specialty == null) return 'Choose the specialty of your MDS';
    if (_college.text.trim().isEmpty) return fillOut('College');
    if (rules.cleanCollege(_college.text).length < 2) return 'Enter the name of your college';
    if (year == null) return fillOut('Year of passing');
    if (year < 1950) return 'Value must be greater than or equal to 1950.';
    if (year > DateTime.now().year) return "The year of passing can't be in the future";
    final others = widget.c.qualifications.where((q) => q.id != widget.existing?.id);
    if (others.any((q) => q.degree == _degree && q.specialty == (_degree == 'MDS' ? _specialty : null))) {
      return "You've already added this degree.";
    }
    List<J> asMaps(Iterable<Qualification> qs) => [
      for (final q in qs) {'degree': q.degree, 'year': q.year},
    ];
    final before = rules
        .yearProblems(asMaps(widget.c.qualifications), widget.dp.registrationYear, widget.c.registrationType)
        .toSet();
    final after = rules.yearProblems(
      [
        ...asMaps(others),
        {'degree': _degree, 'year': year},
      ],
      widget.dp.registrationYear,
      widget.c.registrationType,
    );
    return after.where((p) => !before.contains(p)).firstOrNull;
  }

  Future<void> _save() async {
    final problem = _problem();
    if (problem != null) return setState(() => _error = problem);
    setState(() => _error = null);
    final body = <String, dynamic>{
      'specialty': _degree == 'MDS' ? _specialty : null,
      'university': rules.cleanCollege(_college.text),
      'year': int.parse(_year.text.trim()),
    };
    final n = ref.read(verificationProvider.notifier);
    try {
      widget.existing == null
          ? await n.addQualification({'degree': _degree, ...body})
          : await n.updateQualification(widget.existing!.id, body);
      widget.onDone();
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final specialties = ref.watch(specialtiesProvider).value ?? const {};
    final q = _college.text.trim();
    final suggestions = q.length >= 2 ? ref.watch(collegeSearchProvider(q)).value ?? const [] : const <String>[];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.existing == null)
            SelectField<String>(
              label: 'Degree',
              items: const {'BDS': 'BDS', 'MDS': 'MDS'},
              value: _degree,
              onChanged: (v) => setState(() => _degree = v ?? 'BDS'),
            ),
          if (_degree == 'MDS')
            SelectField<String>(
              label: 'Specialty',
              items: specialties,
              value: _specialty,
              hint: 'Choose your MDS specialty',
              onChanged: (v) => setState(() => _specialty = v),
            ),
          Field(
            label: 'College',
            controller: _college,
            maxLength: 200,
            hint: 'As written on your certificate',
            onChanged: (_) => setState(() {}),
          ),
          if (suggestions.isNotEmpty && !suggestions.contains(q))
            Transform.translate(
              offset: const Offset(0, -8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in suggestions)
                    ActionChip(
                      label: Text(s, style: const TextStyle(fontSize: 12)),
                      backgroundColor: T.surface2,
                      side: BorderSide.none,
                      onPressed: () => setState(() => _college.text = s),
                    ),
                ],
              ),
            ),
          Field(
            label: 'Year of passing',
            controller: _year,
            hint: 'As on your certificate',
            keyboard: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          ),
          ErrorBox(_error),
          Row(
            children: [
              Btn.small(
                widget.existing == null ? 'Add degree' : 'Save',
                busyLabel: widget.existing == null ? 'Adding…' : 'Saving…',
                onPressed: _save,
              ),
              if (widget.existing != null) LinkText('  Cancel', onTap: widget.onDone),
            ],
          ),
        ],
      ),
    );
  }
}

// Step 3 ──────────────────────────────────────────────────────────

class _IdentityStep extends ConsumerWidget {
  const _IdentityStep({required this.v});
  final VerificationState v;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(verificationProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading("Confirm it's you", 'Checking your ID protects patients, and you, from someone pretending to be you.'),
        if (v.identityManual)
          _PhotoId(v: v) // production: KYC_PROVIDER=manual
        else ...[
          // An automatic provider (Persona, or "log" in development). Its page returns to the web, so
          // the dentist comes back here and checks again (BLOCKERS.md: app links).
          if (v.identityTestMode)
            const Notice('Test mode: the identity check passes at once.', color: T.warning, icon: 'alert'),
          for (final r in stepReqs(v, 2)) _ReqLine(done: r.done, label: r.label),
          if (!v.done('identity') && v.canEdit) ...[
            const Gap(8),
            _Action(
              'Start identity check',
              busy: 'Starting…',
              run: () async {
                final url = await n.startIdentity();
                if (v.identityTestMode) return n.refreshIdentity(); // passed already: there's no page to open
                await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
              },
            ),
            const Gap(8),
            _Action("I've finished: check again", busy: 'Checking…', run: n.refreshIdentity),
            Text('${v.identityAttemptsLeft} attempts left.', style: T.small),
          ],
        ],
      ],
    );
  }
}

/// One photo ID our team compares with the registration by hand (VerificationFlow.tsx PhotoId).
class _PhotoId extends StatefulWidget {
  const _PhotoId({required this.v});
  final VerificationState v;
  @override
  State<_PhotoId> createState() => _PhotoIdState();
}

class _PhotoIdState extends State<_PhotoId> {
  late String? _type = widget.v.vcase!.doc('id_card')?.idType;

  @override
  Widget build(BuildContext context) {
    final doc = widget.v.vcase!.doc('id_card');
    final sent = rules.idTypes[doc?.idType];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Upload a clear photo of one government photo ID. Our team checks that the name and photo match your '
          'registration. No selfie or video call needed.',
          style: T.body,
        ),
        const Gap(8),
        Text(
          "•  Aadhaar: only a masked Aadhaar (first 8 digits hidden), from the UIDAI site or app. We can't accept a full "
          'Aadhaar number.\n'
          '•  The whole card, all four corners, no glare. The front is enough.',
          style: T.bodyMuted,
        ),
        const Gap(14),
        SelectField<String>(
          label: 'Which ID is it?',
          items: rules.idTypes,
          value: _type,
          onChanged: widget.v.canEdit ? (t) => setState(() => _type = t) : null,
        ),
        UploadSlot(
          kind: 'id_card',
          label: sent == null ? 'Photo ID' : 'Photo ID: $sent',
          hint: _type == null ? 'Choose which ID it is first.' : null,
          idType: _type,
          doc: doc,
          enabled: widget.v.canEdit && _type != null,
        ),
        const Gap(10),
        Text(
          "Only FMD's review team sees it, and we delete it 30 days after your verification is approved.",
          style: T.small,
        ),
      ],
    );
  }
}

// Step 4 ──────────────────────────────────────────────────────────

class _ReviewStep extends ConsumerStatefulWidget {
  const _ReviewStep({required this.v, required this.onEdit});
  final VerificationState v;
  final ValueChanged<int> onEdit;
  @override
  ConsumerState<_ReviewStep> createState() => _ReviewStepState();
}

class _ReviewStepState extends ConsumerState<_ReviewStep> {
  bool _consent = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    final ready = v.canSubmit && _consent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          'Review and submit',
          'Check everything is in place. Our team usually finishes within 2 working days, and you can keep using FMD while you wait.',
        ),
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: CardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('${i + 1}. ${steps[i].label}', style: T.h3)),
                      LinkText('Edit', onTap: () => widget.onEdit(i)),
                    ],
                  ),
                  for (final r in stepReqs(v, i)) _ReqLine(done: r.done, label: r.label),
                ],
              ),
            ),
          ),
        CheckRow(
          value: _consent,
          onChanged: (x) => setState(() => _consent = x),
          label: const Text(
            "I agree that FMD may use these documents only to verify my registration and qualifications. Only FMD's "
            'verification team can see them. Certificates are kept while my profile is active, and I can ask for them '
            'to be deleted.',
          ),
        ),
        const Gap(12),
        ErrorBox(_error),
        if (!v.canSubmit)
          Text('Finish the items marked ! to submit.', style: T.small)
        else if (!_consent)
          Text('Tick the consent box to submit.', style: T.small),
        const Gap(10),
        Row(
          children: [
            Btn.small('Back', onPressed: () => widget.onEdit(2)),
            const Spacer(),
            Btn.small(
              'Submit for review',
              kind: BtnKind.primary,
              busyLabel: 'Submitting…',
              onPressed: !ready
                  ? null
                  : () async {
                      setState(() => _error = null);
                      try {
                        await ref.read(verificationProvider.notifier).submit();
                        await ref.read(sessionProvider.notifier).reload(); // status → pending
                      } catch (e) {
                        if (mounted) setState(() => _error = ApiError.from(e).message);
                      }
                    },
            ),
          ],
        ),
      ],
    );
  }
}
