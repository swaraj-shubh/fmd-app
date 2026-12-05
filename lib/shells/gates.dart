import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/config.dart';
import '../app/theme/tokens.dart';
import '../core/models/me.dart';
import '../core/widgets/ui.dart';

/// The two sister apps. FMD One holds no Clinic OS or Scholar content: anything about them opens this sheet.
enum SisterApp {
  clinicOs(
    'FMD Clinic OS',
    'building',
    'Calendar, patients, tasks, staff and billing for your clinic live in the FMD Clinic OS app.',
  ),
  scholar('FMD Scholar', 'graduation', 'Notes, flashcards, quizzes and viva practice live in the FMD Scholar app.');

  const SisterApp(this.title, this.icon, this.about);
  final String title, icon, about;
  String get url => this == clinicOs ? Config.clinicOsUrl : Config.scholarUrl;
}

/// "Get the app": the link opens the installed app, or its page to install it.
Future<void> showGetApp(BuildContext context, SisterApp app) => _sheet(
  context,
  icon: app.icon,
  title: 'Get ${app.title}',
  body: '${app.about} Install it to continue.',
  action: 'Get ${app.title}',
  onAction: (sheet) async {
    final ok = await launchUrl(Uri.parse(app.url), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (sheet.mounted) {
      Navigator.pop(sheet);
      if (!ok) toast(sheet, "Couldn't open it. Check your connection and try again.");
    }
  },
);

/// Posting, job listings and other management are for dentists whose registration is verified. True when [me] may;
/// otherwise says what to do first and returns false.
bool requireVerified(BuildContext context, Me? me, String what) {
  if (me?.canManage ?? false) return true;
  final dentist = me?.isDentist ?? false;
  _sheet(
    context,
    icon: 'shield',
    title: dentist ? 'Complete your verification first' : 'For verified dentists',
    body: dentist ? 'You can $what once your dentist registration is verified.' : 'Only verified dentists can $what.',
    action: dentist ? 'Go to verification' : 'Got it',
    onAction: (sheet) {
      Navigator.pop(sheet);
      if (dentist) context.go('/verify');
    },
  );
  return false;
}

Future<void> _sheet(
  BuildContext context, {
  required String icon,
  required String title,
  required String body,
  required String action,
  required void Function(BuildContext sheet) onAction,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  showDragHandle: true,
  builder: (sheet) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: T.soft, borderRadius: BorderRadius.circular(T.radiusSm)),
            alignment: Alignment.center,
            child: FmdIcon(icon, size: 22, color: T.accent),
          ),
          const Gap(14),
          Text(title, style: T.title.copyWith(fontSize: 22)),
          const Gap(8),
          Text(body, style: T.bodyMuted),
          const Gap(18),
          Btn(action, onPressed: () => onAction(sheet)),
        ],
      ),
    ),
  ),
);
