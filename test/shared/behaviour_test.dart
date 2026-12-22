import 'package:flutter/material.dart';
import 'package:trawl/core/settings/settings_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/app/nav_shell.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/core/utils/breakpoints.dart';
import 'package:trawl/shared/widgets/password_focus.dart';
import 'package:trawl/shared/widgets/app_button.dart';
import 'package:trawl/shared/widgets/status_tabs.dart';
import 'package:trawl/shared/widgets/trawl_list.dart';

import '../helpers/harness.dart';

void main() {
  group('motion level', () {
    test('auto follows the device class', () {
      expect(resolveMotionLevel(MotionPreference.auto, DeviceClass.normal),
          MotionLevel.expressive);
      expect(resolveMotionLevel(MotionPreference.auto, DeviceClass.unknown),
          MotionLevel.expressive);
      expect(resolveMotionLevel(MotionPreference.auto, DeviceClass.low),
          MotionLevel.subtle);
    });

    test('a choice beats the device, system Remove animations beats all', () {
      expect(resolveMotionLevel(MotionPreference.expressive, DeviceClass.low),
          MotionLevel.expressive);
      expect(resolveMotionLevel(MotionPreference.off, DeviceClass.normal),
          MotionLevel.off);
      expect(
          resolveMotionLevel(MotionPreference.expressive, DeviceClass.normal,
              systemOff: true),
          MotionLevel.off);
    });

    test('RAM under 3584 MB is low', () {
      expect(classifyDevice(ramMb: 3583), DeviceClass.low);
      expect(classifyDevice(ramMb: 3584), DeviceClass.normal);
      expect(classifyDevice(ramMb: 8000, lowRamFlag: true), DeviceClass.low);
    });
  });

  group('bottom padding', () {
    Future<double> pad(WidgetTester t, double bottomPx) async {
      t.view.physicalSize = const Size(720, 1560);
      t.view.devicePixelRatio = 2;
      t.view.viewPadding = FakeViewPadding(bottom: bottomPx);
      t.view.padding = FakeViewPadding(bottom: bottomPx);
      addTearDown(t.view.reset);
      late double nav, sys;
      await t.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          nav = navBarBottomPadding(c);
          sys = systemNavBarInset(c);
          return const SizedBox();
        }),
      ));
      expect(sys, bottomPx / 2);
      return nav;
    }

    testWidgets('3-button bar (48 dp) lifts the pill clearance', (t) async {
      expect(await pad(t, 96), 48 + 86);
    });

    testWidgets('gesture bar (small inset) keeps the 22 dp floor', (t) async {
      expect(await pad(t, 20), 22 + 86);
    });
  });

  group('200% text', () {
    Widget wide(Widget c) => themed(c, textScale: 2, boundary: false);

    testWidgets('buttons', (t) async {
      await t.pumpWidget(wide(Column(children: [
        AppButton(label: 'Pause all', type: AppButtonType.primary, onPressed: () {}),
        AppButton(label: 'Remove', type: AppButtonType.danger, onPressed: () {}),
        AppButton(label: 'Cancel', type: AppButtonType.outline, onPressed: () {}),
      ])));
      expect(t.takeException(), isNull);
    });

    testWidgets('rows', (t) async {
      await t.pumpWidget(wide(Column(children: [
        TrawlListRow(
          title: 'ubuntu-24.04.2-desktop-amd64.iso',
          subtitle: '3.7 of 5.9 GB, 8.4 MB/s, 4 min left',
          trailing: const Icon(Icons.chevron_right),
          onTap: () {},
        ),
      ])));
      expect(t.takeException(), isNull);
    });

    testWidgets('tabs', (t) async {
      await t.pumpWidget(wide(StatusTabs(
        tabs: const [
          StatusTab('All', 10),
          StatusTab('Downloading', 3),
          StatusTab('Queued', 3),
        ],
        selected: 0,
        onSelected: (_) {},
      )));
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('shell: tabs switch and Add calls back', (t) async {
    t.view.physicalSize = const Size(720, 1560);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    var index = 0;
    var adds = 0;
    var browser = 0;
    await t.pumpWidget(ProviderScope(
      overrides: [settingProvider.overrideWith((ref, key) => key == 'ui.fabLayout' ? 'swapped' : null)],
      child: themed(
        StatefulBuilder(
          builder: (c, set) => NavShell(
            index: index,
            onSelect: (i) => set(() => index = i),
            onAdd: () => adds++,
            onBrowser: () => browser++,
            closeIn: (_) async => false,
            child: const SizedBox.expand(),
          ),
        ),
        boundary: false,
      ),
    ));
    // `ui.fabLayout` = Browser and Add.
    expect(t.getCenter(find.bySemanticsLabel('Browser')).dx, lessThan(t.getCenter(find.bySemanticsLabel('Add download')).dx));
    await t.tap(find.bySemanticsLabel('Browser'));
    await t.pump(const Duration(milliseconds: 500));
    expect(browser, 1);
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.bySemanticsLabel('Downloads'));
    await t.pump(const Duration(milliseconds: 500));
    expect(index, 1);
    await t.tap(find.bySemanticsLabel('More'));
    await t.pump(const Duration(milliseconds: 500));
    expect(index, 2);
    await t.tap(find.bySemanticsLabel('Add download'));
    expect(adds, 1);
  });

  testWidgets('a password field asks for the keyboard to close once more after it is left, unless another field took it', (t) async {
    final first = FocusNode(), other = FocusNode();
    addTearDown(first.dispose);
    addTearDown(other.dispose);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          PasswordFocus(child: TextField(focusNode: first, obscureText: true)),
          TextField(focusNode: other),
        ]),
      ),
    ));
    int hides() => t.testTextInput.log.where((c) => c.method == 'TextInput.hide').length;
    first.requestFocus();
    await t.pump();
    other.requestFocus();
    await t.pump();
    await t.pump(PasswordFocus.settle);
    expect(hides(), 0);
    first.requestFocus();
    await t.pump();
    first.unfocus();
    await t.pump();
    final atOnce = hides();
    await t.pump(PasswordFocus.settle);
    expect(hides(), atOnce + 1);
  });
}
