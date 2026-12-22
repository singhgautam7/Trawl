import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';

DlQuery _q(ListTab t) => DlQuery(tab: t, sort: SortBy.newest, kinds: const [], onlyErrors: false);

/// What is running or waiting for the network, running first. At most three.
final activeIdsProvider = Provider<List<int>>((ref) {
  final running = ref.watch(downloadsProvider(_q(ListTab.downloading))).valueOrNull;
  final queued = ref.watch(downloadsProvider(_q(ListTab.queued))).valueOrNull;
  // Both lists or neither, so rows don't come in one list at a time.
  if (running == null || queued == null) return const [];
  final rows = ref.watch(rowsStoreProvider);
  final waiting = [
    for (final id in queued)
      if (const {DlState.waitingForNetwork, DlState.waitingForSlot}.contains(rows[id]?.state)) id,
  ];
  return [...running, ...waiting].take(3).toList();
});

/// The newest finished downloads. At most three.
final recentIdsProvider = Provider<List<int>>(
  (ref) => (ref.watch(downloadsProvider(_q(ListTab.finished))).valueOrNull ?? const <int>[]).take(3).toList(),
);

final storageUseProvider = FutureProvider<List<KindBytes>>((ref) {
  // Read again when the finished list grows or shrinks.
  ref.watch(downloadsProvider(_q(ListTab.finished)).select((v) => v.valueOrNull?.join(',')));
  return ref.watch(systemApiProvider).storageUse();
});

/// Banner the person closed with Not now. Back on next start.
final notifBannerDismissedProvider = StateProvider<bool>((ref) => false);

/// "3 running, 2 need a fix", or "Ready when you are".
String homeSubtitle(DlCounts c, {required bool offline}) {
  int n(ListTab t) => c.byTab[t] ?? 0;
  final running = offline ? 0 : n(ListTab.downloading);
  final waiting = offline ? n(ListTab.downloading) + n(ListTab.queued) : 0;
  final fix = n(ListTab.failed);
  final parts = [
    if (running > 0) '$running running',
    if (waiting > 0) '$waiting waiting',
    if (fix > 0) fix == 1 ? '1 needs a fix' : '$fix need a fix',
  ];
  return parts.isEmpty ? 'Ready when you are' : parts.join(', ');
}

/// The clock, so a test can set the time of day.
final nowProvider = Provider<DateTime>((ref) => DateTime.now());

String greeting(DateTime now) {
  final h = now.hour;
  return h < 12 ? 'Morning' : (h < 18 ? 'Afternoon' : 'Evening');
}
