import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/features/downloads/downloads_page.dart';
import 'package:trawl/shared/widgets/app_button.dart';
import 'package:trawl/shared/widgets/status_tabs.dart';
import 'package:trawl/features/downloads/downloads_state.dart';
import 'package:trawl/features/downloads/widgets/download_row.dart';

import '../../fakes/fake_trawl.dart';
import '../support.dart';

/// The fake plus a log of the commands it ignores.
class LoggingDownloads extends FakeDownloads {
  LoggingDownloads(super.t);
  @override
  Future<CommandResult> rename(int id, String name) async {
    t.log.add('rename:$id:$name');
    return ok();
  }

  @override
  Future<CommandResult> setSpeedLimit(int id, int? bytesPerSec) async {
    t.log.add('limit:$id:$bytesPerSec');
    return ok();
  }

  @override
  Future<CommandResult> reorder(int id, int? beforeId) async {
    t.log.add('reorder:$id:$beforeId');
    return ok();
  }

  @override
  Future<CommandResult> setScheduled(List<int> ids, bool scheduled) async {
    t.log.add('schedule:$ids');
    return ok();
  }

  @override
  Future<CommandResult> open(int id) async {
    t.log.add('open:$id');
    return ok();
  }
}

/// Never answers a list, so the loading state stays.
class StuckDownloads extends FakeDownloads {
  StuckDownloads(super.t);
  @override
  Future<List<DlRow>> list(DlQuery q) => Completer<List<DlRow>>().future;
}

FakeTrawl _only(List<int> ids) => FakeTrawl(rows: [for (final r in boardRows()) if (ids.contains(r.id)) r], catalog: catalog);

List<Override> _logging(FakeTrawl f) => [downloadsApiProvider.overrideWithValue(LoggingDownloads(f))];

Finder get _more => find.byTooltip('More actions');

/// A golden after [steps], with the page in front.
void golden(String name, Future<void> Function(WidgetTester t) steps, {FakeTrawl Function()? fake, bool stuck = false, double height = 780}) {
  for (final b in Brightness.values) {
    testWidgets('$name ${b.name}', (t) async {
      final f = fake?.call() ?? FakeTrawl(rows: boardRows(), catalog: catalog);
      await pumpScreen(t, const DownloadsPage(), fake: f, brightness: b, height: height, overrides: stuck ? [downloadsApiProvider.overrideWithValue(StuckDownloads(f))] : _logging(f));
      await steps(t);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.${b.name}.png'));
      await drainSnack(t);
    });
  }
}

Future<void> tapTab(WidgetTester t, String label) async {
  // The tabs scroll sideways; Downloaded and Failed start off screen.
  if (const {'Downloaded', 'Failed'}.contains(label)) {
    await t.drag(find.byType(StatusTabs), const Offset(-400, 0));
    await t.pump();
  }
  await t.tap(find.text(label).first);
  await settle(t);
}

Future<void> search(WidgetTester t, String text) async {
  await t.tap(find.byIcon(Icons.search_rounded).first);
  await settle(t);
  await t.enterText(find.byType(TextField), text);
  await settle(t);
}

Future<void> openItem(WidgetTester t, int index) async {
  await t.tap(_more.at(index));
  await settle(t);
}

Future<void> select3(WidgetTester t) async {
  await t.longPress(find.text('ubuntu-24.04.2-desktop-amd64.iso'));
  await settle(t);
  await t.tap(find.text('photos-goa-trip.zip'));
  await t.tap(find.text('dataset-2026-q4.zip'));
  await settle(t);
}

void main() {
  golden('downloads_all', (t) async {});
  golden('downloads_scrolled', (t) async {
    await t.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await settle(t);
  });
  golden('downloads_tall', (t) async {}, height: 1700);
  golden('downloads_downloading', (t) => tapTab(t, 'Downloading'));
  golden('downloads_queued', (t) => tapTab(t, 'Queued'));
  golden('downloads_done', (t) => tapTab(t, 'Downloaded'));
  golden('downloads_failed', (t) => tapTab(t, 'Failed'));
  golden('downloads_search', (t) => search(t, 'iso'));
  golden('downloads_search_none', (t) => search(t, 'invoice'));
  golden('downloads_select', select3);
  golden('downloads_menu', (t) async {
    await t.tap(find.byIcon(Icons.more_vert_rounded).first);
    await settle(t);
  });
  golden('downloads_sort', (t) async {
    await t.tap(find.byIcon(Icons.tune_rounded));
    await settle(t);
  });
  golden('downloads_item', (t) => openItem(t, 0));
  golden('downloads_item_done', (t) => openItem(t, 5));
  golden('downloads_item_failed', (t) => openItem(t, 3));
  golden('downloads_limit', (t) async {
    await openItem(t, 0);
    await t.tap(find.text('Speed limit'));
    await settle(t);
  });
  golden('downloads_rename', (t) async {
    await openItem(t, 5);
    await t.tap(find.text('Rename'));
    await settle(t);
  });
  golden('downloads_move', (t) async {
    await openItem(t, 5);
    await t.tap(find.text('Move'));
    await settle(t);
    await t.tap(find.text('Choose a folder'));
    await settle(t);
  });
  golden('downloads_remove', (t) async {
    await openItem(t, 5);
    await t.tap(find.text('Remove'));
    await settle(t);
  });
  golden('downloads_undo', (t) async {
    await openItem(t, 5);
    await t.tap(find.text('Remove'));
    await settle(t);
    await t.tap(find.text('Remove').last);
    await t.pump(const Duration(milliseconds: 500));
    await settle(t);
  });
  golden('downloads_loading', (t) async {}, stuck: true);
  golden('downloads_empty_all', (t) async {}, fake: () => _only([]));
  golden('downloads_empty_active', (t) => tapTab(t, 'Downloading'), fake: () => _only([5, 6, 4]));
  golden('downloads_empty_queued', (t) => tapTab(t, 'Queued'), fake: () => _only([1, 6, 4]));
  golden('downloads_empty_done', (t) => tapTab(t, 'Downloaded'), fake: () => _only([1, 7, 4]));
  golden('downloads_empty_failed', (t) => tapTab(t, 'Failed'), fake: () => _only([1, 6, 7]));
  golden('downloads_empty_type', (t) => tapTab(t, 'Music'), fake: () => _only([1, 4, 5, 6]));

  testWidgets('Pause and Resume send their commands', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f, overrides: _logging(f));
    await t.tap(find.byTooltip('Pause').first);
    await settle(t);
    expect(f.log, contains('pause:[1]'));
    await t.tap(find.byTooltip('Resume').first);
    await settle(t);
    expect(f.log, contains('start:[1]'));
    await t.tap(find.byTooltip('Open').first);
    await settle(t);
    expect(f.log, contains('open:6'));
  });

  testWidgets('tapping a row opens its details', (t) async {
    final v = Visited();
    await pumpScreen(t, const DownloadsPage(), visited: v);
    await t.tap(find.text('photos-goa-trip.zip'));
    await settle(t);
    expect(v.paths, ['/download/3']);
  });

  testWidgets('tabs ask for their own list and keep the counts', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    final c = await pumpScreen(t, const DownloadsPage(), fake: f);
    await tapTab(t, 'Failed');
    expect(f.downloads.listCalls.last.tab, ListTab.failed);
    expect(c.read(listFilterProvider).tab, ListTab.failed);
    expect(find.text('setup-tool-v3.apk'), findsOneWidget);
    expect(find.text('ubuntu-24.04.2-desktop-amd64.iso'), findsNothing);
  });

  testWidgets('search asks for the words and clearing it brings the list back', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f);
    await search(t, 'iso');
    expect(f.downloads.listCalls.last.text, 'iso');
    expect(find.text('2 downloads'), findsOneWidget);
    await t.enterText(find.byType(TextField), '');
    await settle(t);
    expect(find.text('photos-goa-trip.zip'), findsOneWidget);
  });

  testWidgets('selection: each bar command goes only to the downloads it fits', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f, overrides: _logging(f));
    await select3(t);
    expect(find.text('3 selected'), findsOneWidget);
    // Downloading and waiting can be paused, the paused one can't.
    await t.tap(find.text('Pause'));
    await settle(t);
    expect(f.log, contains('pause:[1, 3]'));
    // The fake paused them, and the bar follows.
    expect(find.text('Pause'), findsNothing);
    await t.tap(find.text('Resume'));
    await settle(t);
    expect(f.log, contains('start:[1, 3, 5]'));
    await t.tap(find.text('Schedule'));
    await settle(t);
    expect(f.log, contains('schedule:[1, 3, 5]'));
    await t.tap(find.byTooltip('More options'));
    await settle(t);
    await t.tap(find.text('Share links'));
    await settle(t);
    expect(f.log, contains('shareLinks:[1, 3, 5]'));
    expect(find.textContaining('selected'), findsNothing);
  });

  testWidgets('a re-download asks before it deletes a finished file', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f, overrides: _logging(f));
    final done = boardRows().firstWhere((r) => r.state == DlState.completed && r.torrent == null);
    await t.scrollUntilVisible(find.text(done.name), 100, scrollable: find.byType(Scrollable).first);
    await t.longPress(find.text(done.name));
    await settle(t);
    await t.tap(find.text('Re-download'));
    await settle(t);
    expect(find.text('Download this again?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await settle(t);
    expect(f.log.where((l) => l.startsWith('redownload')), isEmpty);
    expect(find.text('1 selected'), findsOneWidget);
    await t.tap(find.text('Re-download'));
    await settle(t);
    await t.tap(find.text('Re-download').last);
    await settle(t);
    expect(f.log, contains('redownload:${done.id}'));
  });

  testWidgets('selection moves and resizes nothing, and taking the last one out ends it', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f, overrides: _logging(f));
    await t.drag(find.byType(CustomScrollView), const Offset(0, -60));
    await settle(t);
    Finder row(int id) => find.byWidgetPredicate((w) => w is DownloadRow && w.id == id);
    List<Rect> rects() => [for (final id in [1, 3, 5]) t.getRect(row(id)), t.getRect(find.byType(StatusTabs))];
    final before = rects();

    await t.longPress(find.text('photos-goa-trip.zip'));
    await settle(t);
    expect(find.text('1 selected'), findsOneWidget);
    expect(rects(), before);
    // The row's own buttons are still there, and dead.
    await t.tapAt(t.getCenter(find.descendant(of: row(1), matching: find.byIcon(Icons.more_vert_rounded))));
    await settle(t);
    expect(find.text('2 selected'), findsOneWidget);
    await t.tap(find.text('ubuntu-24.04.2-desktop-amd64.iso'));
    await settle(t);

    await t.tap(find.text('photos-goa-trip.zip'));
    await settle(t);
    expect(find.textContaining('selected'), findsNothing);
    expect(rects(), before);
  });

  testWidgets('remove asks, removes, and Undo brings it back', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f, overrides: _logging(f));
    await openItem(t, 5);
    await t.tap(find.text('Remove'));
    await settle(t);
    expect(find.text('Remove this download?'), findsOneWidget);
    await t.tap(find.text('Remove').last);
    await t.pump(const Duration(milliseconds: 400));
    await settle(t);
    expect(f.log, contains('remove:[6]'));
    expect(find.text('Big Buck Bunny 720p.mp4'), findsNothing);
    expect(find.text('Removed. File deleted.'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(f.log, contains('undoRemove:[6]'));
    expect(find.text('Big Buck Bunny 720p.mp4'), findsOneWidget);
    await drainSnack(t);
  });

  testWidgets('rename sends the new name with its extension', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f, overrides: _logging(f));
    await openItem(t, 5);
    await t.tap(find.text('Rename'));
    await settle(t);
    await t.enterText(find.widgetWithText(TextField, 'Name'), 'Bunny');
    await t.tap(find.widgetWithText(AppButton, 'Rename'));
    await settle(t);
    expect(f.log, contains('rename:6:Bunny.mp4'));
  });

  testWidgets('a speed limit is sent in bytes a second', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f, overrides: _logging(f));
    await openItem(t, 0);
    await t.tap(find.text('Speed limit'));
    await settle(t);
    await t.ensureVisible(find.text('2 MB/s'));
    await t.tap(find.text('2 MB/s'));
    await t.pump();
    await t.tap(find.text('Set limit'));
    await settle(t);
    expect(f.log, contains('limit:1:2097152'));
  });

  testWidgets('the filter sheet narrows the list to a type and resets', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    final c = await pumpScreen(t, const DownloadsPage(), fake: f);
    await t.tap(find.byIcon(Icons.tune_rounded));
    await settle(t);
    await t.tap(find.text('Music').last);
    await settle(t);
    expect(find.text('Show 1 download'), findsOneWidget);
    await t.tap(find.text('Reset'));
    await settle(t);
    expect(c.read(listFilterProvider).kinds, isEmpty);
  });

  testWidgets('a progress event does not rebuild rows, only bars and numbers', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f);
    final before = DownloadRow.debugBuilds;
    expect(find.text('8.4 MB/s'), findsOneWidget);
    f.emit(ProgressEvent(items: [DlProgress(id: 1, doneBytes: 4 * 1024 * 1024 * 1024, speed: 6 * 1024 * 1024, etaSec: 120, percent: 700)], totalSpeed: 8 * 1024 * 1024));
    await settle(t);
    expect(find.text('6 MB/s'), findsOneWidget);
    expect(DownloadRow.debugBuilds, before);
  });

  testWidgets('the list does not jump when progress arrives', (t) async {
    final f = FakeTrawl(rows: boardRows(), catalog: catalog);
    await pumpScreen(t, const DownloadsPage(), fake: f);
    final y = t.getTopLeft(find.text('photos-goa-trip.zip')).dy;
    f.emit(ProgressEvent(items: [DlProgress(id: 1, doneBytes: 4 * 1024 * 1024 * 1024, speed: 6 * 1024 * 1024, etaSec: 120, percent: 700)], totalSpeed: 0));
    await settle(t);
    expect(t.getTopLeft(find.text('photos-goa-trip.zip')).dy, y);
  });

  testWidgets('works at 320 dp and 200% text', (t) async {
    await pumpScreen(t, const DownloadsPage(), textScale: 2, width: 320);
    expect(t.takeException(), isNull);
  });
}
