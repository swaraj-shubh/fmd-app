// FMD Edge: a human coordinator finds the right dentist and arranges it. The backend has NO such API yet
// (docs/07-roadmap.md); these are the proposed endpoints, answered only by the demo backend, and the screens that use
// them are shown in demo builds only.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/json.dart';
import '../../../core/state.dart';
import '../../booking/data/booking_repository.dart';

class EdgeNeed {
  EdgeNeed.fromJson(J j)
    : id = j['id'] as String,
      label = j['label'] as String,
      hint = j['hint'] as String,
      icon = j['icon'] as String;
  final String id, label, hint, icon;
}

class EdgeConfig {
  EdgeConfig.fromJson(J j)
    : needs = objs(j['needs']).map(EdgeNeed.fromJson).toList(),
      timings = strs(j['timings']),
      languages = strs(j['languages']),
      budgets = strs(j['budgets']),
      bestTimes = strs(j['best_times']);
  final List<EdgeNeed> needs;
  final List<String> timings, languages, budgets, bestTimes;
}

const edgeMethods = {'phone': 'Phone call', 'whatsapp': 'WhatsApp', 'email': 'Email'};

/// The stages a person sees, in order. Each request status maps to one of them.
const edgeStages = ['Received', 'In touch', 'Arranging', 'Your choice', 'Confirmed'];
const _stageOf = {'new': 0, 'contacted': 1, 'coordinating': 2, 'awaiting_you': 3, 'confirmed': 4};

class EdgeOption {
  EdgeOption.fromJson(J j)
    : id = j['id'] as String,
      dentistName = j['dentist_name'] as String,
      specialty = j['specialty'] as String? ?? '',
      years = (j['experience_years'] as num?)?.toInt(),
      clinicName = j['clinic_name'] as String? ?? '',
      clinicArea = j['clinic_area'] as String? ?? '',
      date = j['date'] as String,
      time = j['time'] as String,
      fee = (j['fee'] as num?)?.toInt(),
      status = j['status'] as String;
  final String id, dentistName, specialty, clinicName, clinicArea, date, time, status;
  final int? years, fee;
  bool get pending => status == 'pending';
}

class EdgeRequest {
  EdgeRequest.fromJson(J j)
    : ref = j['ref'] as String,
      createdAt = DateTime.parse(j['created_at'] as String),
      coordinator = j['coordinator'] as String? ?? 'Your coordinator',
      need = j['need'] as String,
      area = j['area'] as String,
      timing = j['timing'] as String,
      forWhom = j['for_whom'] as String? ?? 'me',
      language = j['language'] as String? ?? 'Any',
      budget = j['budget'] as String? ?? 'Not sure',
      notes = j['notes'] as String?,
      contactMethod = (j['contact'] as Map)['method'] as String,
      contactValue = (j['contact'] as Map)['value'] as String,
      status = j['status'] as String,
      events = objs(j['events']),
      messages = objs(j['messages']),
      options = objs(j['proposals']).map(EdgeOption.fromJson).toList();
  final String ref, coordinator, need, area, timing, forWhom, language, budget, contactMethod, contactValue, status;
  final String? notes;
  final DateTime createdAt;
  final List<J> events, messages;
  final List<EdgeOption> options;

  bool get open => !const ['confirmed', 'closed', 'cancelled'].contains(status);
  bool get waitingForYou => status == 'awaiting_you';

  /// 0..4 in [edgeStages]; a cancelled or closed request stays at the last stage it reached.
  int get stage {
    if (_stageOf[status] case final s?) return s;
    for (final e in events.reversed) {
      if (_stageOf[e['status']] case final s?) return s;
    }
    return 0;
  }

  String get statusLabel => switch (status) {
    'new' => 'Received',
    'contacted' => 'In touch',
    'coordinating' => 'Arranging options',
    'awaiting_you' => 'Needs your answer',
    'confirmed' => 'Confirmed',
    'cancelled' => 'Cancelled',
    _ => 'Closed',
  };
}

final edgeConfigProvider = FutureProvider<EdgeConfig>(
  (ref) async => EdgeConfig.fromJson(await ref.read(apiProvider).get<J>('/me/edge/config')),
);

final edgeListProvider = FutureProvider.autoDispose<List<EdgeRequest>>((ref) async {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  final list = await ref.read(apiProvider).get<List<dynamic>>('/me/edge');
  return list.cast<J>().map(EdgeRequest.fromJson).toList();
});

final edgeProvider = FutureProvider.autoDispose.family<EdgeRequest, String>(
  (ref, id) async => EdgeRequest.fromJson(await ref.read(apiProvider).get<J>('/me/edge/$id')),
);

final edgeRepoProvider = Provider((ref) => EdgeRepository(ref));

class EdgeRepository {
  EdgeRepository(this._ref);
  final Ref _ref;

  void _refresh(String? ref) {
    _ref.invalidate(edgeListProvider);
    if (ref != null) _ref.invalidate(edgeProvider(ref));
  }

  Future<EdgeRequest> create(Map<String, Object?> body) async {
    final r = EdgeRequest.fromJson(await _ref.read(apiProvider).post<J>('/me/edge', body));
    _refresh(null);
    return r;
  }

  Future<void> message(String ref, String text) async {
    await _ref.read(apiProvider).post<J>('/me/edge/$ref/messages', {'text': text});
    _refresh(ref);
  }

  Future<void> cancel(String ref) async {
    await _ref.read(apiProvider).post<J>('/me/edge/$ref/cancel', {});
    _refresh(ref);
  }

  /// Choosing an option books it; passing on every option makes the coordinator look again.
  Future<void> respond(String ref, String optionId, {required bool accept}) async {
    try {
      await _ref.read(apiProvider).post<J>('/me/edge/$ref/proposals/$optionId/respond', {'accept': accept});
    } finally {
      _refresh(ref);
      if (accept) _ref.invalidate(appointmentsProvider);
    }
  }
}
