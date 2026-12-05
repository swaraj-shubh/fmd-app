import 'package:intl/intl.dart';

/// "29 Nov 2026" (en-IN), as the web's fmtDate.
String fmtDate(DateTime d) => DateFormat('d MMM y').format(d.toLocal());
String fmtDateIso(String iso) => fmtDate(DateTime.parse(iso));

/// "November 2026" for "Member since".
String fmtMonth(DateTime d) => DateFormat('MMMM y').format(d.toLocal());

/// "3 min ago", "2 days ago" for Devices.
/// Posts and moments: "now", "5 min", "5 h", "3 d" (no "ago").
String fmtAgoShort(DateTime d) {
  final s = DateTime.now().difference(d.toLocal());
  if (s.inMinutes < 1) return 'now';
  if (s.inHours < 1) return '${s.inMinutes} min';
  if (s.inDays < 1) return '${s.inHours} h';
  if (s.inDays < 30) return '${s.inDays} d';
  return fmtDate(d);
}

String fmtAgo(DateTime d) {
  final s = DateTime.now().difference(d.toLocal());
  if (s.inMinutes < 1) return 'just now';
  if (s.inHours < 1) return '${s.inMinutes} min ago';
  if (s.inDays < 1) return '${s.inHours} h ago';
  if (s.inDays < 30) return '${s.inDays} day${s.inDays == 1 ? '' : 's'} ago';
  return fmtDate(d);
}
