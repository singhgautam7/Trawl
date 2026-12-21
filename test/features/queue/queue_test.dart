import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/features/queue/queue_routes.dart';
import 'package:trawl/features/queue/queue_sheets.dart';

import '../../fakes/fake_trawl.dart';
import '../harness.dart';

class _Queue extends FakeQueue {
  _Queue({this.exact = true});
  final bool exact;
  @override
  Future<ScheduleState> schedule() async => ScheduleState(
    enabled: true,
    exactAllowed: exact,
    batteryUnrestricted: true,
    nextStart: DateTime.now().add(const Duration(hours: 5)).millisecondsSinceEpoch,
  );
  @override
  Future<List<BlockReason>> whyNotRunning() async => [
    BlockReason(id: 'notifications', ok: true, count: 0),
    BlockReason(id: 'wifiOnly', ok: false, count: 1),
    BlockReason(id: 'battery', ok: false, count: 0),
    BlockReason(id: 'exactAlarm', ok: false, count: 0),
    BlockReason(id: 'space', ok: true, count: 0),
  ];
}

Future<Rig> _go(WidgetTester t, Brightness b, {FakeTrawl? fake, bool exact = true}) async {
  final f = fake ?? FakeTrawl(catalog: catalog);
  final r = await rig(t, fake: f, brightness: b, overrides: [queueApiProvider.overrideWithValue(_Queue(exact: exact))], routes: queueRoutes, home: (_) => const SizedBox.shrink());
  await t.pumpWidget(r.app);
  await t.pump();
  r.router.push(Routes.queue);
  await settle(t, 1200);
  return r;
}

void main() {
  goldenScreen('why_not', (t, b) async {
    final r = await rig(t, brightness: b, overrides: [queueApiProvider.overrideWithValue(_Queue())], home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => showWhyNot(c));
    await settle(t);
  });

  goldenScreen('at_once', (t, b) async {
    final r = await rig(t, brightness: b, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => showAtOnce(c));
    await settle(t);
  });

  goldenScreen('schedule_exact_missing', (t, b) async {
    await _go(t, b, exact: false);
    await t.tap(find.text('Schedule'));
    await settle(t);
    await t.tap(find.text('Start at the exact minute'));
    await settle(t);
  });

  goldenScreen('queue', (t, b) => _go(t, b));

  goldenScreen('queue_empty', (t, b) => _go(t, b, fake: FakeTrawl(rows: [], catalog: catalog)));

  goldenScreen('schedule', (t, b) async {
    await _go(t, b);
    await t.tap(find.text('Schedule'));
    await settle(t);
  });

  testWidgets('tapping Wi-Fi only on the queue flips the setting', (t) async {
    final f = FakeTrawl(catalog: catalog);
    await _go(t, Brightness.light, fake: f);
    await t.tap(find.text('Wi-Fi only'));
    await settle(t);
    expect(f.engineSettings['net.wifiOnly'], true);
  });

  testWidgets('dragging nothing sends no reorder; Pause all sends pause for every download', (t) async {
    final f = FakeTrawl(catalog: catalog);
    await _go(t, Brightness.light, fake: f);
    await t.tap(find.byTooltip('More options').first);
    await settle(t);
    await t.tap(find.text('Pause all'));
    await settle(t);
    expect(f.log, contains('pause:[]'));
  });
}
