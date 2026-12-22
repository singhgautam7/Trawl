import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../channel/api.g.dart';
import 'apis.dart';
import 'events.dart';
import 'visibility.dart';

/// Whether a row belongs under a status tab. Kotlin decides on a fresh `list`; this lets
/// the UI place a changed row without asking again. `missing` can't be told from a row.
bool tabMatches(ListTab tab, DlRow r) => switch (tab) {
  ListTab.all => true,
  ListTab.downloading => const {
    DlState.downloading,
    DlState.probing,
    DlState.retrying,
    DlState.verifying,
    DlState.merging,
  }.contains(r.state),
  ListTab.queued => const {
    DlState.queued,
    DlState.scheduled,
    DlState.waitingForNetwork,
    DlState.waitingForSlot,
    DlState.paused,
  }.contains(r.state),
  ListTab.paused => r.state == DlState.paused,
  ListTab.finished => r.state == DlState.completed,
  ListTab.failed => r.state == DlState.failed || r.state == DlState.needsAction,
  ListTab.scheduled => r.scheduled,
  ListTab.missing => false,
};

bool queryMatches(DlQuery q, DlRow r) =>
    tabMatches(q.tab, r) && (q.kinds.isEmpty || q.kinds.contains(r.kind)) && (!q.onlyErrors || r.errorId != null);

int _compare(SortBy sort, DlRow a, DlRow b) {
  final c = switch (sort) {
    SortBy.newest || SortBy.custom => b.addedAt.compareTo(a.addedAt),
    SortBy.oldest => a.addedAt.compareTo(b.addedAt),
    SortBy.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    SortBy.size => b.totalBytes.compareTo(a.totalBytes),
  };
  return c != 0 ? c : a.id.compareTo(b.id);
}

/// Every row the UI has seen, by id. Rows select their own entry.
class RowsStore extends Notifier<Map<int, DlRow>> {
  @override
  Map<int, DlRow> build() {
    final sub = ref.read(eventBusProvider).of<RowsEvent>().listen((e) {
      putAll(e.changed);
      if (e.removed.isNotEmpty) state = {...state}..removeWhere((id, _) => e.removed.contains(id));
    });
    ref.onDispose(sub.cancel);
    return {};
  }

  void putAll(Iterable<DlRow> rows) {
    final m = {...state};
    var changed = false;
    for (final r in rows) {
      if (m[r.id] != r) {
        m[r.id] = r;
        changed = true;
      }
    }
    if (changed) state = m;
  }
}

final rowsStoreProvider = NotifierProvider<RowsStore, Map<int, DlRow>>(RowsStore.new);

/// One row, rebuilt only when that row changes.
final rowProvider = Provider.family<DlRow?, int>((ref, id) => ref.watch(rowsStoreProvider.select((m) => m[id])));

/// The latest `ProgressEvent` numbers by id. A `RowsEvent` for an id clears its entry, as the row is newer.
class ProgressStore extends Notifier<Map<int, DlProgress>> {
  @override
  Map<int, DlProgress> build() {
    final bus = ref.read(eventBusProvider);
    final a = bus.of<ProgressEvent>().listen((e) {
      final m = {...state};
      var changed = false;
      for (final p in e.items) {
        if (m[p.id] != p) {
          m[p.id] = p;
          changed = true;
        }
      }
      if (changed) state = m;
    });
    final b = bus.of<RowsEvent>().listen((e) {
      final ids = {...e.removed, for (final r in e.changed) r.id};
      if (state.keys.any(ids.contains)) state = {...state}..removeWhere((id, _) => ids.contains(id));
    });
    ref.onDispose(() {
      a.cancel();
      b.cancel();
    });
    return {};
  }
}

final progressStoreProvider = NotifierProvider<ProgressStore, Map<int, DlProgress>>(ProgressStore.new);

/// Bars and numbers for one id: the latest progress, or the row's own numbers before any arrives.
/// Only this provider's listeners rebuild on a `ProgressEvent`.
final progressProvider = Provider.family<DlProgress?, int>((ref, id) {
  final p = ref.watch(progressStoreProvider.select((m) => m[id]));
  if (p != null) return p;
  final r = ref.watch(rowProvider(id));
  return r == null
      ? null
      : DlProgress(id: id, doneBytes: r.doneBytes, speed: r.speed, etaSec: r.etaSec, percent: r.percent, torrent: r.torrent, fill: r.fill);
});

class CountsNotifier extends Notifier<DlCounts> {
  var _fresh = false;

  @override
  DlCounts build() {
    final bus = ref.read(eventBusProvider);
    final a = bus.of<RowsEvent>().listen((e) {
      _fresh = true;
      if (e.counts != state) state = e.counts;
    });
    final b = bus.of<ProgressEvent>().listen((e) {
      if (e.totalSpeed != state.totalSpeed) {
        state = DlCounts(byTab: state.byTab, totalSpeed: e.totalSpeed);
      }
    });
    ref.onDispose(() {
      a.cancel();
      b.cancel();
    });
    ref.read(downloadsApiProvider).counts().then((c) {
      if (!_fresh) state = c;
    });
    return DlCounts(byTab: {}, totalSpeed: 0);
  }
}

final countsProvider = NotifierProvider<CountsNotifier, DlCounts>(CountsNotifier.new);

/// The number on one status tab.
final tabCountProvider = Provider.family<int, ListTab>(
  (ref, tab) => ref.watch(countsProvider.select((c) => c.byTab[tab] ?? 0)),
);
final totalSpeedProvider = Provider<int>((ref) => ref.watch(countsProvider.select((c) => c.totalSpeed)));

/// The ids of a list in order. Asks `list(query)` once, then applies each `RowsEvent`
/// itself. It asks again only for a text search, a custom order or the missing tab, where
/// Kotlin alone knows the answer.
class DownloadsList extends FamilyAsyncNotifier<List<int>, DlQuery> {
  @override
  Future<List<int>> build(DlQuery arg) async {
    final store = ref.read(rowsStoreProvider.notifier);
    final pending = <RowsEvent>[];
    var ready = false;
    final sub = ref.read(eventBusProvider).of<RowsEvent>().listen((e) => ready ? _on(e) : pending.add(e));
    ref.onDispose(sub.cancel);
    final rows = await ref.read(downloadsApiProvider).list(arg);
    store.putAll(rows);
    List<int>? ids = [for (final r in rows) r.id];
    for (final e in pending) {
      ids = _merge(ids!, e);
      if (ids == null) break;
    }
    ready = true;
    if (ids == null) {
      Future.microtask(ref.invalidateSelf);
      return [for (final r in rows) r.id];
    }
    return ids;
  }

  void _on(RowsEvent e) {
    final cur = state.valueOrNull;
    if (cur == null) {
      // The first list is built but not yet published; try again once it is.
      if (state.isLoading) Future(() => _on(e));
      return;
    }
    final next = _merge(cur, e);
    if (next == null) {
      ref.invalidateSelf();
    } else if (!identical(next, cur)) {
      state = AsyncData(next);
    }
  }

  /// The new ids, the same list when nothing changed, or null when Kotlin must be asked.
  List<int>? _merge(List<int> ids, RowsEvent e) {
    final q = arg;
    if (e.changed.isEmpty && e.removed.isEmpty) return ids;
    if ((q.text ?? '').isNotEmpty || q.sort == SortBy.custom || q.tab == ListTab.missing) return null;
    final known = ref.read(rowsStoreProvider);
    final changed = {for (final r in e.changed) r.id: r};
    final next = [
      for (final id in ids)
        if (!e.removed.contains(id) && (changed[id] == null || queryMatches(q, changed[id]!))) id,
    ];
    final have = next.toSet();
    for (final r in e.changed) {
      if (!have.contains(r.id) && queryMatches(q, r)) next.add(r.id);
    }
    next.removeWhere((id) => (changed[id] ?? known[id]) == null);
    next.sort((a, b) => _compare(q.sort, (changed[a] ?? known[a])!, (changed[b] ?? known[b])!));
    return listEquals(next, ids) ? ids : next;
  }
}

final downloadsProvider = AsyncNotifierProvider.family<DownloadsList, List<int>, DlQuery>(DownloadsList.new);

/// Details for one download. Read on opening and on that row's `RowsEvent`, and once a second
/// while the app is in front and bytes are moving.
class DetailsNotifier extends AutoDisposeFamilyAsyncNotifier<DlDetails?, int> {
  var _disposed = false;
  var _busy = false;

  @override
  Future<DlDetails?> build(int arg) async {
    _disposed = false;
    final sub = ref.read(eventBusProvider).of<RowsEvent>().listen((e) {
      if (e.changed.any((r) => r.id == arg) || e.removed.contains(arg)) {
        _refresh();
      }
    });
    final timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (ref.read(foregroundProvider) && (ref.read(progressProvider(arg))?.speed ?? 0) > 0) _refresh();
    });
    ref.onDispose(() {
      _disposed = true;
      sub.cancel();
      timer.cancel();
    });
    final d = await ref.read(downloadsApiProvider).details(arg);
    if (d != null) ref.read(rowsStoreProvider.notifier).putAll([d.row]);
    return d;
  }

  Future<void> _refresh() async {
    if (_busy) return;
    _busy = true;
    try {
      final d = await ref.read(downloadsApiProvider).details(arg);
      if (_disposed) return;
      if (d != null) ref.read(rowsStoreProvider.notifier).putAll([d.row]);
      state = AsyncData(d);
    } catch (_) {
      // ponytail: a failed refresh keeps the last details; the next tick tries again.
    } finally {
      _busy = false;
    }
  }
}

final detailsProvider = AsyncNotifierProvider.autoDispose.family<DetailsNotifier, DlDetails?, int>(DetailsNotifier.new);

/// Keeps the stores listening from the first frame, so no event is missed. Watch it once in the app root.
final dataLayerProvider = Provider<void>((ref) {
  ref.watch(rowsStoreProvider);
  ref.watch(progressStoreProvider);
  ref.watch(countsProvider);
  ref.watch(visibilityProvider);
});
