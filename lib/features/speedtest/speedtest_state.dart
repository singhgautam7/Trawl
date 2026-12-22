import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';

enum SpeedStage { ready, running, done, failed }

/// The order of a test.
const speedPhases = ['ping', 'download', 'upload'];

@immutable
class SpeedState {
  const SpeedState({
    this.stage = SpeedStage.ready,
    this.phase = 'ping',
    this.fraction = 0,
    this.bps = 0,
    this.downBps = 0,
    this.line = const [],
    this.result,
    this.paused = 0,
    this.pingMs,
    this.secondsLeft,
  });

  final SpeedStage stage;

  /// ping, download or upload, while running.
  final String phase;

  /// How far the phase is, 0 to 1.
  final double fraction;

  /// The latest reading of the phase.
  final int bps;

  /// The last download reading, shown until the result arrives.
  final int downBps;

  /// Download readings: (fraction, bytes per second).
  final List<(double, int)> line;
  final SpeedResult? result;

  /// How many downloads this test paused.
  final int paused;

  /// Known once the ping phase is over.
  final int? pingMs;

  /// Of the running phase.
  final int? secondsLeft;
}

class SpeedTest extends AutoDisposeNotifier<SpeedState> {
  late SpeedApi _api;
  var _running = false;

  @override
  SpeedState build() {
    _api = ref.watch(speedApiProvider);
    ref.listen(speedTestProvider, (_, next) => next.when(data: _on, error: (_, _) => _fail(), loading: () {}));
    // Leaving the page disposes this, which stops a running test.
    ref.onDispose(() {
      if (!_running) return;
      _running = false;
      _stopKotlin();
    });
    return const SpeedState();
  }

  Future<void> start({required int paused}) async {
    _running = true;
    state = SpeedState(stage: SpeedStage.running, paused: paused);
    try {
      await _api.start(paused > 0);
    } catch (_) {
      _fail();
    }
  }

  void stop() {
    _running = false;
    state = const SpeedState();
    _stopKotlin();
  }

  /// Back to the start, after a failure.
  void reset() => state = const SpeedState();

  Future<void> _stopKotlin() async {
    try {
      await _api.stop();
    } catch (_) {
      // Nothing is running on a side that is not there.
    }
  }

  void _fail() {
    if (!_running) return;
    _running = false;
    state = const SpeedState(stage: SpeedStage.failed);
  }

  void _on(SpeedEvent e) {
    if (!_running) return;
    switch (e.phase) {
      case 'failed':
        _fail();
      case 'stopped':
        _running = false;
        state = const SpeedState();
      case 'done':
        _running = false;
        final r = e.result;
        state = r == null
            ? const SpeedState(stage: SpeedStage.failed)
            : SpeedState(stage: SpeedStage.done, downBps: r.downBps, line: state.line, result: r, paused: state.paused);
      case 'ping' || 'download' || 'upload':
        final down = e.phase == 'download';
        state = SpeedState(
          stage: SpeedStage.running,
          phase: e.phase,
          fraction: e.fraction,
          bps: e.bps,
          downBps: down ? e.bps : state.downBps,
          line: down ? [...state.line, (e.fraction.clamp(0, 1).toDouble(), e.bps)] : state.line,
          paused: state.paused,
          pingMs: e.pingMs,
          secondsLeft: e.secondsLeft,
        );
    }
  }
}

final speedProvider = NotifierProvider.autoDispose<SpeedTest, SpeedState>(SpeedTest.new);

final speedHistoryProvider = FutureProvider.autoDispose<List<SpeedResult>>((ref) => ref.watch(speedApiProvider).history());

/// The average download speed of the last month, for the line under a result.
final averageSpeedProvider = FutureProvider.autoDispose<int>(
  (ref) async => (await ref.watch(systemApiProvider).stats(30)).avgSpeed,
);
