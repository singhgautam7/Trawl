import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/downloads.dart';
import 'package:trawl/core/data/events.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/core/data/visibility.dart';

import '../../fakes/fake_trawl.dart';

DlQuery query(ListTab tab, {SortBy sort = SortBy.newest, String? text}) =>
    DlQuery(tab: tab, sort: sort, kinds: [], onlyErrors: false, text: text);

/// A container whose first greeting from Kotlin has already been delivered.
Future<ProviderContainer> make(FakeTrawl fake) async {
  final c = ProviderContainer(overrides: fake.overrides);
  addTearDown(c.dispose);
  c.read(dataLayerProvider);
  await pumpEventQueue();
  return c;
}

Future<List<int>> ids(ProviderContainer c, DlQuery q) => c.read(downloadsProvider(q).future);

void main() {
  group('sample data', () {
    test('ten rows matching the Downloads board', () {
      final fake = FakeTrawl();
      final counts = fake.counts().byTab;
      expect(fake.rows, hasLength(10));
      expect(
        [ListTab.all, ListTab.downloading, ListTab.queued, ListTab.finished, ListTab.failed].map((t) => counts[t]),
        [10, 3, 3, 2, 2],
      );
    });
  });

  group('downloads list', () {
    test('asks once, then follows RowsEvents without asking again', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      final q = query(ListTab.all);
      c.listen(downloadsProvider(q), (_, _) {});
      final first = await ids(c, q);
      expect(first, [10, 9, 8, 7, 6, 5, 4, 3, 2, 1]);

      await fake.downloads.pause([1]);
      await pumpEventQueue();
      expect(await ids(c, q), same(first)); // nothing moved, so no new list and no rebuild
      expect(c.read(rowProvider(1))!.state, DlState.paused);

      fake.emit(RowsEvent(changed: [sampleRows().first.also(11)], removed: [], counts: fake.counts()));
      await pumpEventQueue();
      expect((await ids(c, q)).first, 11);
      fake.removeRows([6]);
      await pumpEventQueue();
      expect(await ids(c, q), isNot(contains(6)));
      expect(fake.downloads.listCalls, hasLength(1));
    });

    test('a changed row moves between tabs', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      final active = query(ListTab.downloading), waiting = query(ListTab.queued);
      c.listen(downloadsProvider(active), (_, _) {});
      c.listen(downloadsProvider(waiting), (_, _) {});
      expect(await ids(c, active), unorderedEquals([1, 2, 8]));
      expect(await ids(c, waiting), unorderedEquals([3, 5, 7]));
      await fake.downloads.pause([1]);
      await pumpEventQueue();
      expect(await ids(c, active), unorderedEquals([2, 8]));
      expect(await ids(c, waiting), unorderedEquals([1, 3, 5, 7]));
      expect(fake.downloads.listCalls, hasLength(2));
    });

    test('sorts new arrivals by the query order', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      final q = query(ListTab.finished, sort: SortBy.name);
      c.listen(downloadsProvider(q), (_, _) {});
      expect(await ids(c, q), [6, 10]);
      fake.update([7], (r) => copyRow(r, state: DlState.completed));
      await pumpEventQueue();
      expect(await ids(c, q), [6, 10, 7]);
    });

    test('a text search asks Kotlin again', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      final q = query(ListTab.all, text: 'ubuntu');
      c.listen(downloadsProvider(q), (_, _) {});
      expect(await ids(c, q), [1]);
      await fake.downloads.pause([1]);
      await pumpEventQueue();
      expect(fake.downloads.listCalls, hasLength(2));
      expect(await ids(c, q), [1]);
    });

    test('events that arrive while the first list is loading are applied', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      final q = query(ListTab.all);
      c.listen(downloadsProvider(q), (_, _) {});
      final loading = ids(c, q);
      fake.removeRows([2]);
      await loading;
      await pumpEventQueue();
      expect(await ids(c, q), isNot(contains(2)));
    });
  });

  group('rows and progress', () {
    test('a ProgressEvent rebuilds only the bar of that id', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      await ids(c, query(ListTab.all));
      var rowHits = 0, p1 = 0, p8 = 0;
      c.listen(rowProvider(1), (_, _) => rowHits++);
      c.listen(progressProvider(1), (_, _) => p1++);
      c.listen(progressProvider(8), (_, _) => p8++);
      fake.emit(
        ProgressEvent(
          items: [DlProgress(id: 1, doneBytes: 4000000000, speed: 9000000, etaSec: 200, percent: 650)],
          totalSpeed: 11000000,
        ),
      );
      await pumpEventQueue();
      await c.pump();
      expect((rowHits, p1, p8), (0, 1, 0));
      expect(c.read(progressProvider(1))!.percent, 650);
      expect(c.read(totalSpeedProvider), 11000000);
    });

    test('before any progress arrives the row supplies the numbers, and a newer row wins after', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      await ids(c, query(ListTab.all));
      expect(c.read(progressProvider(1))!.percent, 627);
      fake.emit(
        ProgressEvent(items: [DlProgress(id: 1, doneBytes: 1, speed: 1, etaSec: 1, percent: 999)], totalSpeed: 1),
      );
      await pumpEventQueue();
      expect(c.read(progressProvider(1))!.percent, 999);
      await fake.downloads.pause([1]);
      await pumpEventQueue();
      expect(c.read(progressProvider(1))!.speed, 0);
    });

    test('a missing row is null', () async {
      final c = await make(FakeTrawl());
      expect(c.read(rowProvider(99)), isNull);
      expect(c.read(progressProvider(99)), isNull);
    });
  });

  group('counts', () {
    test('load, follow RowsEvents, and take speed from ProgressEvents', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      c.read(countsProvider);
      await pumpEventQueue();
      expect(c.read(tabCountProvider(ListTab.failed)), 2);
      var tabHits = 0;
      c.listen(tabCountProvider(ListTab.failed), (_, _) => tabHits++);
      fake.emit(ProgressEvent(items: [], totalSpeed: 5));
      await pumpEventQueue();
      await c.pump();
      expect(c.read(totalSpeedProvider), 5);
      expect(tabHits, 0);
      await fake.downloads.start([4]);
      await pumpEventQueue();
      expect(c.read(tabCountProvider(ListTab.failed)), 1);
    });
  });

  group('details', () {
    test('read on opening, on that row\'s event, and each second while bytes move', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      c.listen(detailsProvider(1), (_, _) {});
      expect((await c.read(detailsProvider(1).future))!.row.id, 1);
      final calls = fake.downloads.detailsCalls;
      expect(calls, [1]);
      fake.update([5], (r) => r);
      await pumpEventQueue();
      expect(calls, [1]);
      fake.update([1], (r) => r);
      await pumpEventQueue();
      expect(calls, [1, 1]);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(calls.length, 3);
      c.read(foregroundProvider.notifier).state = false;
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(calls.length, 3);
    });

    test('no polling when nothing is moving', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      c.listen(detailsProvider(5), (_, _) {});
      await c.read(detailsProvider(5).future);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(fake.downloads.detailsCalls, [5]);
    });

    test('a removed download gives null', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      c.listen(detailsProvider(6), (_, _) {});
      await c.read(detailsProvider(6).future);
      fake.removeRows([6]);
      await pumpEventQueue();
      expect(c.read(detailsProvider(6)).value, isNull);
    });
  });

  group('visibility', () {
    test('is sent 100 ms after the last change, with the foreground flag', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      final v = c.read(visibilityProvider);
      v.show(1);
      v.show(2);
      v.show(2);
      v.hide(2);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(fake.visibleCalls, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(fake.visibleCalls.map((e) => '${e.$1} ${e.$2}'), ['[1, 2] true']);
      v.hide(2);
      c.read(foregroundProvider.notifier).state = false;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect('${fake.visibleCalls.last.$1} ${fake.visibleCalls.last.$2}', '[1] false');
      expect(fake.visibleCalls, hasLength(2));
    });
  });

  group('event streams', () {
    test('system state is there at once, even for a late listener', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      c.read(downloadsApiProvider);
      c.listen(rowsStoreProvider, (_, _) {}); // first subscriber triggers Kotlin's greeting
      await pumpEventQueue();
      final got = await c.read(systemStateProvider.future);
      expect(got.folderLabel, 'Downloads');
    });

    test('page state starts from the browser and follows PageEvents', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      final seen = <String>[];
      c.listen(pageStateProvider, (_, v) => seen.add(v.value?.url ?? ''), fireImmediately: false);
      await pumpEventQueue();
      await fake.browser.load('https://example.com');
      await pumpEventQueue();
      expect(seen, containsAllInOrder(['', 'https://example.com']));
    });

    test('messages, prompts and launches reach their listeners', () async {
      final fake = FakeTrawl();
      final c = await make(fake);
      final got = <Object>[];
      c.listen(messageProvider, (_, v) => got.add(v.value!));
      c.listen(browserPromptProvider, (_, v) => got.add(v.value!));
      c.listen(launchEventProvider, (_, v) => got.add(v.value!));
      c.listen(grabProvider, (_, v) => got.add(v.value!));
      c.listen(speedTestProvider, (_, v) => got.add(v.value!));
      await pumpEventQueue();
      fake.emit(MessageEvent(id: 'E-61', args: {}));
      await pumpEventQueue();
      fake.emit(BrowserPromptEvent(promptId: 'p', type: 'popup', host: 'a.com'));
      await pumpEventQueue();
      fake.emit(
        LaunchEvent(
          action: LaunchAction(kind: 'add', text: 'https://a.com/f.zip'),
        ),
      );
      await pumpEventQueue();
      fake.emit(GrabEvent(files: 1, pagesRead: 1, pagesTotal: 2, running: true));
      await pumpEventQueue();
      fake.emit(SpeedEvent(phase: 'ping', bps: 0, fraction: 0.1));
      await pumpEventQueue();
      expect(got.map((e) => e.runtimeType), [MessageEvent, BrowserPromptEvent, LaunchEvent, GrabEvent, SpeedEvent]);
    });

    test('the launch action that started the app is read once', () async {
      final fake = FakeTrawl()..launch = LaunchAction(kind: 'pasteLink');
      final c = await make(fake);
      expect((await c.read(initialLaunchProvider.future))!.kind, 'pasteLink');
      expect(fake.launch, isNull);
    });
  });
}

extension on DlRow {
  /// A copy of this row under a new id, for events about a download that just arrived.
  DlRow also(int id) => DlRow(
    id: id,
    type: type,
    state: state,
    kind: kind,
    name: 'new-$id',
    totalBytes: totalBytes,
    doneBytes: doneBytes,
    speed: speed,
    etaSec: etaSec,
    percent: percent,
    addedAt: DateTime.now().millisecondsSinceEpoch + 1000,
    host: host,
    canResume: canResume,
    wifiOnly: wifiOnly,
    scheduled: scheduled,
  );
}
