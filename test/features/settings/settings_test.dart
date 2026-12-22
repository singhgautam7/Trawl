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
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/core/theme/app_theme.dart' hide FileKind;
import 'package:trawl/core/theme/theme_settings.dart';
import 'package:trawl/features/settings/setting_rows.dart';
import 'package:trawl/features/settings/settings_model.dart';
import 'package:trawl/features/settings/settings_routes.dart';
import 'package:trawl/shared/widgets/settings_anchor.dart';

import '../../fakes/fake_trawl.dart';
import '../../helpers/golden_fonts.dart';
import '../harness.dart' show catalog;

/// Settings on its own routes, opened at [at]. Other features' pages are stubs.
Future<FakeTrawl> open(
  WidgetTester t,
  String at, {
  Brightness brightness = Brightness.light,
  double height = 780,
  double width = 360,
  double textScale = 1,
  Map<String, Object?> engine = const {},
  List<Override> overrides = const [],
}) async {
  await loadGoldenFonts();
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final fake = FakeTrawl(catalog: catalog)..engineSettings.addAll(engine);
  t.view.physicalSize = Size(width * 2, height * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final router = GoRouter(
    initialLocation: at,
    routes: [
      ...settingsRoutes,
      for (final p in [
        Routes.backup,
        Routes.about,
        Routes.licences,
        Routes.howTo,
        Routes.siteRules,
        Routes.bookmarks,
        Routes.batteryHelp,
        Routes.addMany,
      ])
        GoRoute(path: p, builder: (_, s) => Scaffold(body: Text('stub ${s.uri}'))),
    ],
  );
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        catalogProvider.overrideWithValue(catalog),
        prefsProvider.overrideWithValue(prefs),
        ...fake.overrides,
        ...overrides,
      ],
      child: Consumer(
        builder: (context, ref, _) {
          ref.watch(dataLayerProvider);
          final variant = ref.watch(themeSettingsProvider.select((s) => s.variant));
          return MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: brightness == Brightness.dark ? AppTheme.dark(variant) : AppTheme.light(variant),
            routerConfig: router,
            builder: (context, c) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
              child: MotionScope(level: MotionLevel.off, systemOff: false, child: c!),
            ),
          );
        },
      ),
    ),
  );
  await settle(t);
  return fake;
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Finder anchor(String key) => find.byWidgetPredicate((w) => w is SettingsAnchor && w.id == key, skipOffstage: false);

Future<void> tapRow(WidgetTester t, String label) async {
  final row = find.widgetWithText(RowShell, label);
  // Mid-screen: the top of the list is under the header.
  await Scrollable.ensureVisible(t.element(row), alignment: 0.5);
  await t.pump();
  await t.tap(row, warnIfMissed: false);
  await settle(t);
}

Object? valueOf(WidgetTester t, String key) =>
    ProviderScope.containerOf(t.element(find.byType(Scaffold).first)).read(settingProvider(key));

/// Every page a row lives on.
final pages = {for (final d in catalog.defs) pageOf(d)};

void main() {
  testWidgets('file types: add moves, remove makes it other, reset forgets', (t) async {
    await open(t, Routes.settingsPage(SpecialPages.fileTypes), height: 4000);
    Finder chip(String label) => find.bySemanticsLabel(label);
    Object? saved() => valueOf(t, 'fs.typeMap');

    await t.tap(chip('Add to Videos'));
    await settle(t);
    await t.enterText(find.byType(TextField), '.APK');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    expect(saved(), 'apk:video');
    expect(chip('Remove apk from Videos'), findsOneWidget);
    expect(chip('Remove apk from Programs'), findsNothing);

    await t.tap(chip('Remove mp4 from Videos'));
    await settle(t);
    expect(saved(), 'apk:video,mp4:other');

    await t.tap(find.text('Reset'));
    await settle(t);
    expect(saved(), '');
    expect(chip('Remove apk from Programs'), findsOneWidget);
  });

  test('every page is linked from the index', () {
    final linked = {
      for (final g in settingsIndex.values) ...g.keys,
      for (final MapEntry(key: parent, value: inner) in subPages.entries)
        for (final name in inner.keys) '$parent › $name',
    };
    expect(pages.difference(linked), isEmpty);
    expect(linked, containsAll(subPages.keys));
  });

  testWidgets('every key in settings.json is on a page', (t) async {
    final found = <String>{};
    for (final page in pages) {
      await open(t, Routes.settingsPage(page), height: 2400);
      for (final d in catalog.defs.where((d) => pageOf(d) == page && !notShown.contains(d.key))) {
        expect(anchor(d.key), findsOneWidget, reason: '${d.key} on $page');
        found.add(d.key);
      }
      expect(t.takeException(), isNull, reason: page);
    }
    await open(t, Routes.settingsPage(SpecialPages.typeFolders), height: 2400);
    for (final k in catalog.byKey.keys.where((k) => k.startsWith('fs.typeFolder.'))) {
      expect(find.text(catalog[k].label), findsOneWidget, reason: k);
      found.add(k);
    }
    expect(found, containsAll({...catalog.byKey.keys, ...catalog.defs.map((d) => d.key)}.difference(notShown)));
    expect(found.intersection(notShown), isEmpty);
  });

  testWidgets('every page fits 320 dp at 200% text', (t) async {
    for (final at in [
      Routes.settings,
      for (final p in pages) Routes.settingsPage(p),
      for (final p in [
        SpecialPages.typeFolders,
        SpecialPages.storage,
        SpecialPages.blockLists,
        SpecialPages.myRules,
      ])
        Routes.settingsPage(p),
    ]) {
      await open(t, at, width: 320, textScale: 2);
      expect(t.takeException(), isNull, reason: at);
    }
  });

  testWidgets('a search hit opens the page, scrolls to the row and marks it', (t) async {
    await open(t, Routes.settings);
    await t.tap(find.bySemanticsLabel('Search settings'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'zzz');
    await settle(t);
    expect(find.text('Clear search'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'hide status bar');
    await settle(t);
    expect(find.text('1 setting'), findsOneWidget);
    await t.tap(find.byType(RowShell));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    final row = anchor('br.fullscreen');
    expect(row, findsOneWidget);
    expect(t.getRect(row).bottom, lessThanOrEqualTo(780));
    final tint = find.descendant(of: row, matching: find.byType(ColoredBox));
    expect(t.widget<ColoredBox>(tint.last).color.a, greaterThan(0.1));
    await t.pump(const Duration(seconds: 2));
  });

  group('row types', () {
    testWidgets('toggle writes, and a dependent row waits for it', (t) async {
      final f = await open(t, Routes.settingsPage('Downloads'), height: 1400);
      await tapRow(t, 'Start right after adding');
      expect(f.engineSettings, isEmpty, reason: 'disabled until the editor is skipped');
      await tapRow(t, 'Add without showing the editor');
      expect(f.engineSettings['dl.skipEditor'], true);
      await tapRow(t, 'Start right after adding');
      expect(f.engineSettings['dl.autoStart'], false);
    });

    testWidgets('slider writes when let go', (t) async {
      final f = await open(t, Routes.settingsPage('Downloads'));
      await t.drag(find.byType(Slider).first, const Offset(600, 0));
      await settle(t);
      expect(f.engineSettings['dl.maxConcurrent'], 20);
    });

    testWidgets('choice', (t) async {
      final f = await open(t, Routes.settingsPage('Downloads'), height: 1400);
      final last = catalog['dl.duplicateUrl'].options.last;
      await tapRow(t, 'If the link is already in the list');
      await t.tap(find.text(last.label));
      await settle(t);
      expect(f.engineSettings['dl.duplicateUrl'], last.value);
    });

    testWidgets('number: a preset, then a typed value inside the limits', (t) async {
      final f = await open(t, Routes.settingsPage('Downloads'), height: 1000);
      await tapRow(t, 'Speed limit');
      await t.tap(find.text(catalog['dl.speedLimit'].display(1048576)));
      await settle(t);
      expect(f.engineSettings['dl.speedLimit'], 1048576);
      await tapRow(t, 'Speed limit');
      await t.enterText(find.byType(TextField), '99999999');
      await t.tap(find.text('Save'));
      await settle(t);
      expect(f.engineSettings['dl.speedLimit'], 1048576);
      await t.enterText(find.byType(TextField), '200');
      await t.tap(find.text('Save'));
      await settle(t);
      expect(f.engineSettings['dl.speedLimit'], 200 * 1024);
    });

    testWidgets('text, and a secret reads back as set', (t) async {
      final f = await open(t, Routes.settingsPage('Network › Proxy'), engine: {'net.proxy.enabled': true});
      await tapRow(t, 'Password');
      await t.enterText(find.byType(TextField), 'open sesame');
      await t.tap(find.text('Save'));
      await settle(t);
      expect(f.engineSettings['net.proxy.password'], true);
      expect(find.text('Set'), findsOneWidget);
    });

    testWidgets('multi', (t) async {
      final f = await open(t, Routes.settingsPage('Browser › Privacy'));
      await tapRow(t, 'Clear when leaving the browser');
      await t.tap(find.byType(CheckboxListTile).at(1));
      await t.tap(find.text('Done'));
      await settle(t);
      expect(f.engineSettings['br.clearOnExit'], [catalog['br.clearOnExit'].options[1].value]);
    });

    testWidgets('time', (t) async {
      final f = await open(t, Routes.settingsPage('Queue and schedule › Schedule'));
      await tapRow(t, 'Start time');
      await t.tap(find.text('OK'));
      await settle(t);
      expect(f.engineSettings['q.schedule.start'], catalog['q.schedule.start'].defaultValue);
    });

    testWidgets('folder', (t) async {
      final f = await open(t, Routes.settingsPage('Folders'));
      await tapRow(t, catalog['fs.defaultFolder'].label);
      expect(f.engineSettings['fs.defaultFolder'], 'content://fake/Downloads');
    });

    testWidgets('screen opens its page', (t) async {
      await open(t, Routes.settingsPage('Folders'), height: 1400);
      await tapRow(t, 'Storage and cache');
      expect(find.text('Clear work files'), findsOneWidget);
      expect(find.text('Nothing here yet'), findsOneWidget);
    });

    testWidgets('action calls Kotlin', (t) async {
      final f = await open(t, Routes.settingsPage('Notifications'), height: 1400);
      await tapRow(t, 'Sound and vibration');
      expect(f.log, contains('openSettings:notificationSounds'));
    });

    testWidgets('reset asks first', (t) async {
      await open(t, Routes.settingsPage('Advanced'), engine: {'pv.diagLog': true});
      expect(valueOf(t, 'pv.diagLog'), true);
      await tapRow(t, 'Reset all settings');
      expect(valueOf(t, 'pv.diagLog'), true);
      await t.tap(find.text('Reset'));
      await settle(t);
      expect(valueOf(t, 'pv.diagLog'), false);
      await t.pump(const Duration(seconds: 8));
    });

    testWidgets('a refused value goes back and is said', (t) async {
      final f = await open(t, Routes.settingsPage('Network'));
      f.refuseSettings = true;
      await tapRow(t, 'Download on Wi-Fi only');
      expect(valueOf(t, 'net.wifiOnly'), false);
      expect(find.text('That value was not accepted'), findsOneWidget);
      await t.pump(const Duration(seconds: 8));
    });
  });

  testWidgets('torrent rows work, with no coming soon note', (t) async {
    final f = await open(t, Routes.settingsPage('Torrents'));
    expect(find.textContaining('soon'), findsNothing);
    await tapRow(t, 'Show peer list');
    expect(f.engineSettings['tr.showPeers'], true);
  });

  testWidgets('theme: a family card sets the accent', (t) async {
    await open(t, Routes.settingsPage(SpecialPages.theme), height: 2400);
    await t.tap(find.text('Mull'));
    await settle(t);
    expect(valueOf(t, 'ui.accent'), 'mull');
    await t.tap(find.text('Dark'));
    await settle(t);
    expect(valueOf(t, 'ui.theme'), 'dark');
  });

  testWidgets('block lists: switching one updates the saved count', (t) async {
    final f = await open(
      t,
      Routes.settingsPage(SpecialPages.blockLists),
      overrides: [browserApiProvider.overrideWith((ref) => _OneList(ref))],
    );
    _OneList.fake = f;
    await t.tap(find.byType(SwitchListTile));
    await settle(t);
    expect(valueOf(t, 'ad.lists'), ['easy']);
    await t.pump(const Duration(seconds: 8));
  });

  testWidgets('block lists: a failed read offers another try', (t) async {
    await open(
      t,
      Routes.settingsPage(SpecialPages.blockLists),
      overrides: [browserApiProvider.overrideWith((ref) => _NoBrowser(FakeTrawl()))],
    );
    expect(find.text('Try again'), findsOneWidget);
  });

  group('goldens', () {
    void golden(String name, String at, {double height = 780, Future<void> Function(WidgetTester)? before}) {
      for (final b in Brightness.values) {
        testWidgets('$name ${b.name}', (t) async {
          await open(t, at, brightness: b, height: height);
          await before?.call(t);
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.${b.name}.png'));
        });
      }
    }

    golden('Settings', Routes.settings, height: 1306);
    golden('SetDownloads', Routes.settingsPage('Downloads'), height: 1240);
    golden('SetAppearanceTheme', Routes.settingsPage(SpecialPages.theme), height: 2160);
    golden('SetTorrents', Routes.settingsPage('Torrents'));
    golden('SetTorrentsSharing', Routes.settingsPage('Torrents › Sharing'));
    golden('SetTorrentsTrackers', Routes.settingsPage('Torrents › Trackers'));
    golden('SetTorrentsAdvanced', Routes.settingsPage('Torrents › Advanced'));
    golden(
      'SettingsSearch',
      Routes.settings,
      before: (t) async {
        await t.tap(find.bySemanticsLabel('Search settings'));
        await settle(t);
        await t.enterText(find.byType(TextField), 'wi-fi');
        await settle(t);
      },
    );
  });
}

class _OneList extends FakeBrowser {
  _OneList(Ref ref) : super(FakeTrawl());
  static late FakeTrawl fake;
  @override
  Future<List<BlockListInfo>> blockLists() async => [
    BlockListInfo(id: 'easy', name: 'Easy', url: '', rules: 1, updatedAt: 0, enabled: false, licence: 'CC'),
  ];
  @override
  Future<CommandResult> setBlockList(String id, bool enabled) async {
    fake.engineSettings['ad.lists'] = [id];
    return CommandResult(ok: true);
  }
}

class _NoBrowser extends FakeBrowser {
  _NoBrowser(super.t);
  @override
  Future<List<BlockListInfo>> blockLists() async => throw StateError('no Kotlin');
}
