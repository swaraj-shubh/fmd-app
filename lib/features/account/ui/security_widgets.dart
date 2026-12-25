import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/format.dart';
import '../../../core/models/me.dart';
import '../../../core/rules/rules.dart' as rules;
import '../../../core/state.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../auth/ui/auth_screens.dart' show fillOut;
import '../../auth/ui/code_screen.dart';
import '../data/account_repository.dart';

/// Email settings (client/shared EmailSettings.tsx). Also C1 and C6 in Clinic OS.
class EmailSettings extends ConsumerStatefulWidget {
  const EmailSettings({super.key});
  @override
  ConsumerState<EmailSettings> createState() => _EmailSettingsState();
}

class _EmailSettingsState extends ConsumerState<EmailSettings> {
  final _email = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  AccountRepository get _repo => ref.read(accountRepoProvider);
  Future<void> _reload() => ref.read(sessionProvider.notifier).reload();

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _error = null);
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  Future<void> _verifyCode(String addr) async {
    if (!mounted) return;
    final ok = await CodeScreen.open(
      context,
      title: 'Verify your email',
      sentTo: addr,
      button: 'Verify email',
      onResend: () => _repo.addEmail(addr),
      onSubmit: _repo.verifyEmail,
    );
    await _reload();
    if (ok && mounted) toast(context, 'Email verified.');
  }

  Future<void> _add() async {
    final addr = _email.text.trim().toLowerCase();
    final problem = rules.emailProblem(addr);
    if (problem != null) return setState(() => _error = problem);
    await _run(() async {
      await _repo.addEmail(addr);
      _email.clear();
      await _reload();
      await _verifyCode(addr);
    });
  }

  Future<void> _change() => _run(() async {
    await _repo.startEmailChange();
    if (!mounted) return;
    String? stepUp;
    // The phone code isn't checked here: it goes with the new email (POST /me/email otp_code).
    final ok = await CodeScreen.open(
      context,
      title: 'Confirm your identity',
      sentTo: 'your mobile',
      button: 'Continue',
      onResend: _repo.startEmailChange,
      onSubmit: (code) async => stepUp = code,
    );
    if (!ok || stepUp == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _NewEmailScreen(stepUp!)));
  });

  Future<void> _remove() => _run(() async {
    await _repo.startEmailRemoval();
    if (!mounted) return;
    await CodeScreen.open(
      context,
      title: 'Confirm email removal',
      sentTo: 'your mobile',
      button: 'Remove email',
      onResend: _repo.startEmailRemoval,
      onSubmit: _repo.removeEmail,
    );
    await _reload();
  });

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value!;
    if (me.email == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Add an email to sign in with it and receive login codes by email.', style: T.bodyMuted),
          const Gap(10),
          Field(
            label: 'Email',
            controller: _email,
            hint: 'you@example.com',
            keyboard: TextInputType.emailAddress,
            maxLength: 320,
            autofill: const [AutofillHints.email],
          ),
          ErrorBox(_error),
          Btn.small('Add email', kind: BtnKind.primary, busyLabel: 'Sending…', onPressed: _add),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(me.email!, style: T.body.copyWith(fontWeight: FontWeight.w700)),
            me.emailVerified ? const Pill('Verified', color: T.ok) : const Pill('Unverified', color: T.warning),
          ],
        ),
        const Gap(6),
        ErrorBox(_error),
        Wrap(
          spacing: 16,
          children: [
            if (!me.emailVerified)
              LinkText(
                'Verify now',
                onTap: () => _run(() async {
                  await _repo.addEmail(me.email!);
                  await _verifyCode(me.email!);
                }),
              ),
            if (me.emailVerified) LinkText('Change', onTap: _change),
            LinkText('Remove', onTap: _remove),
          ],
        ),
      ],
    );
  }
}

class _NewEmailScreen extends ConsumerStatefulWidget {
  const _NewEmailScreen(this.stepUp);
  final String stepUp;
  @override
  ConsumerState<_NewEmailScreen> createState() => _NewEmailScreenState();
}

class _NewEmailScreenState extends ConsumerState<_NewEmailScreen> {
  final _email = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final addr = _email.text.trim().toLowerCase();
    final problem = rules.emailProblem(addr);
    if (problem != null) return setState(() => _error = problem);
    final repo = ref.read(accountRepoProvider);
    setState(() => _error = null);
    try {
      await repo.addEmail(addr, stepUpCode: widget.stepUp);
    } catch (e) {
      return setState(() => _error = ApiError.from(e).message);
    }
    if (!mounted) return;
    // The old verified email stays until this code is confirmed.
    final ok = await CodeScreen.open(
      context,
      title: 'Verify your email',
      sentTo: addr,
      button: 'Verify email',
      onResend: () => repo.addEmail(addr),
      onSubmit: repo.verifyEmail,
    );
    await ref.read(sessionProvider.notifier).reload();
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PushedPage(
    title: 'Email',
    children: [
      Field(
        label: 'New email',
        controller: _email,
        keyboard: TextInputType.emailAddress,
        maxLength: 320,
        autofill: const [AutofillHints.email],
      ),
      ErrorBox(_error),
      Row(
        children: [
          Btn.small('Save & verify', kind: BtnKind.primary, busyLabel: 'Sending…', onPressed: _save),
          const SizedBox(width: 8),
          Btn.small('Cancel', onPressed: () => Navigator.of(context).pop()),
        ],
      ),
    ],
  );
}

/// Two-step verification (MfaSettings.tsx).
class MfaSettings extends ConsumerStatefulWidget {
  const MfaSettings({super.key});
  @override
  ConsumerState<MfaSettings> createState() => _MfaSettingsState();
}

class _MfaSettingsState extends ConsumerState<MfaSettings> {
  String? _error;

  Future<void> _on() async {
    final repo = ref.read(accountRepoProvider);
    setState(() => _error = null);
    try {
      await repo.startMfa();
    } catch (e) {
      return setState(() => _error = ApiError.from(e).message);
    }
    if (!mounted) return;
    await CodeScreen.open(
      context,
      title: 'Verify your phone',
      sentTo: 'your mobile',
      button: 'Turn on 2FA',
      onResend: repo.startMfa,
      onSubmit: repo.enableMfa,
    );
    await ref.read(sessionProvider.notifier).reload();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value!;
    if (me.mfaEnabled) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Pill('On', color: T.ok),
              Text('SMS code to your mobile at password login', style: T.bodyMuted),
            ],
          ),
          LinkText(
            'Turn off',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _MfaOffScreen())),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Require a one-time code sent to your mobile each time you sign in with your password.',
          style: T.bodyMuted,
        ),
        const Gap(10),
        ErrorBox(_error),
        Btn.small('Turn on two-factor', kind: BtnKind.primary, busyLabel: 'Sending…', onPressed: _on),
      ],
    );
  }
}

class _MfaOffScreen extends ConsumerStatefulWidget {
  const _MfaOffScreen();
  @override
  ConsumerState<_MfaOffScreen> createState() => _MfaOffScreenState();
}

class _MfaOffScreenState extends ConsumerState<_MfaOffScreen> {
  final _pw = TextEditingController();
  String? _error;
  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  Future<void> _off() async {
    if (_pw.text.isEmpty) return setState(() => _error = fillOut('Current password'));
    setState(() => _error = null);
    try {
      await ref.read(accountRepoProvider).disableMfa(_pw.text);
      await ref.read(sessionProvider.notifier).reload();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) => PushedPage(
    title: 'Two-step verification',
    children: [
      Text('Enter your current password to turn off two-factor authentication.', style: T.bodyMuted),
      const Gap(14),
      PasswordField(controller: _pw, label: 'Current password'),
      ErrorBox(_error),
      Row(
        children: [
          Btn.small('Turn off 2FA', kind: BtnKind.danger, busyLabel: 'Turning off…', onPressed: _off),
          const SizedBox(width: 8),
          Btn.small('Cancel', onPressed: () => Navigator.of(context).pop()),
        ],
      ),
    ],
  );
}

/// Password change (PasswordChangeSettings.tsx).
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});
  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _cur = TextEditingController(), _new = TextEditingController(), _new2 = TextEditingController();
  String? _error;
  @override
  void dispose() {
    for (final c in [_cur, _new, _new2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    for (final (v, l) in [
      (_cur.text, 'Current password'),
      (_new.text, 'New password'),
      (_new2.text, 'Confirm new password'),
    ]) {
      if (v.isEmpty) return setState(() => _error = fillOut(l));
    }
    final problem = rules.passwordProblem(_new.text) ?? (_new2.text != _new.text ? "Passwords don't match" : null);
    if (problem != null) return setState(() => _error = problem);
    setState(() => _error = null);
    try {
      await ref.read(accountRepoProvider).changePassword(_cur.text, _new.text);
      // The server ends every session, this one too (auth_service.change_password): log in again.
      await ref.read(sessionProvider.notifier).endedByServer('Password changed. Log in with your new password.');
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) => PushedPage(
    title: 'Password',
    children: [
      AutofillGroup(
        child: Column(
          children: [
            PasswordField(controller: _cur, label: 'Current password'),
            PasswordField(controller: _new, label: 'New password', checklist: true, newPassword: true),
            PasswordField(controller: _new2, label: 'Confirm new password', newPassword: true),
          ],
        ),
      ),
      ErrorBox(_error),
      Row(
        children: [
          Btn.small('Save password', kind: BtnKind.primary, busyLabel: 'Saving…', onPressed: _save),
          const SizedBox(width: 8),
          Btn.small('Cancel', onPressed: () => Navigator.of(context).pop()),
        ],
      ),
    ],
  );
}

/// "Chrome on Windows" for web sessions, "FMD app on Android 15 (Xiaomi 2307…)" for ours.
String deviceName(String? ua) {
  if (ua == null || ua.isEmpty) return 'Unknown device';
  final app = RegExp(r'^FMD/[\d.]+ \(([^;]+); ([^)]+)\)').firstMatch(ua);
  if (app != null) return 'FMD app on ${app[1]} (${app[2]})';
  final browser = ua.contains('Edg/')
      ? 'Edge'
      : ua.contains('Chrome/')
      ? 'Chrome'
      : ua.contains('Firefox/')
      ? 'Firefox'
      : ua.contains('Safari/')
      ? 'Safari'
      : 'Browser';
  final os = ua.contains('Windows')
      ? 'Windows'
      : ua.contains('Android')
      ? 'Android'
      : RegExp('iPhone|iPad').hasMatch(ua)
      ? 'iOS'
      : ua.contains('Mac OS')
      ? 'macOS'
      : ua.contains('Linux')
      ? 'Linux'
      : '';
  return os.isEmpty ? browser : '$browser on $os';
}

const _method = {'signup': 'Signed up', 'password': 'Password', 'otp': 'OTP', 'mfa': 'Two-factor'};

/// The Security & settings tab (B5).
class SecurityTab extends ConsumerWidget {
  const SecurityTab({super.key, required this.me});
  final Me me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(sessionsProvider);
    final staff = me.isDentist || me.workspaces.isNotEmpty;
    Widget box(String title, String? sub, List<Widget> body) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CardBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle(title, sub: sub),
            ...body,
          ],
        ),
      ),
    );
    return Column(
      children: [
        box('Sign-in details', 'How you sign in to FMD and how we reach you about your account.', [
          Row(
            children: [
              SizedBox(width: 130, child: Text('Mobile number', style: T.bodyMuted)),
              Text(me.phone, style: T.body),
              const SizedBox(width: 8),
              const Pill('Verified', color: T.ok),
            ],
          ),
          const Gap(12),
          const Divider(),
          const Gap(12),
          Text('Email', style: T.h3),
          const Gap(4),
          Text(
            'Used for sign-in codes, security alerts and account recovery. We confirm your mobile before any change.',
            style: T.small,
          ),
          const Gap(10),
          const EmailSettings(),
        ]),
        box('Password', 'Changing your password signs you out on every device, this one included.', [
          Row(
            children: [
              Expanded(child: Text('••••••••', style: T.bodyMuted)),
              LinkText(
                'Change',
                onTap: () async {
                  final done = await Navigator.of(context)
                      .push<bool>(MaterialPageRoute(builder: (_) => const ChangePasswordScreen()));
                  if (done == true && context.mounted) toast(context, 'Password updated.');
                },
              ),
            ],
          ),
        ]),
        box(
          'Two-step verification',
          'Asks for a second code when you sign in with your password.${staff ? ' Strongly recommended for dentists and clinic staff.' : ''}',
          const [MfaSettings()],
        ),
        box("Devices & sessions", "Where you're signed in. Sign out of any device you don't recognise.", [
          ...sessions.when(
            loading: () => [const Skeleton(height: 48), const Gap(8), const Skeleton(height: 48)],
            error: (e, _) => [ErrorView(e, onRetry: () => ref.invalidate(sessionsProvider))],
            data: (list) {
              final sorted = [...list]
                ..sort((a, b) => a.current != b.current ? (a.current ? -1 : 1) : b.lastSeenAt.compareTo(a.lastSeenAt));
              return [
                for (final s in sorted)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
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
                                  Text(deviceName(s.userAgent), style: T.body.copyWith(fontWeight: FontWeight.w600)),
                                  if (s.current) const Pill('This device', color: T.ok),
                                ],
                              ),
                              const Gap(2),
                              Text(
                                '${_method[s.authMethod] ?? s.authMethod} · active ${fmtAgo(s.lastSeenAt)} · signed in ${fmtAgo(s.createdAt)}'
                                '${s.ip != null ? ' · ${s.ip}' : ''}',
                                style: T.small,
                              ),
                            ],
                          ),
                        ),
                        if (!s.current)
                          Btn.small(
                            'Sign out',
                            busyLabel: 'Signing out…',
                            onPressed: () async {
                              try {
                                await ref.read(accountRepoProvider).revokeSession(s.id);
                                ref.invalidate(sessionsProvider);
                              } catch (e) {
                                if (context.mounted) toast(context, ApiError.from(e).message);
                              }
                            },
                          ),
                      ],
                    ),
                  ),
              ];
            },
          ),
          const Gap(8),
          Btn.small(
            'Sign out of all devices',
            kind: BtnKind.danger,
            onPressed: () async {
              final ok = await confirm(
                context,
                title: 'Sign out of all devices',
                body: 'This signs you out here too. Continue?',
                ok: 'Sign out everywhere',
                danger: true,
              );
              if (ok) {
                try {
                  await ref.read(sessionProvider.notifier).signOut(everywhere: true);
                  if (context.mounted) context.go('/welcome');
                } catch (e) {
                  if (context.mounted) toast(context, ApiError.from(e).message);
                }
              }
            },
          ),
        ]),
      ],
    );
  }
}
