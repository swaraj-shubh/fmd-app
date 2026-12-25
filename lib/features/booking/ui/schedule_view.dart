import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/ui.dart';
import '../data/booking_repository.dart';

/// A clinic's address and weekly timings.
class ScheduleView extends StatelessWidget {
  const ScheduleView(this.c, {super.key});
  final ClinicSchedule c;
  @override
  Widget build(BuildContext context) {
    final address = [c.address, c.area, '${c.city} ${c.pincode}'.trim()].where((s) => s.isNotEmpty).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(address.isEmpty ? 'Address not added yet' : address, style: T.bodyMuted),
        const Gap(12),
        Text('Timings', style: T.label),
        const Gap(4),
        if (c.hours.values.every((h) => h == null))
          Text('Not added yet', style: T.bodyMuted)
        else
          for (var d = 1; d <= 7; d++) InfoRow(weekdayNames[d - 1], _day(c.hours[d])),
      ],
    );
  }

  static String _day(List<String>? h) => h == null
      ? 'Closed'
      : [for (var i = 0; i < h.length; i += 2) '${fmtTime(h[i])} – ${fmtTime(h[i + 1])}'].join(', ');
}
