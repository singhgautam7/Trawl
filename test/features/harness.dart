// Screen tests for the add, details, queue, first-run and permission features.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/core/data/downloads.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/core/settings/setting_def.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/core/theme/app_theme.dart' hide FileKind;

import '../fakes/fake_trawl.dart';
import '../helpers/golden_fonts.dart';

final catalog = SettingsCatalog.parse(File('assets/settings.json').readAsStringSync());

const mb = 1024 * 1024;
const gb = 1024 * mb;

/// A fake downloads API where a test decides what each link checks as, and which
/// commands arrive.
class Scripted extends FakeDownloads {
  Scripted(super.t, {this.probes = const {}, this.details_ = const {}});
  final Map<String, ProbeInfo> probes;
  final Map<int, DlDetails> details_;
  final probed = <String>[];
  final added = <AddSpec>[];

  @override
  Future<ProbeInfo> probe(String url, List<HeaderPair> headers, String? cookies, String? userAgent) async {
    probed.add(url);
    return probes[url] ?? await super.probe(url, headers, cookies, userAgent);
  }

  @override
  Future<DlDetails?> details(int id) async => details_[id] ?? await super.details(id);

  @override
  Future<CommandResult> add(AddSpec spec) async {
    added.add(spec);
    return super.add(spec);
  }
}

ProbeInfo probeInfo(
  String url, {
  String? name,
  int size = 214 * mb,
  FileKind kind = FileKind.compressed,
  String? errorId,
  Map<String, String>? errorArgs,
  int? duplicateOf,
  String? existing,
  int free = 41 * gb,
  DlType? stream,
  String folder = 'Download/Trawl/Compressed',
}) => ProbeInfo(
  url: url,
  finalUrl: url,
  name: name ?? Uri.parse(url).pathSegments.last,
  size: size,
  canResume: true,
  kind: kind,
  folderLabel: folder,
  freeBytes: free,
  errorId: errorId,
  errorArgs: errorArgs,
  duplicateOf: duplicateOf,
  existingFileName: existing,
  streamType: stream,
);

class Rig {
  Rig(this.fake, this.app, this.router);
  final FakeTrawl fake;
  final Widget app;
  final GoRouter router;
}

/// The app around [home]: theme, motion off, settings, the fake host, and a router that
/// knows [routes] so screens can navigate.
Future<Rig> rig(
  WidgetTester t, {
  FakeTrawl? fake,
  Scripted? downloads,
  required Widget Function(BuildContext) home,
  List<RouteBase> routes = const [],
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size size = const Size(360, 780),
  Map<String, Object> prefsValues = const {},
  List<Override> overrides = const [],
  MotionLevel level = MotionLevel.off,
}) async {
  await loadGoldenFonts();
  await _loadMono();
  SharedPreferences.setMockInitialValues(prefsValues);
  final prefs = await SharedPreferences.getInstance();
  final f = fake ?? FakeTrawl(catalog: catalog);
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final theme = brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (c, _) => Scaffold(body: Builder(builder: home)),
      ),
      ...routes,
      // Pages the screens push to that belong to other features.
      for (final p in ['/browser', '/settings', '/backup', '/permissions/battery', '/download/:id'])
        GoRoute(path: p, builder: (c, s) => Scaffold(body: Center(child: Text('stub ${s.uri}')))),
    ],
  );
  final app = ProviderScope(
    overrides: [
      catalogProvider.overrideWithValue(catalog),
      prefsProvider.overrideWithValue(prefs),
      ...f.overrides,
      if (downloads != null) downloadsApiProvider.overrideWithValue(downloads),
      ...overrides,
    ],
    child: Consumer(
      builder: (context, ref, _) {
        ref.watch(dataLayerProvider);
        return MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: theme,
          routerConfig: router,
          builder: (context, c) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: MotionScope(level: level, systemOff: false, child: c!),
          ),
        );
      },
    ),
  );
  return Rig(f, app, router);
}

/// Opens a sheet or page by calling [open] from a button, and settles.
Future<void> openFrom(WidgetTester t, Rig r, void Function(BuildContext) open) async {
  await t.pumpWidget(r.app);
  await t.pump();
  open(t.element(find.byType(Scaffold).first));
  await t.pumpAndSettle();
}

Future<void> settle(WidgetTester t, [int ms = 700]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Golden of the whole view, named like the board.
Future<void> shot(WidgetTester t, String name, Brightness b) =>
    expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.${b.name}.png'));

/// One golden per brightness: [setup] opens the screen, then the whole view is compared.
void goldenScreen(String name, Future<void> Function(WidgetTester t, Brightness b) setup, {double height = 780}) {
  for (final b in Brightness.values) {
    testWidgets('$name ${b.name}', (t) async {
      await setup(t, b);
      await shot(t, name, b);
    });
  }
}

var _monoLoaded = false;

/// The bundled JetBrains Mono, for links and hashes in the boards.
Future<void> _loadMono() async {
  if (_monoLoaded) return;
  final l = FontLoader('JetBrainsMono');
  for (final f in ['Regular', 'SemiBold']) {
    l.addFont(Future.value(ByteData.sublistView(File('assets/fonts/JetBrainsMono-$f.ttf').readAsBytesSync())));
  }
  await l.load();
  _monoLoaded = true;
}
