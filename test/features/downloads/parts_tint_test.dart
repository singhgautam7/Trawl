// The tint behind a row for its finished ranges (HANDOFF rule 16).
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/features/downloads/downloads_page.dart';
import 'package:trawl/features/downloads/widgets/parts_tint.dart';
import 'package:trawl/shared/widgets/app_icon_button.dart';

import '../../fakes/fake_trawl.dart';
import '../support.dart';

DlRow _with(DlRow r, {DlState? state, Int32List? fill, DlType? type, FileKind? kind, String? name, TorrentLive? torrent}) => DlRow(
  id: r.id, type: type ?? r.type, state: state ?? r.state, kind: kind ?? r.kind, name: name ?? r.name,
  totalBytes: r.totalBytes, doneBytes: r.doneBytes, speed: r.speed, etaSec: r.etaSec, percent: r.percent,
  addedAt: r.addedAt, host: r.host, canResume: r.canResume, wifiOnly: r.wifiOnly, scheduled: r.scheduled,
  fill: fill, torrent: torrent,
);

void main() {
  test('gaps under 8 dp join, and every other edge is where the part ends', () {
    // 400 dp wide: a gap of 4 dp, then one of 40.
    expect(tintBands(const PartsFill.ranges([0, .24, .25, .5, .6, .6, .6, 1]), 400), [(0.0, 200.0, 1.0), (240.0, 400.0, 1.0)]);
    final cells = tintBands(PartsFill.cells(PartsFill.density([1, 0])), 400);
    expect(cells.length, 20);
    expect((cells.first, cells.last), ((0.0, 20.0, 1.0), (380.0, 400.0, 0.0)));
  });

  test('ends move forward, joined ranges do not flash, and nothing passes what is finished', () {
    const from = PartsFill.ranges([0, .2, .25, .4]);
    expect(PartsFill.lerp(from, const PartsFill.ranges([0, .24, .25, .4]), .5).values[1], closeTo(.22, 1e-9));
    expect(PartsFill.lerp(from, const PartsFill.ranges([0, .5]), 0).values, [0, .4]);
    expect(PartsFill.lerp(from, const PartsFill.ranges([0, .5]), 1.04).values, [0, .5]);
  });

  test('a torrent has 20 cells whatever comes in', () {
    for (final n in [1, 7, 20, 48]) {
      final d = PartsFill.density(List.filled(n, .5));
      expect(d.length, 20);
      expect(d.every((v) => (v - .5).abs() < 1e-9), isTrue, reason: '$n');
    }
    final half = PartsFill.density([for (var i = 0; i < 48; i++) i < 24 ? 1.0 : 0.0]);
    expect(half, [for (var i = 0; i < 20; i++) closeTo(i < 10 ? 1 : 0, 1e-9)]);
  });

  test('only a downloading or paused row is tinted', () {
    final r = sampleRows().first;
    for (final s in DlState.values) {
      expect(isTinted(_with(r, state: s), const [0, 5000]), s == DlState.downloading || s == DlState.paused, reason: s.name);
    }
    expect(isTinted(r, null), isFalse);
  });

  List<DlRow> rows() {
    final all = {for (final r in boardRows()) r.id: r};
    return [
      all[1]!,
      all[2]!,
      all[5]!,
      _with(
        all[7]!,
        state: DlState.downloading, type: DlType.torrent, kind: FileKind.torrent, name: 'debian-13-netinst.iso',
        torrent: TorrentLive(peers: 12, seeds: 4, upSpeed: 0, ratio: 0, sharing: false, seedRatio: 0, gettingInfo: false, quiet: false),
        fill: Int32List.fromList([for (var i = 0; i < 48; i++) (i * 37 + 20) % 90]),
      ),
    ];
  }

  for (final b in Brightness.values) {
    testWidgets('tints ${b.name}', (t) async {
      await pumpScreen(t, const DownloadsPage(), fake: FakeTrawl(rows: rows(), catalog: catalog), brightness: b, height: 780);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/downloads_tints.${b.name}.png'));
    });
  }

  testWidgets('a progress event brings the tint, and the speed and neutral buttons get stronger with it', (t) async {
    final r = _with(boardRows().first);
    final fake = FakeTrawl(rows: [r], catalog: catalog);
    await t.pumpWidget(await screenApp(const DownloadsPage(), fake: fake));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    bool onTint() => t.widgetList<AppIconButton>(find.byType(AppIconButton)).where((w) => w.semanticLabel == 'Pause').single.onTint;
    Color speed() => t.widgetList<Text>(find.textContaining('MB/s')).first.style!.color!;
    final cs = Theme.of(t.element(find.byType(DownloadsPage))).colorScheme;
    expect(onTint(), isFalse);
    expect(speed(), cs.primary);
    fake.emit(ProgressEvent(
      items: [DlProgress(id: r.id, doneBytes: r.doneBytes, speed: r.speed, etaSec: r.etaSec, percent: r.percent, fill: Int32List.fromList([0, 2000, 5000, 7000]))],
      totalSpeed: r.speed,
    ));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(onTint(), isTrue);
    expect(speed(), cs.secondary);
    expect(find.descendant(of: find.byType(PartsTint), matching: find.byType(CustomPaint)), findsOneWidget);
  });
}
