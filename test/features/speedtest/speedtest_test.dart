import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/core/errors/error_table.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/features/speedtest/speedtest_page.dart';

import '../../fakes/fake_trawl.dart';
import '../harness.dart' show catalog, mb;
import '../more/kit.dart';
import '../support.dart' show boardRows;

SpeedResult result(DateTime at, double down, {String network = 'wifi'}) => SpeedResult(
  at: at.millisecondsSinceEpoch,
  downBps: (down * mb).round(),
  upBps: (4.8 * mb).round(),
  pingMs: 18,
  network: network,
);

final earlier = [
  result(DateTime(2026, 12, 18, 21, 5), 11.9),
  result(DateTime(2026, 12, 15, 7, 40), 4.2, network: 'mobile'),
];

class Speeds extends SpeedApi {
  Speeds({this.broken = false});
  final bool broken;
  final log = <String>[];

  Future<T> _say<T>(String call, T value) async {
    log.add(call);
    if (broken) throw Exception('no Kotlin');
    return value;
  }

  @override
  Future<void> start(bool pauseDownloads) => _say('start:$pauseDownloads', null);
  @override
  Future<void> stop() => _say('stop', null);
  @override
  Future<List<SpeedResult>> history() => _say('history', earlier);
}

class Averages extends FakeSystem {
  Averages() : super(FakeTrawl(rows: const []));
  @override
  Future<Stats> stats(int days) async =>
      Stats(bytes: 0, files: 1, failed: 0, avgSpeed: (6.8 * mb).round(), days: [], byKind: [], topHosts: []);
}

Future<Speeds> open(
  WidgetTester t, {
  Speeds? api,
  String network = 'wifi',
  bool running = true,
  double height = 780,
  Brightness brightness = Brightness.light,
  MotionLevel level = MotionLevel.off,
}) async {
  final s = api ?? Speeds();
  final host = FakeTrawl(rows: running ? boardRows() : [], catalog: catalog)..system = (sampleSystem()..network = network);
  await openPage(t, const SpeedTestPage(),
      host: host,
      height: height,
      brightness: brightness,
      level: level,
      overrides: [speedApiProvider.overrideWithValue(s), systemApiProvider.overrideWithValue(Averages())]);
  return s;
}

Future<void> send(WidgetTester t, String phase, double mbps, double fraction, [SpeedResult? r]) async {
  final past = phase == 'ping' ? null : 18;
  fake.emit(SpeedEvent(phase: phase, bps: (mbps * mb).round(), fraction: fraction, result: r, pingMs: past, secondsLeft: past == null ? null : 6));
  await settle(t);
}

const _down = [3.0, 6.0, 8.5, 9.4, 10.2, 10.0, 10.8, 11.1, 10.7, 11.8];

Future<void> run(WidgetTester t) async {
  await tap(t, find.text('Start test'));
  await send(t, 'ping', 0, 1);
  for (final (i, v) in _down.indexed) {
    await send(t, 'download', v, (i + 1) * 0.065);
  }
}

Future<void> finish(WidgetTester t) async {
  await run(t);
  await send(t, 'download', 12.4, 1);
  await send(t, 'upload', 4.8, 1);
  await send(t, 'done', 0, 1, result(boardNow, 12.4));
}

void main() {
  goldenPage('SpeedTestRun', (t, b) async {
    await open(t, brightness: b);
    await run(t);
  });
  goldenPage('SpeedTestDone', (t, b) async {
    await open(t, brightness: b, height: 855);
    await finish(t);
  });

  testWidgets('running shows the ping and the seconds left', (t) async {
    await open(t);
    await run(t);
    expect(find.text('18 ms'), findsOneWidget);
    expect(find.text('6 s left'), findsOneWidget);
    await tap(t, find.text('Stop'));
  });

  testWidgets('start pauses what is running, and stop stops', (t) async {
    final api = await open(t);
    await tap(t, find.text('Start test'));
    expect(api.log, contains('start:true'));
    expect(find.textContaining('paused. They carry on'), findsOneWidget);
    await tap(t, find.text('Stop'));
    expect(api.log, contains('stop'));
    expect(find.text('Start test'), findsOneWidget);
  });

  testWidgets('the pause switch off leaves downloads alone', (t) async {
    final api = await open(t);
    await tap(t, find.text('Pause downloads during the test'));
    await tap(t, find.text('Start test'));
    expect(api.log, contains('start:false'));
    await tap(t, find.text('Stop'));
  });

  testWidgets('nothing running: no pause switch', (t) async {
    final api = await open(t, running: false);
    expect(find.text('Pause downloads during the test'), findsNothing);
    await tap(t, find.text('Start test'));
    expect(api.log, contains('start:false'));
    await tap(t, find.text('Stop'));
  });

  testWidgets('leaving the page stops a running test, once', (t) async {
    final api = await open(t);
    await tap(t, find.text('Start test'));
    GoRouter.of(t.element(find.byType(SpeedTestPage))).go('/');
    await settle(t);
    expect(api.log.where((c) => c == 'stop'), hasLength(1));
  });

  testWidgets('leaving an idle page sends nothing', (t) async {
    final api = await open(t);
    GoRouter.of(t.element(find.byType(SpeedTestPage))).go('/');
    await settle(t);
    expect(api.log, isNot(contains('stop')));
  });

  testWidgets('mobile data asks first', (t) async {
    final api = await open(t, network: 'mobile');
    await tap(t, find.text('Start test'));
    expect(find.text('Test on mobile data?'), findsOneWidget);
    await tap(t, find.text('Cancel'));
    expect(api.log.where((c) => c.startsWith('start')), isEmpty);
    await tap(t, find.text('Start test'));
    await tap(t, find.text('Start test').last);
    expect(api.log, contains('start:true'));
    await tap(t, find.text('Stop'));
  });

  testWidgets('offline says so and sends nothing', (t) async {
    final api = await open(t, network: 'none');
    expect(find.text('There is no internet connection.'), findsOneWidget);
    await tap(t, find.text('Try again'));
    expect(api.log.where((c) => c.startsWith('start')), isEmpty);
  });

  testWidgets('with no Kotlin side: earlier tests and start show the error state', (t) async {
    final api = await open(t, api: Speeds(broken: true));
    expect(find.textContaining('Couldn\u2019t read earlier tests'), findsOneWidget);
    await tap(t, find.text('Start test'));
    expect(find.text('Can\u2019t test right now'), findsOneWidget);
    expect(find.text(errorFor(null).message), findsOneWidget);
    await tap(t, find.text('Try again'));
    expect(api.log.where((c) => c.startsWith('start')), hasLength(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('a failed event shows the error state', (t) async {
    await open(t);
    await run(t);
    await send(t, 'failed', 0, 0);
    expect(find.text('Can\u2019t test right now'), findsOneWidget);
  });

  testWidgets('result: copy, test again, and the last one moves to earlier tests', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String;
      return null;
    });
    final api = await open(t, height: 1000);
    await finish(t);
    expect(api.log.where((c) => c == 'history'), hasLength(2));
    expect(find.text('This connection can go faster'), findsOneWidget);
    await tap(t, find.bySemanticsLabel('Copy result'));
    expect(copied, 'Download 12.4 MB/s, upload 4.8 MB/s, ping 18 ms');
    await drainSnack(t);
    await tap(t, find.text('Test again'));
    expect(api.log.where((c) => c == 'start:true'), hasLength(2));
    await tap(t, find.text('Stop'));
  });

  testWidgets('every motion level runs a test cleanly', (t) async {
    for (final level in MotionLevel.values) {
      await open(t, level: level);
      await finish(t);
      expect(t.takeException(), isNull, reason: level.name);
    }
  });

  testWidgets('fits 320 dp at 200% text, ready, running and done', (t) async {
    final overrides = [speedApiProvider.overrideWithValue(Speeds()), systemApiProvider.overrideWithValue(Averages())];
    await fitsSmall(t, const SpeedTestPage(), overrides: overrides);
    await fitsSmall(t, const SpeedTestPage(), overrides: overrides, then: () => run(t));
    await fitsSmall(t, const SpeedTestPage(), overrides: overrides, then: () => finish(t));
  });
}
