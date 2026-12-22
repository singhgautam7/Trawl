import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trawl/app/app.dart';
import 'package:trawl/app/launch.dart';
import 'package:trawl/app/router.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/settings/settings_store.dart';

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
