import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../channel/api.g.dart';
import 'apis.dart';
import 'events.dart';
import 'visibility.dart';

/// Files, peers and trackers of one torrent. Read on opening, on that row's `RowsEvent`,
/// after a command ([refresh]) and once a second while the app is in front.
class TorrentDetailsNotifier extends AutoDisposeFamilyAsyncNotifier<TorrentDetails?, int> {
  var _disposed = false;
  var _busy = false;

  @override
  Future<TorrentDetails?> build(int arg) async {
    _disposed = false;
    final sub = ref.read(eventBusProvider).of<RowsEvent>().listen((e) {
      if (e.changed.any((r) => r.id == arg)) refresh();
    });
    final timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (ref.read(foregroundProvider)) refresh();
    });
    ref.onDispose(() {
      _disposed = true;
      sub.cancel();
      timer.cancel();
    });
    return ref.read(torrentsApiProvider).details(arg);
  }

  Future<void> refresh() async {
    if (_busy) return;
    _busy = true;
    try {
      final d = await ref.read(torrentsApiProvider).details(arg);
      if (!_disposed) state = AsyncData(d);
    } catch (_) {
      // ponytail: a failed refresh keeps the last details; the next tick tries again.
    } finally {
      _busy = false;
    }
  }
}

final torrentDetailsProvider =
    AsyncNotifierProvider.autoDispose.family<TorrentDetailsNotifier, TorrentDetails?, int>(TorrentDetailsNotifier.new);
