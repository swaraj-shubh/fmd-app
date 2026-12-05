import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models/json.dart';
import '../../core/state.dart';

/// GET /assistant/conversations: your saved chats, newest first (only when "Save my chats" is on).
final conversationsProvider = FutureProvider.autoDispose<List<J>>(
  (ref) async => objs(await ref.watch(apiProvider).get<List<dynamic>>('/assistant/conversations')),
);

/// GET /assistant/history: whether FMD AI keeps your conversations (the website's "Save my FMD AI conversations").
final aiHistoryProvider = FutureProvider.autoDispose<bool>(
  (ref) async => (await ref.watch(apiProvider).get<J>('/assistant/history'))['on'] == true,
);

final assistantRepoProvider = Provider((ref) => AssistantRepo(ref));

class AssistantRepo {
  AssistantRepo(this._ref);
  final Ref _ref;

  Future<void> deleteChat(String id) async {
    await _ref.read(apiProvider).delete('/assistant/conversations/$id');
    _ref.invalidate(conversationsProvider);
  }

  Future<void> deleteAll() async {
    await _ref.read(apiProvider).delete('/assistant/conversations');
    _ref.invalidate(conversationsProvider);
  }

  Future<void> setHistory(bool on) async {
    await _ref.read(apiProvider).put<J>('/assistant/history', {'on': on});
    _ref
      ..invalidate(aiHistoryProvider)
      ..invalidate(conversationsProvider);
  }

  Future<void> rate(String? conversation, String message, bool helpful) => _ref.read(apiProvider).post<void>(
    '/assistant/feedback',
    {'conversation_id': conversation, 'message_id': message, 'helpful': helpful},
  );
}

// ───────────────────────────── the tools ─────────────────────────────

final toolsRepoProvider = Provider((ref) => ToolsRepo(ref));

/// FMD AI's companion tools. Yours alone, kept per account.
class ToolsRepo {
  ToolsRepo(this._ref);
  final Ref _ref;
  ApiClient get _api => _ref.read(apiProvider);

  Future<J> budget() => _api.get<J>('/assistant/tools/budget');
  Future<J> saveBudget(J b) => _api.put<J>('/assistant/tools/budget', b);

  Future<List<bool>> checklist() async =>
      ((await _api.get<J>('/assistant/tools/checklist'))['ticks'] as List).cast<bool>();
  Future<void> saveChecklist(List<bool> ticks) => _api.put<J>('/assistant/tools/checklist', {'ticks': ticks});

  Future<List<J>> reminders() async => objs(await _api.get<List<dynamic>>('/assistant/tools/reminders'));
  Future<List<J>> addReminder(J r) async => objs(await _api.post<List<dynamic>>('/assistant/tools/reminders', r));
  Future<List<J>> setReminder(String id, bool on) async =>
      objs(await _api.patch<List<dynamic>>('/assistant/tools/reminders/$id', {'on': on}));
  Future<List<J>> deleteReminder(String id) async =>
      objs(await _api.delete<List<dynamic>>('/assistant/tools/reminders/$id'));

  /// null until the person chooses to keep a history.
  Future<J?> history() async => (await _api.get<J>('/assistant/tools/history'))['history'] as J?;
  Future<void> saveHistory(J h) => _api.put<J>('/assistant/tools/history', h);
  Future<void> deleteHistory() => _api.delete<void>('/assistant/tools/history');
}
