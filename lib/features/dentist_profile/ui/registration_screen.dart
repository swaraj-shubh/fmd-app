import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import 'registration_form.dart';

/// B8 on its own page ("Edit registration" from Home and My profile).
class RegistrationScreen extends ConsumerWidget {
  const RegistrationScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dp = ref.watch(sessionProvider).value?.dentistProfile;
    return PushedPage(
      title: 'Registration',
      children: [
        RegistrationForm(
          dp: dp,
          onSaved: () {
            // A verified dentist's change needs the new certificate: on to verification.
            if (ref.read(sessionProvider).value?.dentistProfile?.pendingRegistration != null) {
              return context.go('/verify');
            }
            toast(context, 'Registration saved.');
            context.canPop() ? context.pop() : context.go('/profile');
          },
        ),
        const Gap(10),
        Btn.small('Cancel', onPressed: () => context.canPop() ? context.pop() : context.go('/profile')),
      ],
    );
  }
}
