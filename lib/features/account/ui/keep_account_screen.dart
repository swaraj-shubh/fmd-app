import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/format.dart';
import '../../../core/state.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../auth/ui/auth_screens.dart' show AuthPage;
import '../data/account_repository.dart';

/// Shown instead of every page while the account waits to be deleted (KeepAccount.tsx).
class KeepAccountScreen extends ConsumerStatefulWidget {
  const KeepAccountScreen({super.key});
  @override
  ConsumerState<KeepAccountScreen> createState() => _KeepAccountScreenState();
}

class _KeepAccountScreenState extends ConsumerState<KeepAccountScreen> {
  String? _error;

  Future<void> _keep() async {
    setState(() => _error = null);
    try {
      await ref.read(accountRepoProvider).keepAccount();
      await ref.read(sessionProvider.notifier).reload(); // the router then opens Home
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(sessionProvider).value?.deletionScheduledFor;
    return AuthPage(
      children: [
        Heading(
          'Your account is being deleted',
          sub:
              "We'll delete it${on == null ? '' : ' on ${fmtDateIso(on)}'}. Until then you can keep it, and everything "
              'stays as it was. You were signed out on your other devices.',
        ),
        Text(
          "After that date your account can't be brought back, but you can create a new one with the same mobile number.",
          style: T.bodyMuted,
        ),
        const Gap(18),
        ErrorBox(_error),
        Btn('Keep my account', busyLabel: 'Keeping…', onPressed: _keep),
        const Gap(10),
        Btn.secondary('Log out', onPressed: () => ref.read(sessionProvider.notifier).signOut()),
      ],
    );
  }
}
