import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/data/events.dart';
import '../../core/settings/settings_store.dart';

/// Queue order: every download that is not finished or stopped, as Kotlin orders them.
final queueQuery = DlQuery(tab: ListTab.all, sort: SortBy.custom, kinds: const [], onlyErrors: false);

bool inQueue(DlRow r) =>
    r.state != DlState.completed && r.state != DlState.failed && r.state != DlState.needsAction;

/// The ids in queue order. Rebuilds when the list changes, not on progress.
final queueIdsProvider = Provider.autoDispose<AsyncValue<List<int>>>((ref) {
  final list = ref.watch(downloadsProvider(queueQuery));
  final rows = ref.watch(rowsStoreProvider);
  return list.whenData((ids) => [
    for (final id in ids)
      if (rows[id] != null && inQueue(rows[id]!)) id,
  ]);
});

/// The ids marked for the schedule.
final scheduledIdsProvider = Provider.autoDispose<List<int>>((ref) {
  final ids = ref.watch(queueIdsProvider).valueOrNull ?? const [];
  final rows = ref.watch(rowsStoreProvider);
  return [
    for (final id in ids)
      if (rows[id]?.scheduled == true) id,
  ];
});

/// Next start, and whether exact alarms and the battery allow the schedule to keep time.
/// Asked again when the phone's state or a schedule setting changes.
final scheduleStateProvider = FutureProvider.autoDispose<ScheduleState>((ref) {
  ref.watch(systemStateProvider);
  for (final k in const ['q.schedule.enabled', 'q.schedule.start', 'q.schedule.stop', 'q.schedule.days', 'q.schedule.exact']) {
    ref.watch(settingProvider(k));
  }
  return ref.read(queueApiProvider).schedule();
});

final blockReasonsProvider = FutureProvider.autoDispose<List<BlockReason>>((ref) {
  ref.watch(systemStateProvider);
  return ref.read(queueApiProvider).whyNotRunning();
});
