import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/widgets/icons.dart';
import '../../../core/widgets/ui.dart';
import '../data/edge_repository.dart';

/// FMD Edge's own colour: warm gold against the blue of the rest of the app.
const edgeGold = Color(0xFFE9C46A);

Color edgeColor(EdgeRequest r) => switch (r.status) {
  'awaiting_you' => T.warning,
  'confirmed' => T.ok,
  'cancelled' || 'closed' => T.muted,
  _ => T.accent,
};

/// Five dots on a line: where a request is. A passed stage is filled, the current one rings.
class EdgeStages extends StatelessWidget {
  const EdgeStages(this.r, {super.key});
  final EdgeRequest r;
  @override
  Widget build(BuildContext context) {
    final at = r.stage;
    final c = edgeColor(r);
    return Semantics(
      label: 'Stage ${at + 1} of ${edgeStages.length}: ${edgeStages[at]}',
      excludeSemantics: true,
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < edgeStages.length; i++) ...[
                if (i > 0) Expanded(child: Container(height: 2, color: i <= at ? c : T.border)),
                Container(
                  width: i == at ? 18 : 12,
                  height: i == at ? 18 : 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < at || (i == at && !r.open) ? c : (i == at ? T.bg : T.surface2),
                    border: Border.all(color: i <= at ? c : T.border, width: i == at ? 3 : 1.5),
                  ),
                  child: i < at || (i == at && !r.open && r.status == 'confirmed')
                      ? const FmdIcon('check', size: 9, color: T.bg)
                      : null,
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < edgeStages.length; i++)
                Expanded(
                  child: Text(
                    edgeStages[i],
                    textAlign: i == 0
                        ? TextAlign.left
                        : (i == edgeStages.length - 1 ? TextAlign.right : TextAlign.center),
                    style: T.small.copyWith(
                      fontSize: 10.5,
                      color: i == at ? T.fg : T.muted,
                      fontWeight: i == at ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A coloured round icon, as on the Home shortcuts.
class EdgeIcon extends StatelessWidget {
  const EdgeIcon(this.name, {super.key, this.color = edgeGold, this.size = 42});
  final String name;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color.withValues(alpha: .16), borderRadius: BorderRadius.circular(size * .32)),
    alignment: Alignment.center,
    child: FmdIcon(name, size: size * .52, color: color),
  );
}
