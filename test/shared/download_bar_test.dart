// A bar that changes state ends up drawn exactly as a bar that started there, at every
// motion level, and then nothing ticks (HANDOFF section 9).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/core/theme/app_theme.dart';
import 'package:trawl/shared/widgets/download_bar.dart';

import '../helpers/harness.dart';

final theme = AppTheme.light();

Future<void> show(WidgetTester t, MotionLevel level, DownloadBarMode mode, double? value, {bool inFront = true}) => t.pumpWidget(
  MaterialApp(
    theme: theme,
    home: MotionScope(
      level: level,
      systemOff: false,
      child: TickerMode(
        enabled: inFront,
        child: Center(child: SizedBox(width: 200, child: DownloadBar(mode: mode, value: value))),
      ),
    ),
  ),
);

Future<void> run(WidgetTester t) async {
  for (var i = 0; i < 40; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

final bar = find.descendant(of: find.byType(DownloadBar), matching: find.byType(RepaintBoundary));

bool ticking(WidgetTester t) => t.binding.transientCallbackCount > 0;

void main() {
  for (final level in MotionLevel.values) {
    for (final (name, from, to, value) in [
      ('pause', DownloadBarMode.down, DownloadBarMode.wait, .6),
      ('resume', DownloadBarMode.wait, DownloadBarMode.down, .6),
      ('fail', DownloadBarMode.down, DownloadBarMode.fail, .6),
      ('merge', DownloadBarMode.down, DownloadBarMode.merge, .2),
      ('finish', DownloadBarMode.down, DownloadBarMode.done, 1.0),
    ]) {
      testWidgets('$name ends right at ${level.name}', (t) async {
        final waves = to == DownloadBarMode.down && level == MotionLevel.expressive;
        await show(t, level, from, from == DownloadBarMode.down ? 1.0 : value);
        await show(t, level, to, value);
        await run(t);
        expect(ticking(t), waves);
        if (waves) return; // the wave's phase depends on when it started
        final changed = await captureImage(t.element(bar));
        await t.pumpWidget(const SizedBox());
        await show(t, level, to, value);
        await expectLater(bar, matchesReferenceImage(changed));
      });
    }

    testWidgets('a page that is not in front shows the new state at once, ${level.name}', (t) async {
      await show(t, level, DownloadBarMode.down, .6, inFront: false);
      await show(t, level, DownloadBarMode.wait, .6, inFront: false);
      await t.pump();
      expect(ticking(t), isFalse);
    });
  }

  testWidgets('a paused wave settles over 200 ms and then stops', (t) async {
    await show(t, MotionLevel.expressive, DownloadBarMode.down, .6);
    await show(t, MotionLevel.expressive, DownloadBarMode.wait, .6);
    await t.pump(const Duration(milliseconds: 100));
    expect(ticking(t), isTrue);
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(const Duration(milliseconds: 50));
    expect(ticking(t), isFalse);
  });

  testWidgets('with no size, only work under way moves', (t) async {
    const moving = {DownloadBarMode.probe, DownloadBarMode.down, DownloadBarMode.verify, DownloadBarMode.merge};
    for (final mode in DownloadBarMode.values) {
      if (mode == DownloadBarMode.done) continue;
      await t.pumpWidget(themed(DownloadBar(key: ValueKey(mode), mode: mode), level: MotionLevel.expressive, boundary: false));
      await t.pump(const Duration(seconds: 1));
      expect(ticking(t), moving.contains(mode), reason: mode.name);
    }
  });
}
