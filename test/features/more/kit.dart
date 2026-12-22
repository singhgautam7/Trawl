// Shared by the More, backup, analytics, speed test and about tests.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/data/downloads.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/core/theme/app_theme.dart' hide FileKind;
import 'package:trawl/features/more/page_kit.dart';

import '../../fakes/fake_trawl.dart';
import '../../helpers/golden_fonts.dart';
import '../harness.dart' show catalog;
import '../support.dart' show boardRows;

final boardNow = DateTime(2026, 12, 21, 20, 40);

/// Where the page's taps went.
final visited = <String>[];

/// The fake behind the last [openPage], to send events and read its log.
late FakeTrawl fake;

Future<void> openPage(
  WidgetTester t,
  Widget page, {
  Brightness brightness = Brightness.light,
  double height = 780,
  double width = 360,
  double textScale = 1,
  MotionLevel level = MotionLevel.off,
  List<Override> overrides = const [],
  FakeTrawl? host,
}) async {
  await loadGoldenFonts();
  await (FontLoader('InstrumentSerif')
        ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/InstrumentSerif-Italic.ttf').readAsBytesSync()))))
      .load();
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  fake = host ?? FakeTrawl(rows: boardRows(), catalog: catalog);
  visited.clear();
  t.view.physicalSize = Size(width * 2, height * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final router = GoRouter(
    initialLocation: '/page',
    routes: [
      GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
      // The shell gives tab pages their Scaffold.
      GoRoute(path: '/page', builder: (_, _) => Scaffold(body: page)),
      for (final p in [
        Routes.browser,
        Routes.queue,
        Routes.grabber,
        Routes.speedTest,
        Routes.analytics,
        Routes.backup,
        Routes.settings,
        Routes.settingsSearch,
        Routes.permissions,
        Routes.howTo,
        Routes.about,
        Routes.licences,
      ])
        GoRoute(
          path: p,
          builder: (_, s) {
            visited.add(s.uri.toString());
            return Scaffold(body: Text('page ${s.uri}'));
          },
        ),
    ],
  );
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        catalogProvider.overrideWithValue(catalog),
        prefsProvider.overrideWithValue(prefs),
        pageNowProvider.overrideWithValue(boardNow),
        ...fake.overrides,
        ...overrides,
      ],
      child: Consumer(
        builder: (context, ref, _) {
          ref.watch(dataLayerProvider);
          return MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light(),
            routerConfig: router,
            builder: (context, c) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: MotionScope(level: level, systemOff: false, child: c!),
            ),
          );
        },
      ),
    ),
  );
  await settle(t);
}

/// Lets data land and sheets open or close.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> tap(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  // Mid-screen: the top of the list is under the header.
  await Scrollable.ensureVisible(t.element(f.first), alignment: 0.5);
  await t.pump();
  await t.tap(f.first);
  await settle(t);
}

/// Lets a snack bar finish, so no timer outlives the test.
Future<void> drainSnack(WidgetTester t) => t.pump(const Duration(seconds: 8));

/// Light and dark goldens of the whole view.
void goldenPage(String name, Future<void> Function(WidgetTester t, Brightness b) open) {
  for (final b in Brightness.values) {
    testWidgets('$name ${b.name}', (t) async {
      await open(t, b);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.${b.name}.png'));
    });
  }
}

/// No overflow at 320 dp with text at 200%.
Future<void> fitsSmall(WidgetTester t, Widget page, {List<Override> overrides = const [], Future<void> Function()? then}) async {
  await openPage(t, page, width: 320, height: 640, textScale: 2, overrides: overrides);
  await then?.call();
  for (var i = 0; i < 8; i++) {
    final list = find.byType(Scrollable);
    if (list.evaluate().isEmpty) break;
    await t.drag(list.first, const Offset(0, -500), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 100));
  }
  expect(t.takeException(), isNull);
}
