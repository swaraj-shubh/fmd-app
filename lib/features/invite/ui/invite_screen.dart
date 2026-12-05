import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/models/clinic.dart';
import '../../../core/models/json.dart';
import '../../../core/state.dart';
import '../../../core/widgets/ui.dart';
import '../../auth/ui/auth_screens.dart' show AuthPage;

final invitePreviewProvider = FutureProvider.autoDispose.family<InvitePreview, String>(
  (ref, token) async => InvitePreview.fromJson(await ref.read(apiProvider).get<J>('/invitations/$token')),
);

/// A7: opened from `https://clinic.findmydentist.io/invite/<token>` (an app link).
class InviteScreen extends ConsumerStatefulWidget {
  const InviteScreen(this.token, {super.key});
  final String token;
  @override
  ConsumerState<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends ConsumerState<InviteScreen> {
  String? _error;

  Future<void> _accept() async {
    setState(() => _error = null);
    try {
      await ref.read(apiProvider).post<J>('/invitations/${widget.token}/accept');
      ref.read(pendingInviteProvider.notifier).set(null);
      await ref.read(sessionProvider.notifier).reload();
      if (mounted) context.go('/home');
    } catch (e) {
      setState(() => _error = ApiError.from(e).message);
    }
  }

  void _signInFirst(String path) {
    ref.read(pendingInviteProvider.notifier).set(widget.token);
    context.push(path);
  }

  @override
  Widget build(BuildContext context) {
    final preview = ref.watch(invitePreviewProvider(widget.token));
    final me = ref.watch(sessionProvider).value;
    return AuthPage(
      back: true,
      onBack: () {
        ref.read(pendingInviteProvider.notifier).set(null);
        context.canPop() ? context.pop() : context.go('/welcome');
      },
      children: [
        Text.rich(
          TextSpan(
            text: 'FindMyDentist ',
            style: T.h3,
            children: [
              TextSpan(
                text: 'Clinic OS',
                style: T.h3.copyWith(color: T.accent),
              ),
            ],
          ),
        ),
        const Gap(16),
        ...preview.when(
          loading: () => [const Skeleton(height: 32, width: 220), const Gap(12), const Skeleton(height: 18)],
          error: (e, _) => ApiError.from(e).notFound
              ? [
                  Text('Invite not valid', style: T.title),
                  const Gap(8),
                  Text(
                    'This invite link is invalid, already used, or expired. Ask the clinic for a new one.',
                    style: T.bodyMuted,
                  ),
                ]
              : [ErrorView(e, onRetry: () => ref.invalidate(invitePreviewProvider(widget.token)))],
          data: (p) => [
            Semantics(header: true, child: Text('Join ${p.clinicName}', style: T.title)),
            const Gap(8),
            Text.rich(
              TextSpan(
                style: T.bodyMuted,
                children: [
                  TextSpan(text: '${p.clinicCity} · invited as '),
                  TextSpan(
                    text: roleLabels[p.role] ?? p.role,
                    style: const TextStyle(color: T.fg, fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: ' · sent to ${p.emailHint}'),
                ],
              ),
            ),
            const Gap(22),
            if (me == null) ...[
              Btn('Sign in to accept', onPressed: () => _signInFirst('/login')),
              const Gap(10),
              Btn.secondary('Create account', onPressed: () => _signInFirst('/register')),
            ] else ...[
              Text.rich(
                TextSpan(
                  text: 'Signed in as ',
                  style: T.bodyMuted,
                  children: [
                    TextSpan(
                      text: me.phone,
                      style: const TextStyle(color: T.fg, fontWeight: FontWeight.w700),
                    ),
                    const TextSpan(text: '.'),
                  ],
                ),
              ),
              const Gap(14),
              ErrorBox(_error),
              Btn('Accept invite', busyLabel: 'Joining…', onPressed: _accept),
            ],
          ],
        ),
      ],
    );
  }
}
