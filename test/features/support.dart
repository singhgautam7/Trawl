// Shared by the Home and Downloads tests: the screen on a themed router with FakeTrawl.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/core/data/downloads.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/core/settings/setting_def.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/core/theme/app_theme.dart' hide FileKind;

import 'package:trawl/features/home/home_state.dart' show nowProvider;

import '../fakes/fake_trawl.dart';
import '../helpers/golden_fonts.dart';

final catalog = SettingsCatalog.parse(File('assets/settings.json').readAsStringSync());

/// The ten sample rows, newest first in id order (the boards list them that way).
List<DlRow> boardRows() => [
  for (final r in sampleRows())
    DlRow(
      id: r.id,
      type: r.type,
      state: r.state,
      kind: r.id == 1 ? FileKind.program : r.kind,
      name: r.name,
      totalBytes: r.totalBytes,
      doneBytes: r.doneBytes,
      speed: r.speed,
      etaSec: r.etaSec,
      percent: r.percent,
      addedAt: DateTime.now().subtract(Duration(minutes: r.id)).millisecondsSinceEpoch,
      host: r.host,
      canResume: r.canResume,
      wifiOnly: r.wifiOnly,
      scheduled: r.scheduled,
      errorId: r.errorId,
      errorArgs: r.errorArgs,
      waitReason: r.waitReason,
      queuePos: r.queuePos,
      retryAt: r.retryAt,
      startAt: r.startAt,
      completedAt: r.completedAt,
      mime: r.mime,
      fill: r.fill,
    ),
];

/// Where taps went, as paths.
class Visited {
  final paths = <String>[];
  final extras = <Object?>[];
}

Future<Widget> screenApp(
  Widget page, {
  required FakeTrawl fake,
  Brightness brightness = Brightness.light,
  MotionLevel level = MotionLevel.off,
  double textScale = 1,
  Map<String, Object> prefs = const {},
  Visited? visited,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final theme = brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light();
  final router = GoRouter(
    routes: [
      GoRoute(path: Routes.home, builder: (_, _) => Scaffold(body: page)),
      for (final p in [
        Routes.detailsPattern,
        Routes.browser,
        Routes.queue,
        Routes.howTo,
        Routes.speedTest,
        Routes.settingsPagePattern,
        Routes.permissions,
        Routes.downloads,
      ])
        GoRoute(
          path: p,
          builder: (_, s) {
            visited?.paths.add(s.uri.toString());
            visited?.extras.add(s.extra);
            return Scaffold(body: Text('page ${s.uri}'));
          },
        ),
    ],
  );
  return ProviderScope(
    overrides: [
      catalogProvider.overrideWithValue(catalog),
      prefsProvider.overrideWithValue(sp),
      ...fake.overrides,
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
}

/// A 360 dp wide phone, [height] dp tall.
void usePhone(WidgetTester t, {double height = 780, double width = 360}) {
  t.view.physicalSize = Size(width * 2, height * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
}

/// Lets the fake's first events and the list's first read land.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Pumps [page] and waits for the data. Returns the app's ProviderContainer.
Future<ProviderContainer> pumpScreen(
  WidgetTester t,
  Widget page, {
  FakeTrawl? fake,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  double height = 780,
  double width = 360,
  MotionLevel level = MotionLevel.off,
  Map<String, Object> prefs = const {},
  Visited? visited,
  List<Override> overrides = const [],
}) async {
  await loadGoldenFonts();
  usePhone(t, height: height, width: width);
  final f = fake ?? FakeTrawl(rows: boardRows(), catalog: catalog);
  await t.pumpWidget(await screenApp(page, fake: f, brightness: brightness, level: level, textScale: textScale, prefs: prefs, visited: visited, overrides: overrides));
  await settle(t);
  return ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
}

/// Light and dark goldens of the whole 360 dp view.
void goldenScreen(
  String name,
  Widget Function() page, {
  double height = 780,
  FakeTrawl Function()? fake,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
  Future<void> Function(WidgetTester t)? before,
}) {
  for (final b in Brightness.values) {
    testWidgets('$name ${b.name}', (t) async {
      await pumpScreen(t, page(), fake: fake?.call(), brightness: b, height: height, prefs: prefs, overrides: overrides);
      await before?.call(t);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.${b.name}.png'));
    });
  }
}

/// Storage and suggestions the plain fake leaves empty.
class DataSystem extends FakeSystem {
  DataSystem(super.t);
  @override
  Future<List<KindBytes>> storageUse() async => [
    KindBytes(kind: FileKind.video, bytes: 6800 * 1024 * 1024, count: 3),
    KindBytes(kind: FileKind.compressed, bytes: 3100 * 1024 * 1024, count: 2),
    KindBytes(kind: FileKind.program, bytes: 2400 * 1024 * 1024, count: 1),
    KindBytes(kind: FileKind.music, bytes: 1100 * 1024 * 1024, count: 4),
    KindBytes(kind: FileKind.document, bytes: 800 * 1024 * 1024, count: 5),
  ];
}

class SuggestBrowser extends FakeBrowser {
  SuggestBrowser(super.t);
  @override
  Future<List<String>> suggestions(String text) async => ['$text download', '$text night'];
  @override
  Future<List<Bookmark>> bookmarks(int? folderId, String? search) async => [
    Bookmark(id: 1, title: 'Open Movie Night: Sintel', isFolder: false, childCount: 0, url: 'https://movies.example.org/sintel'),
  ];
}


List<Override> homeOverrides(FakeTrawl f) => [
  nowProvider.overrideWithValue(DateTime(2026, 12, 21, 20, 40)),
  systemApiProvider.overrideWithValue(DataSystem(f)),
  browserApiProvider.overrideWithValue(SuggestBrowser(f)),
];

/// Lets a snack bar finish, so no timer outlives the test.
Future<void> drainSnack(WidgetTester t) => t.pump(const Duration(seconds: 8));
