import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'apis.dart';

/// Set from the app lifecycle by the app shell. Kotlin sends no progress while false.
final foregroundProvider = StateProvider<bool>((ref) => true);

/// Rows call [show] when they appear and [hide] when they go. The list that is on screen
/// is sent to Kotlin 100 ms after the last change, with whether the app is in front.
class VisibilityReporter {
  VisibilityReporter(this._ref);
  final Ref _ref;
  final _counts = <int, int>{};
  Timer? _timer;

  void show(int id) {
    _counts.update(id, (n) => n + 1, ifAbsent: () => 1);
    schedule();
  }

  void hide(int id) {
    final n = (_counts[id] ?? 0) - 1;
    n <= 0 ? _counts.remove(id) : _counts[id] = n;
    schedule();
  }

  void schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 100), () {
      _timer = null;
      unawaited(_ref.read(visibilityApiProvider).setVisible(_counts.keys.toList(), _ref.read(foregroundProvider)));
    });
  }
}

final visibilityProvider = Provider<VisibilityReporter>((ref) {
  final r = VisibilityReporter(ref);
  ref.listen(foregroundProvider, (_, _) => r.schedule());
  ref.onDispose(() => r._timer?.cancel());
  return r;
});
