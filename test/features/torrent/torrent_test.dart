import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/app/launch.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/features/add/add_entry.dart';
import 'package:trawl/features/details/details_page.dart';
import 'package:trawl/features/details/fix_sheet.dart';
import 'package:trawl/features/downloads/downloads_page.dart';
import 'package:trawl/features/downloads/widgets/download_row.dart';
import 'package:trawl/features/downloads/widgets/item_sheet.dart';
import 'package:trawl/features/torrent/file_tree.dart';
import 'package:trawl/features/torrent/torrent_entry.dart';
import 'package:trawl/features/torrent/torrent_pill.dart';
import 'package:trawl/features/torrent/torrent_tabs.dart';
import 'package:trawl/shared/widgets/app_icon_button.dart';

import '../../fakes/fake_trawl.dart';
import '../harness.dart';

const _mb = 1024 * 1024;

/// The four rows of board TorrentRows, and a quiet one.
List<DlRow> _rows() => [
  torrentRow(1, '', state: DlState.probing, total: -1, done: 0, torrent: live(gettingInfo: true, peers: 0, seeds: 0)),
  torrentRow(2, 'debian-13-netinst.iso', speed: (1.9 * _mb).round()),
  torrentRow(3, 'open-textbooks-2026', state: DlState.completed, done: 754 * _mb, torrent: live(sharing: true, ratio: 0.42)),
  torrentRow(4, 'field-maps-2026', state: DlState.paused, torrent: live(peers: 0)),
];

FakeTrawl _fake([List<DlRow>? rows]) => FakeTrawl(rows: rows ?? _rows(), catalog: catalog);

Future<Rig> _page(WidgetTester t, Widget page, {FakeTrawl? fake, Brightness b = Brightness.light, double width = 360, double scale = 1, double height = 780}) async {
  final r = await rig(t, fake: fake ?? _fake(), home: (_) => page, brightness: b, textScale: scale, size: Size(width, height));
  await t.pumpWidget(r.app);
  await settle(t);
  return r;
}

Future<Rig> _sheet(WidgetTester t, void Function(BuildContext) open, {FakeTrawl? fake, Brightness b = Brightness.light, double width = 360, double scale = 1}) async {
  final r = await rig(t, fake: fake ?? _fake(), home: (_) => const SizedBox.expand(), brightness: b, textScale: scale, size: Size(width, 780));
  await t.pumpWidget(r.app);
  // The app root has the settings loaded long before anything opens.
  ProviderScope.containerOf(t.element(find.byType(SizedBox).last)).read(settingsProvider);
  await settle(t);
  open(t.element(find.byType(SizedBox).last));
  await settle(t);
  return r;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await settle(t);
}

/// The details page of the board's torrent on [tab].
Future<Rig> _details(WidgetTester t, TorrentTab tab, {FakeTrawl? fake, Brightness b = Brightness.light, double width = 360, double scale = 1, double height = 780}) async {
  final f = fake ?? _fake([torrentRow(8, 'debian-13-netinst.iso', speed: (1.9 * _mb).round())]);
  final r = await _page(t, const DetailsPage(id: 8), fake: f, b: b, width: width, scale: scale, height: height);
  if (tab != TorrentTab.files) {
    await _tap(t, find.text(const ['Files', 'Peers', 'Trackers', 'Info'][tab.index]));
  }
  return r;
}

void _peersOn(FakeTrawl f) => f.engineSettings['tr.showPeers'] = true;

void main() {
  group('sources', () {
    test('magnet links and hashes are torrents, other text is not', () {
      expect(torrentSource('  $sampleMagnet '), sampleMagnet);
      expect(torrentSource('3b245504cf5f11bbdbe1201cea6a6bf45aee1bc0'), 'magnet:?xt=urn:btih:3b245504cf5f11bbdbe1201cea6a6bf45aee1bc0');
      expect(torrentSource('get this: $sampleMagnet'), sampleMagnet);
      expect(torrentSource('https://a.example/f.iso $sampleMagnet'), isNull);
      expect(torrentSource('magnet:?xt=urn:btih:3b24'), isNull);
      expect(torrentSource('https://a.example/f.iso'), isNull);
    });

    test('the tree keeps folders together and sums them', () {
      final n = fileNodes(sampleFiles());
      expect([for (final x in n) (x.name, x.depth)], [('debian-13', 0), ('debian-13-netinst.iso', 1), ('SHA256SUMS', 1), ('README.txt', 1)]);
      expect(n.first.indexes, [0, 1, 2]);
      expect(checkState(n.first, {0, 1}), isNull);
      expect(checkState(n.first, {0, 1, 2}), isTrue);
      expect(checkState(n.first, {}), isFalse);
    });

    test('tracker lines', () {
      final now = DateTime(2026);
      int at(int min) => now.millisecondsSinceEpoch + min * 60000;
      expect(trackerLine(TorrentTracker(url: '', status: 'working', seeds: 31, peers: 12, nextAt: at(24)), now: now), '31 seeds, 12 peers, next in 24 min');
      expect(trackerLine(TorrentTracker(url: '', status: 'failing', seeds: -1, peers: -1, nextAt: at(5)), now: now), 'Not answering, trying again in 5 min');
      expect(trackerLine(TorrentTracker(url: '', status: 'waiting', seeds: -1, peers: -1), now: now), 'Waiting');
    });
  });

  group('goldens', () {
    goldenScreen('TorrentRows', (t, b) async {
      await _page(t, const DownloadsPage(), b: b);
    });
    goldenScreen('TorrentMeta', (t, b) async {
      final f = _fake()..torrents.meta = null;
      await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), fake: f, b: b);
    });
    goldenScreen('TorrentAdd', (t, b) async {
      await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), b: b);
    });
    goldenScreen('TorrentDead', (t, b) async {
      final f = _fake([torrentRow(2, 'debian-13-netinst.iso', torrent: live(quiet: true, peers: 0))]);
      await _sheet(t, (c) => showFixSheet(c, 2), fake: f, b: b);
    });
    goldenScreen('SeedLimits', (t, b) async {
      await _details(t, TorrentTab.info, b: b);
      await _tap(t, find.text('Seeding limits'));
    });
    goldenScreen('TorrentFiles', (t, b) async {
      await _details(t, TorrentTab.files, b: b);
    });
    goldenScreen('TorrentPeers', (t, b) async {
      final f = _fake([torrentRow(8, 'debian-13-netinst.iso', speed: (1.9 * _mb).round())]);
      _peersOn(f);
      await _details(t, TorrentTab.peers, fake: f, b: b);
    });
    goldenScreen('TorrentTrackers', (t, b) async {
      await _details(t, TorrentTab.trackers, b: b);
    });
    goldenScreen('TorrentInfo', (t, b) async {
      await _details(t, TorrentTab.info, b: b, height: 1100);
    });
  });

  group('adding', () {
    testWidgets('start sends the chosen files', (t) async {
      final r = await _sheet(t, (c) => openTorrent(c, source: sampleMagnet));
      expect(find.text('754 MB selected'), findsOneWidget);
      await _tap(t, find.text('Download in order'));
      await _tap(t, find.text('Start'));
      final s = r.fake.torrents.added.single;
      expect(s.source, sampleMagnet);
      expect(s.fileIndexes, [0, 1]);
      expect(s.sequential, true);
      expect(s.startNow, true);
      expect(find.text('Added'), findsOneWidget);
      await t.pump(const Duration(seconds: 8));
    });

    testWidgets('select all, folder and file checkboxes', (t) async {
      final r = await _sheet(t, (c) => openTorrent(c, source: sampleMagnet));
      await _tap(t, find.text('Select all'));
      // The folder row: one tap clears everything under it.
      await _tap(t, find.text('debian-13'));
      expect(find.text('0 B selected'), findsOneWidget);
      await _tap(t, find.text('Start'));
      expect(r.fake.torrents.added, isEmpty);
      await _tap(t, find.text('SHA256SUMS'));
      await _tap(t, find.text('Start'));
      expect(r.fake.torrents.added.single.fileIndexes, [1]);
      await t.pump(const Duration(seconds: 8));
    });

    testWidgets('5,000 files are built as they scroll, and search narrows them', (t) async {
      final f = _fake()
        ..torrents.meta = sampleMeta(files: [for (var i = 0; i < 5000; i++) TorrentFile(index: i, path: 'set/file$i.bin', size: _mb, doneBytes: 0, priority: 1)]);
      await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), fake: f);
      expect(find.byType(FileRow).evaluate().length, lessThan(20));
      await t.enterText(find.byType(TextField), 'file4999');
      await settle(t);
      expect(find.byType(FileRow), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('cancel while waiting tells the engine', (t) async {
      final f = _fake()..torrents.meta = null;
      await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), fake: f);
      await _tap(t, find.text('Cancel'));
      expect(f.log, contains('cancelOpen:$sampleMagnet'));
    });

    testWidgets('the file list takes the place of the waiting view', (t) async {
      final f = _fake()..torrents.meta = null;
      await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), fake: f);
      f.torrents.answer(sampleMeta());
      await settle(t);
      expect(find.text('754 MB selected'), findsOneWidget);
      expect(find.text('Getting torrent info'), findsNothing);
      expect(f.log.where((l) => l.startsWith('cancelOpen')), isEmpty);
    });

    testWidgets('E-55 offers Keep trying, which asks again', (t) async {
      final f = _fake()..torrents.meta = sampleMeta(errorId: 'E-55');
      await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), fake: f);
      await _tap(t, find.text('Keep trying'));
      expect(f.log.where((l) => l.startsWith('open:')).length, 2);
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('a duplicate offers Open it', (t) async {
      final f = _fake()..torrents.meta = sampleMeta(duplicateOf: 2);
      await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), fake: f);
      await _tap(t, find.text('Open it'));
      expect(find.text('stub /download/2'), findsOneWidget);
    });

    testWidgets('with metadata first off a magnet is added at once', (t) async {
      final f = _fake()..engineSettings['tr.metadataFirst'] = false;
      await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), fake: f);
      expect(f.torrents.added.single.source, sampleMagnet);
      expect(f.log.where((l) => l.startsWith('open:')), isEmpty);
      await t.pump(const Duration(seconds: 8));
    });

    testWidgets('with torrent support off nothing opens', (t) async {
      final f = _fake()..engineSettings['tr.enabled'] = false;
      await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), fake: f);
      expect(find.text('Torrent support is off.'), findsOneWidget);
      expect(f.log.where((l) => l.startsWith('open:')), isEmpty);
      await t.pump(const Duration(seconds: 8));
    });

    testWidgets('Add torrent file in the add sheet picks a file', (t) async {
      final r = await _sheet(t, openAdd);
      await _tap(t, find.text('Add torrent file'));
      expect(r.fake.log, contains('pickFile'));
      expect(find.text('debian-13-netinst.iso'), findsOneWidget);
    });

    testWidgets('a magnet link pasted in the add sheet turns it into the torrent sheet', (t) async {
      await _sheet(t, openAdd);
      await _tap(t, find.text('Add link'));
      await t.enterText(find.byType(TextField), sampleMagnet);
      await settle(t);
      expect(find.text('754 MB selected'), findsOneWidget);
    });

    testWidgets('the torrent launch action opens the sheet', (t) async {
      final r = await _sheet(t, (c) => runLaunchAction(c, FakeSystem(FakeTrawl()), LaunchAction(kind: 'torrent', text: sampleMagnet)));
      expect(r.fake.log, contains('open:$sampleMagnet'));
      expect(find.text('754 MB selected'), findsOneWidget);
    });
  });

  group('rows', () {
    testWidgets('words, pill and buttons for each torrent state', (t) async {
      final r = await _page(t, const DownloadsPage());
      expect(find.byType(TorrentPill), findsNWidgets(4));
      expect(find.text('Getting torrent info'), findsOneWidget);
      expect(find.text('Asking peers for the file list'), findsOneWidget);
      expect(find.text('309 of 754 MB · 12 peers'), findsOneWidget);
      expect(find.text('Sharing · ratio 0.42 of 1.0\n12 peers'), findsOneWidget);
      await _tap(t, find.bySemanticsLabel('Stop sharing'));
      expect(r.fake.log, contains('stopSharing:3'));
    });

    testWidgets('a quiet torrent says so and its Fix is the nobody sharing sheet', (t) async {
      final f = _fake([torrentRow(2, 'debian', torrent: live(quiet: true, peers: 0))]);
      await _page(t, const DownloadsPage(), fake: f);
      expect(find.textContaining('Nobody is sharing this right now'), findsOneWidget);
      showFixSheet(t.element(find.byType(DownloadRow)), 2);
      await settle(t);
      await _tap(t, find.text('Pause').last);
      expect(f.log, contains('pause:[2]'));
    });

    testWidgets('add trackers from the nobody sharing sheet', (t) async {
      final f = _fake([torrentRow(2, 'debian', torrent: live(quiet: true))]);
      await _sheet(t, (c) => showFixSheet(c, 2), fake: f);
      await _tap(t, find.text('Add trackers'));
      await t.enterText(find.byType(TextField), 'udp://t.example:1');
      await _tap(t, find.text('Add'));
      expect(f.log, contains('addTrackers:2:udp://t.example:1'));
    });

    testWidgets('the row menu has what fits a torrent', (t) async {
      final f = _fake();
      await _sheet(t, (c) => showItemSheet(c, 2), fake: f);
      for (final no in ['Refresh link', 'Verify checksum', 'Open in browser', 'Copy link', 'Speed limit']) {
        expect(find.text(no), findsNothing, reason: no);
      }
      await _tap(t, find.text('Recheck'));
      expect(f.log, contains('recheck:2'));
    });

    testWidgets('the Torrents chip keeps torrents only, and says so when there are none', (t) async {
      final f = FakeTrawl(rows: [...sampleRows().take(2), torrentRow(20, 'only-torrent')], catalog: catalog);
      await _page(t, const DownloadsPage(), fake: f);
      await t.dragUntilVisible(find.text('Torrents'), find.text('Videos'), const Offset(-100, 0));
      await _tap(t, find.text('Torrents'));
      expect(find.byType(DownloadRow), findsOneWidget);
      f.removeRows([20]);
      await settle(t);
      expect(find.byType(DownloadRow), findsNothing);
      expect(t.takeException(), isNull);
    });

    for (final (w, s) in [(320.0, 1.0), (360.0, 2.0), (320.0, 2.0)]) {
      testWidgets('rows, add sheet and tabs fit at $w dp and ${s}x text', (t) async {
        await _page(t, const DownloadsPage(), width: w, scale: s);
        expect(t.takeException(), isNull);
        await _sheet(t, (c) => openTorrent(c, source: sampleMagnet), width: w, scale: s);
        expect(t.takeException(), isNull);
        final f = _fake([torrentRow(8, 'debian-13-netinst.iso', speed: _mb)]);
        _peersOn(f);
        await _details(t, TorrentTab.files, fake: f, width: w, scale: s, height: 2400);
        for (final tab in ['Peers', 'Trackers', 'Info']) {
          await _tap(t, find.text(tab));
          expect(t.takeException(), isNull, reason: tab);
        }
      });
    }
  });

  group('details', () {
    testWidgets('a tap on a file sets its priority, the checkbox skips it', (t) async {
      final r = await _details(t, TorrentTab.files);
      await _tap(t, find.text('README.txt'));
      await _tap(t, find.text('First'));
      expect(r.fake.log, contains('priority:8:[2]:2'));
      await _tap(t, find.byType(Checkbox).first);
      expect(r.fake.log, contains('priority:8:[0]:0'));
    });

    testWidgets('the menu sends each command and leaves out what does not fit', (t) async {
      final copied = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') copied.add((c.arguments as Map)['text'] as String);
        return null;
      });
      final r = await _details(t, TorrentTab.files);
      Future<void> menu(String item) async {
        await _tap(t, find.byIcon(Icons.more_vert_rounded));
        await _tap(t, find.text(item));
        await t.pump(const Duration(seconds: 8));
      }

      await _tap(t, find.byIcon(Icons.more_vert_rounded));
      for (final no in ['Refresh link', 'Verify checksum', 'Re-download', 'Repair', 'Stop sharing']) {
        expect(find.text(no), findsNothing, reason: no);
      }
      await _tap(t, find.text('Recheck'));
      await menu('Reannounce');
      await menu('Save torrent file');
      await menu('Copy magnet');
      await menu('Copy hash');
      expect(r.fake.log, containsAll(['recheck:8', 'reannounce:8', 'saveTorrentFile:8']));
      expect(copied, [sampleMagnet, '3b245504cf5f11bbdbe1201cea6a6bf45aee1bc0']);
    });

    testWidgets('a sharing torrent can stop sharing', (t) async {
      final f = _fake([torrentRow(8, 'done', state: DlState.completed, done: 754 * _mb, torrent: live(sharing: true, ratio: 0.42))]);
      await _details(t, TorrentTab.files, fake: f);
      await _tap(t, find.text('Stop sharing'));
      expect(f.log, contains('stopSharing:8'));
    });

    testWidgets('peers off says so and can be turned on', (t) async {
      final r = await _details(t, TorrentTab.peers);
      expect(find.text('The peer list is turned off.'), findsOneWidget);
      await _tap(t, find.text('Show peers'));
      expect(r.fake.engineSettings['tr.showPeers'], true);
      expect(find.text('203.0.113.24'), findsOneWidget);
    });

    testWidgets('trackers: add, reannounce, remove', (t) async {
      final r = await _details(t, TorrentTab.trackers);
      await _tap(t, find.text('Reannounce'));
      await _tap(t, find.text('Add trackers'));
      await t.enterText(find.byType(TextField), 'udp://new.example:1');
      await _tap(t, find.text('Add'));
      await _tap(t, find.byWidgetPredicate((w) => w is AppIconButton && w.semanticLabel == 'Tracker actions').first);
      await _tap(t, find.text('Remove tracker'));
      expect(r.fake.log, containsAll(['reannounce:8', 'addTrackers:8:udp://new.example:1', 'removeTracker:8:https://tracker.example.org/announce']));
    });

    testWidgets('info: a finished torrent has nothing to download in order', (t) async {
      final r = await _details(t, TorrentTab.info, height: 1100);
      r.fake.emit(RowsEvent(changed: [r.fake.rows[8]!..state = DlState.completed], removed: [], counts: r.fake.counts()));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Seeding limits'), findsOneWidget);
      expect(find.text('Download in order'), findsNothing);
    });

    testWidgets('info: download in order and seeding limits', (t) async {
      final r = await _details(t, TorrentTab.info, height: 1100);
      await _tap(t, find.text('Download in order'));
      expect(r.fake.log, contains('sequential:8:true'));
      await _tap(t, find.text('Seeding limits'));
      await _tap(t, find.text('Seed on Wi-Fi only'));
      await _tap(t, find.text('Save'));
      expect(r.fake.torrents.limits!.wifiOnly, false);
      expect(r.fake.torrents.limits!.ratio, 1);
    });

    testWidgets('details are read once a second while open', (t) async {
      final r = await _details(t, TorrentTab.files);
      final before = r.fake.torrents.detailsCalls;
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(r.fake.torrents.detailsCalls, before + 2);
    });
  });
}
