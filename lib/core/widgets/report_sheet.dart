import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../api/api_error.dart';
import 'ui.dart';

typedef ReportReason = ({String code, String label, String hint});

/// Reporting a job, a post or a comment to FMD: a reason, a note, then [thanks] in the sheet itself (a toast would be
/// hidden behind the comments).
Future<void> showReportSheet(
  BuildContext context, {
  required String title,
  required List<ReportReason> reasons,
  required Future<void> Function(String reason, String note) onSend,
  required String thanks,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _ReportSheet(title, reasons, onSend, thanks),
);

class _ReportSheet extends StatefulWidget {
  const _ReportSheet(this.title, this.reasons, this.onSend, this.thanks);
  final String title, thanks;
  final List<ReportReason> reasons;
  final Future<void> Function(String reason, String note) onSend;
  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _note = TextEditingController();
  String _reason = '';
  String? _error;
  bool _sent = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final note = _note.text.trim();
    if (_reason.isEmpty) return setState(() => _error = "Choose what's wrong.");
    if (_reason == 'other' && note.isEmpty) return setState(() => _error = "Tell us what's wrong.");
    setState(() => _error = null);
    try {
      await widget.onSend(_reason, note);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(T.pad, 0, T.pad, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_sent ? 'Thanks for telling us' : widget.title, style: T.cardTitle),
          const Gap(4),
          Text(_sent ? widget.thanks : "What's wrong with it?", style: T.bodyMuted),
          if (_sent) ...[const Gap(16), Btn('Done', onPressed: () => Navigator.pop(context))] else ..._form(),
        ],
      ),
    ),
  );

  List<Widget> _form() => [
    const Gap(8),
    for (final r in widget.reasons)
      Semantics(
        inMutuallyExclusiveGroup: true,
        checked: _reason == r.code,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _reason = r.code),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
            child: Row(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: _reason == r.code ? T.accent : T.muted, width: 1.6),
                  ),
                  alignment: Alignment.center,
                  child: _reason == r.code
                      ? Container(
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(color: T.accent, shape: BoxShape.circle),
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.label, style: T.body.copyWith(fontSize: 14.5)),
                      if (r.hint.isNotEmpty) Text(r.hint, style: T.small),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    const Gap(8),
    Field(
      label: _reason == 'other' ? "Tell us what's wrong" : 'Anything to add?',
      optional: _reason != 'other',
      controller: _note,
      maxLength: 500,
      maxLines: 3,
    ),
    ErrorBox(_error),
    Btn('Send report', busyLabel: 'Sending…', onPressed: _send),
  ];
}
