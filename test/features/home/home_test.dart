import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/features/home/home_page.dart';

import '../../fakes/fake_trawl.dart';
import '../support.dart';

class _CountingSystem extends DataSystem {
  _CountingSystem(super.t);
  var reads = 0;
  @override
  Future<List<KindBytes>> storageUse() {
    reads++;
    return super.storageUse();
  }
}

FakeTrawl _fake({List<DlRow>? rows, SystemState? system}) {
  final f = FakeTrawl(rows: rows ?? boardRows(), catalog: catalog);
  if (system != null) f.system = system;
  return f;
}

SystemState _sys({String network = 'wifi', bool notifications = true}) => SystemState(
  notifications: notifications,
  batteryUnrestricted: true,
  exactAlarm: true,
  overlay: false,
  usageAccess: false,
  folderOk: true,
  folderLabel: 'Downloads',
  freeBytes: 41 * 1024 * 1024 * 1024,
  totalBytes: 128 * 1024 * 1024 * 1024,
  network: network,
  version: '1.0.0',
  lowRam: false,
);

void goldenHome(String name, FakeTrawl Function() fake, {Future<void> Function(WidgetTester)? before, double height = 780}) {
  for (final b in Brightness.values) {
    testWidgets('$name ${b.name}', (t) async {
      final f = fake();
      await pumpScreen(t, const HomePage(), fake: f, brightness: b, height: height, overrides: homeOverrides(f));
      await before?.call(t);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.${b.name}.png'));
    });
  }
}

Future<void> type(WidgetTester t, String text) async {
  await t.tap(find.text('Paste a link or search the web'));
  await t.pump(const Duration(milliseconds: 100));
  await t.enterText(find.byType(TextField), text);
  await settle(t);
}

void main() {
  goldenHome('home', () => _fake(system: _sys()));
  // Board HomeScrolled (H2): the header has become the floating pill.
  goldenHome('home_scrolled', () => _fake(system: _sys()), before: (t) async {
    await t.drag(find.byType(ListView), const Offset(0, -330));
    await settle(t);
  });
  goldenHome('home_tall', () => _fake(system: _sys()), height: 1300);
  goldenHome('home_empty', () => _fake(rows: [], system: _sys()));
  goldenHome('home_offline', () {
    final f = _fake(system: _sys(network: 'none'));
    f.update([1, 2, 8], (r) => copyRow(r, state: DlState.waitingForNetwork, speed: 0));
    return f;
  });
  goldenHome('home_notif_off', () => _fake(system: _sys(notifications: false)));
  goldenHome('home_smart_search', () => _fake(system: _sys()), before: (t) => type(t, 'open movie'));
  goldenHome('home_smart_link', () => _fake(system: _sys()), before: (t) => type(t, 'releases.example.org/map-tiles.zip'));

  for (final (label, path) in [('Browser', Routes.browser), ('Speed test', Routes.speedTest), ('Scheduler', Routes.queue)]) {
    testWidgets('the $label shortcut opens $path', (t) async {
      final v = Visited();
      final f = _fake(system: _sys());
      await pumpScreen(t, const HomePage(), fake: f, visited: v, overrides: homeOverrides(f));
      await t.tap(find.text(label));
      await settle(t);
      expect(v.paths, [path]);
    });
  }

  testWidgets('the torrent shortcut picks a torrent file and shows what it holds', (t) async {
    final f = _fake(system: _sys());
    await pumpScreen(t, const HomePage(), fake: f, overrides: homeOverrides(f));
    await t.tap(find.text('Torrent').first); // the shortcut; rows have a pill with the same word
    await t.pumpAndSettle();
    expect(f.log, contains('pickFile'));
    expect(find.text('SHA256SUMS'), findsOneWidget);
  });

  testWidgets('the speed card opens its download', (t) async {
    final v = Visited();
    final f = _fake(system: _sys());
    await pumpScreen(t, const HomePage(), fake: f, visited: v, overrides: homeOverrides(f));
    await t.tap(find.text('ubuntu-24.04.2-desktop-amd64.iso'));
    await settle(t);
    expect(v.paths, [Routes.details(1)]);
  });

  testWidgets('pause on the speed card pauses that download', (t) async {
    final f = _fake(system: _sys());
    await pumpScreen(t, const HomePage(), fake: f, overrides: homeOverrides(f));
    await t.tap(find.bySemanticsLabel('Pause ubuntu-24.04.2-desktop-amd64.iso'));
    await settle(t);
    expect(f.log, contains('pause:[1]'));
  });

  for (final level in MotionLevel.values) {
    testWidgets('a download that finishes shows its check, then moves to Recent, ${level.name}', (t) async {
      final f = _fake(system: _sys());
      await pumpScreen(t, const HomePage(), fake: f, level: level, overrides: homeOverrides(f));
      Future<void> run(int ms) async {
        for (var i = 0; i < ms ~/ 50; i++) {
          await t.pump(const Duration(milliseconds: 50));
        }
      }

      const name = 'ubuntu-24.04.2-desktop-amd64.iso';
      f.update([1], (r) => copyRow(r, state: DlState.completed, speed: 0));
      await run(150);
      expect(find.byIcon(Icons.check_rounded), level == MotionLevel.off ? findsNothing : findsOneWidget);
      await run(2000);
      // Once in Recent, with its own tile and no bar.
      expect(find.text(name), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      expect(find.bySemanticsLabel('Progress of $name'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a pasted file link starts a download', (t) async {
    final f = _fake(system: _sys());
    await pumpScreen(t, const HomePage(), fake: f, overrides: homeOverrides(f));
    await type(t, 'releases.example.org/map-tiles.zip');
    await t.tap(find.text('Start download'));
    await settle(t);
    expect(f.log, contains('add:https://releases.example.org/map-tiles.zip'));
    await drainSnack(t);
  });

  testWidgets('words go to the browser as a search', (t) async {
    final v = Visited();
    final f = _fake(system: _sys());
    await pumpScreen(t, const HomePage(), fake: f, visited: v, overrides: homeOverrides(f));
    await type(t, 'open movie');
    await t.tap(find.text('open movie night'));
    await settle(t);
    expect(v.paths, [Routes.browser]);
    expect(v.extras.single, 'open movie night');
  });

  testWidgets('storage used is read again when a finished download goes', (t) async {
    final f = _fake(system: _sys());
    final system = _CountingSystem(f);
    await pumpScreen(t, const HomePage(), fake: f, overrides: [
      for (final (i, o) in homeOverrides(f).indexed)
        if (i != 1) o,
      systemApiProvider.overrideWithValue(system),
    ]);
    final before = system.reads;
    f.removeRows([f.rows.values.firstWhere((r) => r.state == DlState.completed).id]);
    await settle(t);
    expect(system.reads, greaterThan(before));
  });

  testWidgets('not now hides the notifications banner', (t) async {
    final f = _fake(system: _sys(notifications: false));
    await pumpScreen(t, const HomePage(), fake: f, overrides: homeOverrides(f));
    await t.tap(find.text('Not now'));
    await settle(t);
    expect(find.text('Not now'), findsNothing);
  });

  testWidgets('works at 320 dp and 200% text', (t) async {
    final f = _fake(system: _sys());
    await pumpScreen(t, const HomePage(), fake: f, textScale: 2, width: 320, overrides: homeOverrides(f));
    expect(t.takeException(), isNull);
  });
}
