import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/widgets/ui.dart' show toast;

/// Clinic desk work and study live in their own apps (FMD Clinic OS, FMD Scholar). FMD One only hands off: the
/// link opens the installed app, or its web page when it isn't installed.
Future<void> openSisterApp(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) toast(context, "Couldn't open it. Check your connection and try again.");
}
