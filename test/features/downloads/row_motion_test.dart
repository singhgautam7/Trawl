// The one row layout (D18) and its motion (HANDOFF section 9).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/features/downloads/downloads_page.dart';
import 'package:trawl/features/downloads/widgets/download_row.dart';
import 'package:trawl/features/downloads/widgets/row_motion.dart';
import 'package:trawl/shared/widgets/download_bar.dart';
import 'package:trawl/shared/widgets/file_type_tile.dart';

import '../../fakes/fake_trawl.dart';
import '../support.dart';

DlRow row(int id, DlState state, {String? name, String host = 'archive.org', int? completedAt}) => DlRow(
  id: id,
  type: DlType.http,
  state: state,
  kind: FileKind.video,
  name: name ?? 'file-$id.mp4',
  totalBytes: 412 * 1024 * 1024,
  doneBytes: 100 * 1024 * 1024,
  speed: state == DlState.downloading ? 1024 * 1024 : 0,
  etaSec: 60,
  percent: 250,
  addedAt: 1000000 - id,
  host: host,
  canResume: true,
  wifiOnly: false,
  scheduled: false,
  errorId: state == DlState.failed || state == DlState.needsAction ? 'E-05' : null,
  completedAt: completedAt,
);

/// Two seconds in small steps; wave loops never settle.
Future<void> run(WidgetTester t, [int ms = 2000]) async {
  for (var i = 0; i < ms ~/ 50; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

FakeTrawl fakeOf(List<DlRow> rows) => FakeTrawl(rows: rows, catalog: catalog);

/// No row is part way through anything.
void expectStill(WidgetTester t) {
  expect(find.byType(ExpandCollapse), findsNothing);
  expect(find.descendant(of: find.byType(RowSwap), matching: find.byType(Positioned)), findsNothing);
  for (final o in t.widgetList<Opacity>(find.descendant(of: find.byType(TrawlAnimatedListItem), matching: find.byType(Opacity)))) {
    expect(o.opacity, 1);
  }
}

Future<void> tab(WidgetTester t, String label) async {
  await t.tap(find.textContaining(label).first);
  await t.pump();
}

List<String> mockHaptics(WidgetTester t) {
  final calls = <String>[];
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
    if (c.method == 'HapticFeedback.vibrate') calls.add('${c.arguments}');
    return null;
  });
  TrawlHaptics.enabled = true;
  TrawlHaptics.reset();
  addTearDown(() {
    TrawlHaptics.enabled = false;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });
  return calls;
}

Finder tileOf(String name) => find.descendant(
  of: find.ancestor(of: find.text(name), matching: find.byType(DownloadRow)),
  matching: find.byType(FileTypeTile),
);

Finder inRow(String name, Finder f) => find.descendant(of: find.ancestor(of: find.text(name), matching: find.byType(DownloadRow)), matching: f);

void main() {
  for (final lines in [1, 2]) {
    testWidgets('title and tile sit at the same height in every state, $lines line(s)', (t) async {
      final rows = [
        for (final (i, s) in DlState.values.indexed) row(i + 1, s, name: 'A long file name that needs two lines ${s.name}.mp4', completedAt: 1000),
      ];
      await pumpScreen(t, const DownloadsPage(), fake: fakeOf(rows), height: 2600, prefs: {'ui.nameLines': lines});
      final offsets = <(double, double)>{};
      for (final r in rows) {
        final top = t.getTopLeft(find.ancestor(of: find.text(r.name), matching: find.byType(DownloadRow))).dy;
        offsets.add((t.getTopLeft(find.text(r.name)).dy - top, t.getTopLeft(tileOf(r.name)).dy - top));
      }
      expect(offsets, hasLength(1), reason: '$offsets');
    });
  }

  testWidgets('rows without a bar say more, and never an empty line', (t) async {
    final at = DateTime.now().copyWith(hour: 19, minute: 52).millisecondsSinceEpoch;
    await pumpScreen(t, const DownloadsPage(), fake: fakeOf([row(1, DlState.completed, completedAt: at), row(2, DlState.queued), row(3, DlState.completed, host: '')]));
    expect(find.text('412 MB · archive.org'), findsOneWidget);
    expect(find.text('Downloaded today, 7:52 PM'), findsOneWidget);
    expect(find.text('Queued · 412 MB'), findsOneWidget);
    expect(find.text('archive.org'), findsOneWidget);
    expect(find.text('412 MB'), findsOneWidget);
    expect(find.text(''), findsNothing);
  });

  testWidgets('no overflow at 320 dp and 200% text, in every state', (t) async {
    final rows = [for (final (i, s) in DlState.values.indexed) row(i + 1, s, completedAt: 1000)];
    await pumpScreen(t, const DownloadsPage(), fake: fakeOf(rows), textScale: 2, width: 320, height: 4000);
    expect(t.takeException(), isNull);
  });

  for (final level in MotionLevel.values) {
    group(level.name, () {
      testWidgets('pause, resume, merge and fail end in the new state', (t) async {
        final f = fakeOf([row(1, DlState.downloading)]);
        await pumpScreen(t, const DownloadsPage(), fake: f, level: level);
        for (final (state, button) in [
          (DlState.paused, 'Resume'),
          (DlState.downloading, 'Pause'),
          (DlState.merging, 'Pause'),
          (DlState.needsAction, 'Fix'),
        ]) {
          f.update([1], (r) => row(1, state));
          await run(t);
          expect(find.bySemanticsLabel(button), findsWidgets, reason: state.name);
          expect(find.byType(DownloadBar), findsOneWidget, reason: state.name);
          expect(t.widget<DownloadBar>(find.byType(DownloadBar)).mode, barMode(row(1, state)));
        }
        expect(t.takeException(), isNull);
      });

      testWidgets('the bar opens when it appears and closes when it goes', (t) async {
        final f = fakeOf([row(1, DlState.queued)]);
        await pumpScreen(t, const DownloadsPage(), fake: f, level: level);
        expect(find.byType(DownloadBar), findsNothing);
        f.update([1], (r) => row(1, DlState.downloading));
        await run(t);
        expect(find.byType(DownloadBar), findsOneWidget);
        f.update([1], (r) => row(1, DlState.queued));
        await run(t);
        expect(find.byType(DownloadBar), findsNothing);
        expect(find.text('archive.org'), findsOneWidget);
      });

      testWidgets('on All a finished row stays and gets its type back', (t) async {
        final haptics = mockHaptics(t);
        final f = fakeOf([row(1, DlState.downloading), row(2, DlState.downloading)]);
        await pumpScreen(t, const DownloadsPage(), fake: f, level: level);
        f.update([1, 2], (r) => row(r.id, DlState.completed, completedAt: 1000));
        await run(t, 250);
        final check = inRow('file-1.mp4', find.byIcon(Icons.check_rounded));
        expect(check, level == MotionLevel.off ? findsNothing : findsOneWidget);
        if (level != MotionLevel.off) {
          final fades = t.widgetList<FadeTransition>(find.ancestor(of: check, matching: find.byType(FadeTransition)));
          expect(fades.every((f) => f.opacity.value == 1), isTrue, reason: 'the check is solid well before its hold ends');
        }
        await run(t);
        expect(find.byType(DownloadRow), findsNWidgets(2));
        expect(find.byType(DownloadBar), findsNothing);
        expect(inRow('file-1.mp4', find.byIcon(Icons.movie_rounded)), findsOneWidget);
        expect(haptics, hasLength(1));
      });

      testWidgets('a finished row leaves Downloading only after the hold', (t) async {
        final f = fakeOf([row(1, DlState.downloading), row(2, DlState.downloading)]);
        await pumpScreen(t, const DownloadsPage(), fake: f, level: level);
        await tab(t, 'Downloading');
        await run(t);
        f.update([1], (r) => row(1, DlState.completed, completedAt: 1000));
        await run(t, 500);
        expect(find.text('file-1.mp4'), level == MotionLevel.off ? findsNothing : findsOneWidget);
        await run(t);
        expect(find.text('file-1.mp4'), findsNothing);
        expect(find.text('file-2.mp4'), findsOneWidget);
      });

      testWidgets('new, removed and returning rows end where they should', (t) async {
        final f = fakeOf([row(2, DlState.paused)]);
        await pumpScreen(t, const DownloadsPage(), fake: f, level: level);
        f.rows[1] = row(1, DlState.paused);
        f.emit(RowsEvent(changed: [f.rows[1]!], removed: [], counts: f.counts()));
        await run(t);
        expect(find.byType(DownloadRow), findsNWidgets(2));
        expectStill(t);
        f.removeRows([1]);
        await run(t);
        expect(find.text('file-1.mp4'), findsNothing);
        f.rows[1] = row(1, DlState.paused);
        f.emit(RowsEvent(changed: [f.rows[1]!], removed: [], counts: f.counts()));
        await run(t);
        expect(find.text('file-1.mp4'), findsOneWidget);
        expectStill(t);
        f.removeRows([1, 2]);
        await run(t);
        expect(find.byType(DownloadRow), findsNothing);
        expect(find.text('No downloads yet'), findsOneWidget);
      });

      testWidgets('a new sort order moves the rows there and holds the scroll', (t) async {
        final rows = [for (var i = 1; i <= 40; i++) row(i, DlState.paused, name: 'file-${(41 - i).toString().padLeft(2, '0')}.mp4')];
        await pumpScreen(t, const DownloadsPage(), fake: fakeOf(rows), level: level);
        await t.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await run(t);
        double offset() => t.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
        final before = offset();
        final shownBefore = t.widgetList<DownloadRow>(find.byType(DownloadRow)).map((r) => r.id).toList();
        final settings = ProviderScope.containerOf(t.element(find.byType(DownloadsPage))).read(settingsProvider.notifier);
        settings.setSetting('ui.sortOrder', 'name');
        await t.pump();
        await t.pump(const Duration(milliseconds: 20));
        expect(t.hasRunningAnimations, level != MotionLevel.off);
        await run(t);
        expect(offset(), before);
        final shown = t.widgetList<DownloadRow>(find.byType(DownloadRow)).map((r) => r.id).toList();
        expect(shown, isNot(shownBefore));
        expect(shown, [...shown]..sort((a, b) => b.compareTo(a)));
        expect(t.hasRunningAnimations, isFalse);
        expect(t.takeException(), isNull);
      });

      testWidgets('nothing animates on first build, scroll or tab change', (t) async {
        final rows = [for (var i = 1; i <= 20; i++) row(i, i.isEven ? DlState.paused : DlState.completed, completedAt: 1000)];
        await pumpScreen(t, const DownloadsPage(), fake: fakeOf(rows), level: level);
        expectStill(t);
        await t.drag(find.byType(CustomScrollView), const Offset(0, -900));
        await t.pump();
        expectStill(t);
        await t.drag(find.byType(CustomScrollView), const Offset(0, 900));
        await run(t);
        await tab(t, 'Queued');
        await t.pump(const Duration(milliseconds: 10));
        expectStill(t);
        await run(t);
        await tab(t, 'All');
        expectStill(t);
      });
    });
  }
}
