import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/features/add/add_entry.dart';
import 'package:trawl/features/add/add_routes.dart';
import 'package:trawl/features/add/field_pages.dart';
import 'package:trawl/features/details/fix_sheet.dart';

import '../../fakes/fake_trawl.dart';
import '../harness.dart';

const _zip = 'https://releases.example.org/tiles/map-tiles.zip';

void main() {
  testWidgets('typing a link checks it and Add now sends it', (t) async {
    final f = FakeTrawl(catalog: catalog);
    final api = Scripted(f, probes: {_zip: probeInfo(_zip)});
    final r = await rig(t, fake: f, downloads: api, routes: addRoutes, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => openAdd(c));
    await t.tap(find.text('Add link'));
    await settle(t);
    await t.enterText(find.byType(TextField), _zip);
    await settle(t, 800);
    expect(api.probed, [_zip]);
    await t.tap(find.text('Add now'));
    await settle(t);
    expect(api.added.single.url, _zip);
    expect(f.log, contains('add:$_zip'));
    expect(find.text('Added'), findsOneWidget);
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('a duplicate link shows the existing download and does not add', (t) async {
    final f = FakeTrawl(catalog: catalog);
    const u = 'https://podcasts.example.com/podcast-ep-148.mp3';
    final api = Scripted(f, probes: {u: probeInfo(u, duplicateOf: 7)});
    final r = await rig(t, fake: f, downloads: api, routes: addRoutes, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => openAdd(c, text: u));
    await settle(t);
    expect(find.text('Already in your list'), findsOneWidget);
    expect(find.text('Queued 2nd \u00b7 58 MB'), findsOneWidget);
    expect(api.added, isEmpty);
  });

  testWidgets('the editor sends the chosen name and Wi-Fi switch', (t) async {
    final f = FakeTrawl(catalog: catalog);
    final api = Scripted(f);
    final r = await rig(t, fake: f, downloads: api, routes: addRoutes, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => GoRouterX.go(c, probeInfo(_zip)));
    await t.enterText(find.byType(TextField).first, 'tiles');
    await t.tap(find.text('Wi-Fi only'));
    await t.pump();
    await t.tap(find.text('Add'));
    await settle(t);
    expect(api.added.single.name, 'tiles.zip');
    expect(api.added.single.wifiOnly, true);
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('the editor blocks Add when the file does not fit', (t) async {
    final f = FakeTrawl(catalog: catalog);
    final api = Scripted(f);
    final r = await rig(t, fake: f, downloads: api, routes: addRoutes, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => GoRouterX.go(c, probeInfo(_zip, size: 99 * gb)));
    expect(find.textContaining('Not enough space'), findsOneWidget);
    await t.tap(find.text('Add'), warnIfMissed: false);
    await settle(t);
    expect(api.added, isEmpty);
  });

  testWidgets('Fix on an expired link runs the first catalogue button', (t) async {
    final f = FakeTrawl(catalog: catalog);
    final r = await rig(t, fake: f, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => showFixSheet(c, 4));
    expect(find.text('Refresh link'), findsOneWidget);
    await t.tap(find.text('Retry'));
    await settle(t);
    expect(f.log, contains('fix:4:retry'));
  });

  test('header and checksum checks use the catalogue ids', () {
    expect(headerLinesError('Accept: */*'), isNull);
    expect(headerLinesError('nocolon'), 'E-59');
    expect(checksumError('md5', 'abc'), 'E-54');
    expect(checksumError('md5', 'd41d8cd98f00b204e9800998ecf8427e'), isNull);
  });
}

class GoRouterX {
  static void go(BuildContext c, Object extra) => GoRouter.of(c).push(Routes.editor, extra: extra);
}
