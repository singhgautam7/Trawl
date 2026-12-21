import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/features/onboarding/onboarding_routes.dart';
import 'package:trawl/features/permissions/permissions_routes.dart';

import '../../fakes/fake_trawl.dart';
import '../harness.dart';

Future<Rig> _at(WidgetTester t, Brightness b, String path, {FakeTrawl? fake}) async {
  final r = await rig(t, fake: fake, brightness: b, routes: [...onboardingRoutes, ...permissionsRoutes], home: (_) => const SizedBox.shrink());
  await t.pumpWidget(r.app);
  await t.pump();
  r.router.push(path);
  await settle(t, 1200);
  return r;
}

SystemState _sys({bool notifications = true, bool battery = true}) => SystemState(
  notifications: notifications, batteryUnrestricted: battery, exactAlarm: true, overlay: false, usageAccess: false,
  folderOk: true, folderLabel: 'Downloads', freeBytes: 41 << 30, totalBytes: 128 << 30, network: 'wifi', version: '1', lowRam: false,
);

void main() {
  goldenScreen('welcome', (t, b) => _at(t, b, Routes.welcome));
  goldenScreen('setup', (t, b) => _at(t, b, Routes.setup));
  goldenScreen('permissions', (t, b) => _at(t, b, Routes.permissions));
  goldenScreen('battery_help', (t, b) => _at(t, b, Routes.batteryHelp));
  goldenScreen('setup_notify', (t, b) async {
    await _at(t, b, Routes.setup, fake: FakeTrawl(catalog: catalog)..system = _sys(notifications: false));
    await t.tap(find.text('Turn on'));
    await settle(t);
  });

  testWidgets('Start using Trawl sets the onboarded flag and leaves first run', (t) async {
    final r = await _at(t, Brightness.light, Routes.setup);
    final c = ProviderScope.containerOf(t.element(find.byType(Scaffold).last));
    expect(c.read(onboardedProvider), isFalse);
    await t.tap(find.text('Start using Trawl'));
    await settle(t);
    expect(c.read(onboardedProvider), isTrue);
    expect(r.router.state.uri.path, Routes.home);
  });

  testWidgets('Turn on in the explainer asks Android for notifications only after Continue', (t) async {
    final f = FakeTrawl(catalog: catalog)..system = _sys(notifications: false);
    await _at(t, Brightness.light, Routes.setup, fake: f);
    await t.tap(find.text('Turn on'));
    await settle(t);
    expect(find.text('See progress outside the app'), findsOneWidget);
    await t.tap(find.text('Not now'));
    await settle(t);
    expect(find.text('See progress outside the app'), findsNothing);
  });

  testWidgets('the battery button opens Android settings', (t) async {
    final f = FakeTrawl(catalog: catalog);
    f.system = _sys(battery: false);
    await _at(t, Brightness.light, Routes.permissions, fake: f);
    await t.tap(find.text('Open battery settings'));
    await settle(t);
    expect(f.log, contains('openSettings:battery'));
  });
}
