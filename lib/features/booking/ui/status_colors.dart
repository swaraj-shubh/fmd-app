import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';

/// One colour per appointment state, so a list reads at a glance: amber waiting, green confirmed, violet checked in,
/// blue done, red cancelled, grey missed.
Color statusColor(String status) => switch (status) {
  'requested' => T.warning,
  'confirmed' => T.ok,
  'checked_in' => const Color(0xFF9B7BFF),
  'completed' => const Color(0xFF4C9AFF),
  'cancelled' => T.error,
  _ => T.muted,
};
