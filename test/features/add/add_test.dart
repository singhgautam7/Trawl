import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/features/add/add_entry.dart';
import 'package:trawl/features/add/add_routes.dart';
import 'package:trawl/features/add/quality_sheet.dart';
import 'package:go_router/go_router.dart';

import '../../fakes/fake_trawl.dart';
import 'package:trawl/app/routes.dart';
import '../harness.dart';

const _zip = 'https://releases.example.org/tiles/map-tiles.zip';

Future<Rig> _open(
  WidgetTester t,
  Brightness b, {
  Map<String, ProbeInfo> probes = const {},
  String? text,
  bool shared = false,
  FakeTrawl? fake,
  Scripted? api,
}) async {
  final f = fake ?? FakeTrawl(catalog: catalog);
  final s = api ?? Scripted(f, probes: probes);
  final r = await rig(t, fake: f, downloads: s, brightness: b, routes: addRoutes, home: (_) => const SizedBox.shrink());
  await openFrom(t, r, (c) => openAdd(c, text: text, shared: shared));
  await settle(t);
  return r;
}

void main() {
  goldenScreen('add_menu', (t, b) => _open(t, b));

  goldenScreen('add_link', (t, b) => _open(t, b, text: _zip, probes: {_zip: probeInfo(_zip)}));

  goldenScreen('add_web_page', (t, b) {
    const u = 'https://files.example.net/report-final';
    return _open(t, b, text: u, probes: {u: probeInfo(u, errorId: 'E-09', size: -1)});
  });

  goldenScreen('add_sign_in', (t, b) {
    const u = 'https://files.example.net/private/minutes.pdf';
    return _open(t, b, text: u, probes: {u: probeInfo(u, errorId: 'E-08')});
  });

  goldenScreen('add_unreachable', (t, b) {
    const u = 'https://slow.example.net/archive.tar';
    return _open(t, b, text: u, probes: {u: probeInfo(u, errorId: 'E-16a')});
  });

  goldenScreen('add_share', (t, b) {
    const u = 'https://files.example.net/lecture-13-consensus.pdf';
    return _open(
      t,
      b,
      text: 'Have a look $u',
      shared: true,
      probes: {u: probeInfo(u, size: 4 * mb, kind: FileKind.document, folder: 'Download/Trawl/Documents')},
    );
  });

  goldenScreen('add_share_no_link', (t, b) => _open(t, b, text: 'just words', shared: true, probes: {}));

  goldenScreen('add_duplicate', (t, b) {
    const u = 'https://podcasts.example.com/podcast-ep-148.mp3';
    return _open(t, b, text: u, probes: {u: probeInfo(u, size: 58 * mb, kind: FileKind.music, duplicateOf: 7)});
  });

  goldenScreen('add_many', (t, b) async {
    final f = FakeTrawl(catalog: catalog);
    final links = [
      for (var i = 1; i <= 4; i++) 'https://files.example.net/lecture-0$i.pdf',
      'htp:/lecture-05',
      'https://files.example.net/lecture-12.pdf',
    ];
    final probes = {
      for (final l in links.where((l) => l.startsWith('https')))
        l: probeInfo(l, size: 3 * mb, kind: FileKind.document, folder: 'Download/Trawl/Documents', duplicateOf: l.endsWith('12.pdf') ? 7 : null),
    };
    final api = _Many(f, links, probes);
    final r = await rig(t, fake: f, downloads: api, brightness: b, routes: addRoutes, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => openAdd(c, text: links.join('\n')));
    await settle(t, 1500);
  });

  // Editor, from a finished check.
  Future<void> editor(WidgetTester t, Brightness b, ProbeInfo info, {bool more = false}) async {
    final r = await rig(t, brightness: b, routes: addRoutes, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => GoRouter.of(c).push(Routes.editor, extra: info));
    if (more) {
      await t.tap(find.text('More options'));
      await t.pumpAndSettle();
    }
  }

  goldenScreen('editor', (t, b) => editor(t, b, probeInfo(_zip)));
  goldenScreen('editor_more', (t, b) async {
    await editor(t, b, probeInfo(_zip), more: true);
    await t.drag(find.byType(SingleChildScrollView).first, const Offset(0, -2000));
    await t.pumpAndSettle();
  });
  goldenScreen('editor_no_space', (t, b) => editor(t, b, probeInfo('https://releases.example.org/db.tar', size: 62 * gb, kind: FileKind.other)));
  goldenScreen('editor_fat32', (t, b) => editor(t, b, probeInfo('https://releases.example.org/big.iso', size: 6 * gb, errorId: 'E-04', folder: 'SD card/Trawl')));
  goldenScreen('editor_exists', (t, b) => editor(t, b, probeInfo(_zip, existing: 'map-tiles.zip')));

  goldenScreen('quality', (t, b) async {
    final r = await rig(t, brightness: b, home: (_) => const SizedBox.shrink());
    await openFrom(t, r, (c) => showQualitySheet(c, url: 'https://x.example.org/sintel.m3u8', title: 'Open Movie Night: Sintel'));
    await settle(t);
  });
}

class _Many extends Scripted {
  _Many(super.t, this.links, Map<String, ProbeInfo> p) : super(probes: p);
  final List<String> links;
  @override
  Future<List<String>> parseLinks(String text) async => links;
}
