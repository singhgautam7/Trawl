import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trawl/app/app.dart';
import 'package:trawl/app/launch.dart';
import 'package:trawl/app/router.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/features/downloads/downloads_state.dart';
import 'package:trawl/shared/widgets/trawl_nav_bar.dart';
import 'package:trawl/shared/widgets/trawl_search_filter_bar.dart';

import '../fakes/fake_trawl.dart';
import '../features/support.dart';

void main() {
  Future<(FakeTrawl, ProviderContainer)> start(WidgetTester tester, {required bool onboarded}) async {
    SharedPreferences.setMockInitialValues({'ui.onboarded': onboarded});
    final prefs = await SharedPreferences.getInstance();
    final fake = FakeTrawl();
    final c = ProviderContainer(overrides: [
      catalogProvider.overrideWithValue(catalog),
      prefsProvider.overrideWithValue(prefs),
      ...fake.overrides,
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const TrawlApp()));
    await tester.pump(const Duration(seconds: 1));
    return (fake, c);
  }

  String path(ProviderContainer c) => c.read(routerProvider).state.matchedLocation;

  for (final brightness in Brightness.values) {
    testWidgets('the system bars take the page colour, ${brightness.name}', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await start(tester, onboarded: false);
      final theme = Theme.of(tester.element(find.byType(Scaffold).first));
      expect(theme.brightness, brightness);
      final bars = SystemChrome.latestStyle!;
      expect(bars.statusBarColor, Colors.transparent);
      expect(bars.systemNavigationBarColor, theme.colorScheme.surface);
    });
  }

  testWidgets('first run comes first and holds a shared link until setup is done', (tester) async {
    final (fake, c) = await start(tester, onboarded: false);
    expect(path(c), '/welcome');
    fake.emit(LaunchEvent(action: LaunchAction(kind: 'queue')));
    await tester.pump(const Duration(seconds: 1));
    expect(path(c), '/welcome');
    await c.read(onboardedProvider.notifier).finish();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(path(c), '/queue');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a notification tap opens that download', (tester) async {
    final (fake, c) = await start(tester, onboarded: true);
    expect(path(c), '/');
    fake.emit(LaunchEvent(action: LaunchAction(kind: 'download', id: 1)));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(path(c), '/download/1');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a widget or shortcut asking to add opens the add menu', (tester) async {
    final (fake, c) = await start(tester, onboarded: true);
    fake.emit(LaunchEvent(action: LaunchAction(kind: 'add')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Add download'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a second link goes to the browser that is open, not into another one', (tester) async {
    final (fake, c) = await start(tester, onboarded: true);
    Future<void> link(String url) async {
      fake.emit(LaunchEvent(action: LaunchAction(kind: 'browser', text: url)));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    await link('https://a.example/');
    expect(fake.page.url, 'https://a.example/');
    c.read(routerProvider).push(Routes.history);
    await tester.pump(const Duration(seconds: 1));
    await link('https://b.example/');
    expect(path(c), Routes.browser);
    expect(fake.page.url, 'https://b.example/');
    c.read(routerProvider).pop();
    await tester.pump(const Duration(seconds: 1));
    expect(path(c), '/');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Back and another tab close what is open in a tab first', (tester) async {
    final (_, c) = await start(tester, onboarded: true);
    Future<void> wait() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }
    Future<void> go(String to) async {
      c.read(routerProvider).go(to);
      await wait();
    }
    Future<bool> back() async {
      final handled = await tester.binding.handlePopRoute();
      await wait();
      return handled;
    }
    final field = find.byType(TextField);
    Future<void> openSearch() async {
      await tester.tap(find.bySemanticsLabel('Search downloads'));
      await wait();
      await tester.enterText(field, 'iso');
      await wait();
    }

    await go(Routes.downloads);
    await openSearch();
    await back();
    expect(field, findsNothing);
    expect(c.read(listFilterProvider).text, '');
    expect(path(c), Routes.downloads);

    await openSearch();
    await go(Routes.more);
    expect(c.read(listFilterProvider).text, '');
    await go(Routes.downloads);
    expect(field, findsNothing);

    c.read(selectingProvider.notifier).state = true;
    await wait();
    await back();
    expect(c.read(selectingProvider), false);
    expect(path(c), Routes.downloads);

    await back();
    expect(path(c), Routes.home);
    await tester.tap(find.bySemanticsLabel('Paste a link or search the web'));
    await wait();
    expect(field, findsOneWidget);
    expect(await back(), true);
    expect(field, findsNothing);
    expect(path(c), Routes.home);

    // The filter covers the nav pill.
    await go(Routes.downloads);
    await tester.tap(find.byType(TrawlFilterButton));
    await wait();
    expect(find.byType(TrawlNavPill).hitTestable(), findsNothing);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('several shared links are added and the sheet closes', (tester) async {
    final (fake, c) = await start(tester, onboarded: true);
    fake.emit(LaunchEvent(action: LaunchAction(kind: 'addMany', text: 'https://a.example/1.zip\nhttps://a.example/2.zip')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(path(c), '/add/many');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.textContaining(RegExp(r'^Add \d+ download')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(path(c), '/');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('nt.messages filters what nothing tapped for, never an answer to a tap', (tester) async {
    final error = MessageEvent(id: 'E-03', args: const {}, downloadId: 1);
    final note = MessageEvent(id: 'E-10', args: const {}, downloadId: 1);
    final answer = MessageEvent(id: 'E-35', args: const {});
    expect([for (final m in [error, note, answer]) wantsMessage('all', m)], [true, true, true]);
    expect([for (final m in [error, note, answer]) wantsMessage('main', m)], [true, false, true]);
    expect([for (final m in [error, note, answer]) wantsMessage('errors', m)], [true, false, true]);
    expect([for (final m in [error, note, answer]) wantsMessage('none', m)], [false, false, true]);
  });

  testWidgets('ui.haptics: a link caught from outside is felt, unless turned off', (tester) async {
    final felt = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments as String);
      return null;
    });
    final (fake, c) = await start(tester, onboarded: true);
    LaunchEvent link() => LaunchEvent(action: LaunchAction(kind: 'addMany', text: 'https://a.example/1.zip'));
    fake.emit(link());
    await tester.pump(const Duration(seconds: 1));
    expect(felt, ['HapticFeedbackType.lightImpact']);
    await c.read(settingsProvider.notifier).setSetting('ui.haptics', false);
    fake.emit(link());
    await tester.pump(const Duration(seconds: 1));
    expect(felt, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 5));
  });
}
