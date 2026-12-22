import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/features/details/details_routes.dart';
import 'package:trawl/features/details/details_widgets.dart' show PartsList;
import 'package:trawl/features/details/fix_sheet.dart';
import 'package:trawl/features/details/refresh_link_sheet.dart';
import 'package:trawl/features/details/sign_in_sheet.dart';
import 'package:trawl/shared/widgets/part_map.dart';

import '../../fakes/fake_trawl.dart';
import '../harness.dart';

DlDetails _details(
  DlRow r, {
  List<PartInfo> parts = const [],
  List<TrackInfo> tracks = const [],
  String url = 'https://releases.example.org/24.04.2/ubuntu-24.04.2-desktop-amd64.iso',
  String folder = 'Download/Trawl/Programs',
  String? sum,
  bool? sumOk,
  String? quality,
  int? http,
}) => DlDetails(
  row: r,
  url: url,
  folderLabel: folder,
  parts: parts,
  tracks: tracks,
  headers: const [],
  avgSpeed: 7900000,
  activeMs: 468000,
  retries: 1,
  warnings: const [],
  expectedChecksum: sum,
  checksumType: sum == null ? null : 'sha256',
  actualChecksum: sumOk == null ? null : sum,
  checksumOk: sumOk,
  startedAt: DateTime.now().millisecondsSinceEpoch,
  quality: quality,
  container: quality == null ? null : 'MP4',
  httpCode: http,
);

List<PartInfo> _parts(List<double> f, {int each = 100}) => [
  for (final (i, v) in f.indexed) PartInfo(index: i, start: i * each, end: (i + 1) * each - 1, done: (v * each).round(), active: v < 1, speed: v < 1 ? ((1.5 - i / 20) * 1024 * 1024).round() : 0),
];

TrackInfo _track(String role, String label, int bytes, int done, int total, [int fill = 100]) => TrackInfo(
  role: role,
  label: label,
  bytes: bytes,
  piecesDone: done,
  piecesTotal: total,
  cells: Uint8List.fromList([for (var i = 0; i < 48; i++) i * 100 ~/ 48 < fill ? 100 : 0]),
);

Future<Rig> _page(WidgetTester t, Brightness b, int id, DlDetails Function(DlRow) make, {FakeTrawl? fake, Size? size}) async {
  final f = fake ?? FakeTrawl(catalog: catalog);
  final d = make(f.rows[id]!);
  final api = Scripted(f, details_: {id: d});
  final r = await rig(t, fake: f, downloads: api, brightness: b, routes: detailsRoutes, home: (_) => const SizedBox.shrink(), size: size ?? const Size(360, 780));
  await t.pumpWidget(r.app);
  await t.pump();
  r.router.push(Routes.details(id));
  await settle(t, 1200);
  return r;
}

void main() {
  goldenScreen('details', (t, b) => _page(t, b, 1, (r) => _details(
    r,
    parts: _parts([1, .88, .71, .64, .52, .47, .44, .38], each: 791886234),
    sum: '2561fa5551a8a570d8cc062647fadc0793f9de1ee16603328cbd20f2b7ce1ffa',
  )));

  goldenScreen('details_done', (t, b) async {
    final f = FakeTrawl(catalog: catalog);
    await _page(t, b, 6, (r) => _details(r, folder: 'Download/Trawl/Videos', parts: _parts(List.filled(8, 1)), sum: '9f2c41d07be85a63c1ee04d2a7b89f5630c4d7e18ab2f95c6d013e74b8a25f91', sumOk: true), fake: f, size: const Size(360, 972));
  }, height: 972);

  goldenScreen('details_failed', (t, b) async {
    final f = FakeTrawl(catalog: catalog);
    await _page(t, b, 4, (r) => _details(r, url: 'https://cdn.example.net/setup-tool-v3.apk?token=t1', http: 410), fake: f, size: const Size(360, 958));
  }, height: 958);

  goldenScreen('details_stream', (t, b) => _page(t, b, 2, (r) => _details(
    r,
    quality: '1080p',
    tracks: [_track('video', 'Video', 1000000000, 164, 400, 40), _track('audio', 'English', 84000000, 164, 400, 40), _track('subtitle', 'English', 0, 1, 1), _track('subtitle', 'Hindi', 0, 1, 1)],
  ), fake: FakeTrawl(catalog: catalog)..rows[2] = copyRow(FakeTrawl(catalog: catalog).rows[2]!, state: DlState.downloading, speed: 7 * mb)));

  goldenScreen('details_merging', (t, b) => _page(t, b, 2, (r) => _details(
    r,
    quality: '1080p',
    tracks: [_track('video', 'Video', 1000000000, 400, 400), _track('audio', 'English', 84000000, 400, 400), _track('subtitle', 'English', 0, 2, 2)],
  ), size: const Size(360, 841)), height: 841);

  testWidgets('ui.showParts off hides the parts map', (t) async {
    for (final show in [true, false]) {
      final f = FakeTrawl(catalog: catalog);
      await _page(t, Brightness.light, 1, (r) => _details(r, parts: _parts([1, .5])), fake: f);
      final scope = ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
      await scope.read(settingsProvider.notifier).setSetting('ui.showParts', show);
      await settle(t);
      expect(find.byType(PartMap), show ? findsOneWidget : findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });

  // Fix sheets.
  Future<void> fix(WidgetTester t, Brightness b, int id, {FakeTrawl? fake}) async {
    final f = fake ?? FakeTrawl(catalog: catalog);
    final r = await rig(t, fake: f, brightness: b, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => showFixSheet(c, id));
    await settle(t);
  }

  goldenScreen('fix_web_page', (t, b) => fix(t, b, 9));
  goldenScreen('fix_expired', (t, b) => fix(t, b, 4));

  Future<void> sheet(WidgetTester t, Brightness b, void Function(BuildContext) open, {FakeTrawl? fake}) async {
    final r = await rig(t, fake: fake, brightness: b, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, open);
    await settle(t);
  }

  goldenScreen('refresh_link', (t, b) => sheet(t, b, (c) => showRefreshLinkSheet(c, 4)));
  goldenScreen('refresh_link_done', (t, b) => sheet(t, b, (c) => showRefreshLinkSheet(c, 6)));
  goldenScreen('sign_in', (t, b) => sheet(t, b, (c) => showSignInSheet(c, 9)));

  testWidgets('the parts list shows 8 parts, then all of them; one part has no list', (t) async {
    await _page(t, Brightness.light, 1, (r) => _details(r, parts: _parts(List.filled(11, .5), each: 1 << 20)), size: const Size(360, 1600));
    expect(find.text('7 to 8 MB'), findsOneWidget);
    expect(find.text('10 to 11 MB'), findsNothing);
    await t.tap(find.text('Show all'));
    await settle(t, 600);
    expect(find.text('10 to 11 MB'), findsOneWidget);
    expect(find.text('Show all'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await _page(t, Brightness.light, 1, (r) => _details(r, parts: _parts([.5])));
    expect(find.byType(PartsList), findsNothing);
  });
}
