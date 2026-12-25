import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/models/json.dart';
import '../../../core/state.dart';
import '../../../core/widgets/ui.dart';

/// Requests this person sent to dentists who have no listed clinic (`GET /me/visit-requests`), newest first.
final visitRequestsProvider = FutureProvider.autoDispose<List<J>>((ref) async {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  return objs(await ref.read(apiProvider).get<List<dynamic>>('/me/visit-requests'));
});

/// A dentist without a listed clinic has no times to pick: ask for a rough one, and the dentist answers.
class VisitRequestForm extends ConsumerStatefulWidget {
  const VisitRequestForm(this.publicId, {super.key});
  final String publicId;
  @override
  ConsumerState<VisitRequestForm> createState() => _VisitRequestFormState();
}

class _VisitRequestFormState extends ConsumerState<VisitRequestForm> {
  final _note = TextEditingController();
  String _when = 'flexible', _part = 'any';
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() call) async {
    setState(() => _error = null);
    try {
      await call();
      ref.invalidate(visitRequestsProvider);
    } catch (e) {
      if (mounted) setState(() => _error = ApiError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.read(apiProvider);
    final last = ref
        .watch(visitRequestsProvider)
        .value
        ?.where((r) => (r['dentist'] as J)['public_id'] == widget.publicId)
        .firstOrNull;
    final waiting = last?['status'] == 'requested';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (waiting) ...[
          StateView(
            icon: 'clock',
            title: 'Waiting for the dentist',
            body: 'You asked for a visit ${last!['when_label']}.',
          ),
          ErrorBox(_error),
          Btn(
            'Withdraw request',
            kind: BtnKind.secondary,
            onPressed: () => _run(() => api.post<J>('/me/visit-requests/${last['id']}/withdraw')),
          ),
        ] else ...[
          if (last?['reply'] != null) ...[Notice('${last!['reply']}', icon: 'chat'), const Gap(14)],
          Text('Ask for a visit', style: T.cardTitle),
          const Gap(4),
          Text('This dentist has no clinic times on FMD. Say roughly when, and they answer you.', style: T.small),
          const Gap(14),
          SelectField<String>(
            label: 'When?',
            items: const {
              'flexible': 'Any time',
              'soon': 'As soon as possible',
              'this_week': 'This week',
              'next_week': 'Next week',
            },
            value: _when,
            onChanged: (v) => setState(() => _when = v ?? _when),
          ),
          SelectField<String>(
            label: 'Part of the day',
            items: const {'any': 'Any', 'morning': 'Morning', 'afternoon': 'Afternoon', 'evening': 'Evening'},
            value: _part,
            onChanged: (v) => setState(() => _part = v ?? _part),
          ),
          Field(
            label: 'Anything the dentist should know?',
            optional: true,
            controller: _note,
            maxLength: 300,
            maxLines: 3,
          ),
          Text(
            'By asking, you agree that FMD gives the dentist your name, mobile number and note, to arrange this visit.',
            style: T.small,
          ),
          const Gap(12),
          ErrorBox(_error),
          Btn(
            'Send request',
            busyLabel: 'Sending…',
            onPressed: () => _run(
              () => api.post<J>('/providers/${widget.publicId}/visit-requests', {
                'preferred_when': _when,
                'part_of_day': _part,
                if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
                'consent': true,
              }),
            ),
          ),
        ],
      ],
    );
  }
}
