import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trawl/app/app.dart';
import 'package:trawl/app/router.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:trawl/features/about/about_page.dart';
import 'package:trawl/features/onboarding/onboarding_routes.dart';
import 'package:trawl/features/onboarding/terms_page.dart';
import 'package:trawl/features/permissions/permissions_routes.dart';
import 'package:trawl/shared/widgets/app_button.dart';

import '../../fakes/fake_trawl.dart';
import '../harness.dart';

const _rights = 'I will only download and share what I have the right to.';
const _local = 'I understand my files and list stay on this phone, and that nobody can recover them for me.';

class _Refusing extends FakeSystem {
  _Refusing(super.t);
  @override
  Future<bool> requestNotifications() async => false;
}

class _RefusingTrawl extends FakeTrawl {
  _RefusingTrawl() : super(catalog: catalog);
  @override
  FakeSystem get systemApi => _Refusing(this);
}

SystemState _sys({bool notifications = true, bool battery = true, bool alarm = true}) => SystemState(
  notifications: notifications, batteryUnrestricted: battery, exactAlarm: alarm, overlay: false, usageAccess: false,
  folderOk: true, folderLabel: 'Downloads', freeBytes: 41 << 30, totalBytes: 128 << 30, network: 'wifi', version: '1', lowRam: false,
);

Future<Rig> _at(
  WidgetTester t, {
  Brightness brightness = Brightness.light,
  String path = Routes.welcome,
  FakeTrawl? fake,
  int step = 0,
  double textScale = 1,
  Size size = const Size(360, 780),
}) async {
  final r = await rig(
    t,
    fake: fake,
    brightness: brightness,
    textScale: textScale,
    size: size,
    routes: [...onboardingRoutes, ...permissionsRoutes],
    home: (_) => const SizedBox.shrink(),
  );
  await t.pumpWidget(r.app);
  await t.pump();
  r.router.push(path);
  await settle(t, 1200);
  for (var i = 0; i < step; i++) {
    await _tap(t, _primary(i));
  }
  return r;
}

String _primary(int step) => const ['Get started', 'Next', 'Next', 'Agree and start'][step];

Future<void> _tap(WidgetTester t, String text) async {
  await t.tap(find.text(text));
  await settle(t);
}

bool _enabled(WidgetTester t, String label) =>
    t.widget<AppButton>(find.ancestor(of: find.text(label), matching: find.byType(AppButton))).onPressed != null;

ProviderContainer _container(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(Scaffold).last));

void main() {
  for (final (i, name) in const ['welcome', 'setup', 'permissions_step', 'terms'].indexed) {
    goldenScreen(name, (t, b) => _at(t, brightness: b, step: i));
  }
  goldenScreen('permissions', (t, b) => _at(t, brightness: b, path: Routes.permissions));
  goldenScreen('battery_help', (t, b) => _at(t, brightness: b, path: Routes.batteryHelp));

  testWidgets('every step fits 320 dp at 200% text', (t) async {
    await _at(t, textScale: 2, size: const Size(320, 640), fake: FakeTrawl(catalog: catalog)..system = _sys(notifications: false, battery: false, alarm: false));
    for (var i = 0; i < 4; i++) {
      // Scroll to the end of the step, so lazy items are laid out too.
      for (var n = 0; n < 6; n++) {
        await t.drag(find.byType(Scrollable).hitTestable().last, const Offset(0, -500));
        await t.pump();
      }
      expect(t.takeException(), isNull, reason: 'step $i');
      if (i < 3) await _tap(t, _primary(i));
    }
  });

  testWidgets('Back and the system back keep the choices', (t) async {
    await _at(t, step: 1);
    await _tap(t, 'Dark');
    await t.tap(find.text('Sort into folders by type'));
    await settle(t);
    final c = _container(t);
    final typed = c.read(settingProvider('fs.useTypeFolders'));
    await _tap(t, 'Next');
    await _tap(t, 'Next');
    await t.tap(find.text(_rights));
    await settle(t);
    await _tap(t, 'Back');
    await _tap(t, 'Back');
    expect(find.text('Set up Trawl'), findsOneWidget);
    expect(c.read(settingProvider('ui.theme')), 'dark');
    expect(c.read(settingProvider('fs.useTypeFolders')), typed);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Bring any file in'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await _tap(t, _primary(i));
    }
    expect(t.widget<ConsentRow>(find.widgetWithText(ConsentRow, _rights)).value, isTrue);
  });

  testWidgets('Agree and start stays off until both boxes are ticked', (t) async {
    final r = await _at(t, step: 3);
    final c = _container(t);
    expect(_enabled(t, 'Agree and start'), isFalse);
    await _tap(t, _rights);
    expect(_enabled(t, 'Agree and start'), isFalse);
    await _tap(t, _local);
    await _tap(t, _rights);
    expect(_enabled(t, 'Agree and start'), isFalse);
    await _tap(t, _rights);
    expect(c.read(onboardedProvider), isFalse);
    await _tap(t, 'Agree and start');
    expect(c.read(onboardedProvider), isTrue);
    expect(r.router.state.uri.path, Routes.home);
  });

  testWidgets('the privacy link opens the policy', (t) async {
    final r = await _at(t, step: 3);
    await _tap(t, 'Privacy policy');
    expect(r.fake.log, contains('openUrl:$privacyPolicyUrl'));
  });

  testWidgets('each permission button asks Android, and the state follows', (t) async {
    final f = FakeTrawl(catalog: catalog)..system = _sys(notifications: false, battery: false, alarm: false);
    await _at(t, fake: f, step: 2, size: const Size(360, 1200));
    expect(find.text('Off'), findsNWidgets(3));
    await _tap(t, 'Open battery settings');
    await _tap(t, 'Allow exact alarms');
    expect(f.log, containsAll(['openSettings:battery', 'openSettings:exactAlarm']));
    // Kotlin sends the state again when the person comes back.
    f.emit(SystemEvent(state: _sys()));
    await settle(t);
    expect(find.text('On'), findsNWidgets(3));
  });

  testWidgets('after a refusal the notification button opens settings', (t) async {
    final f = _RefusingTrawl()..system = _sys(notifications: false, alarm: false);
    await _at(t, fake: f, step: 2);
    await _tap(t, 'Turn on');
    expect(f.log, isNot(contains('openSettings:notifications')));
    await _tap(t, 'Open settings');
    expect(f.log, contains('openSettings:notifications'));
    // Saying no does not block the way on.
    expect(_enabled(t, 'Next'), isTrue);
  });

  testWidgets('a link that opened the app is handled after the last step', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fake = FakeTrawl()..launch = LaunchAction(kind: 'add');
    final c = ProviderContainer(overrides: [
      catalogProvider.overrideWithValue(catalog),
      prefsProvider.overrideWithValue(prefs),
      ...fake.overrides,
    ]);
    await t.pumpWidget(UncontrolledProviderScope(container: c, child: const TrawlApp()));
    await settle(t, 1200);
    for (var i = 0; i < 3; i++) {
      await _tap(t, _primary(i));
    }
    await _tap(t, _rights);
    await _tap(t, _local);
    expect(find.text('Add download'), findsNothing);
    await _tap(t, 'Agree and start');
    await settle(t, 1200);
    expect(c.read(routerProvider).state.matchedLocation, Routes.home);
    expect(find.text('Add download'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    c.dispose();
    await t.pump(const Duration(seconds: 5));
  });
}
