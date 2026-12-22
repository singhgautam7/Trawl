import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/theme/app_theme.dart';

/// Every `--k-*` and `--t-*` colour in trawl-tokens.css must equal the Dart
/// value for Buoy (light, dark) and incognito, within 1 per channel.
Map<String, Color> _block(String css, String mode) {
  final m = RegExp('\\[data-mode="$mode"\\]\\{(.*?)\\n\\}', dotAll: true)
      .firstMatch(css)!
      .group(1)!;
  return {
    for (final e in RegExp(r'--([a-z0-9-]+):#([0-9A-Fa-f]{6})').allMatches(m))
      e.group(1)!: Color(0xFF000000 | int.parse(e.group(2)!, radix: 16)),
  };
}

Map<String, Color> _dart(ThemeData t) {
  final c = t.colorScheme;
  final tok = t.extension<TrawlTokens>()!;
  final w = t.extension<TrawlWarning>()!;
  final viz = t.extension<TrawlChartTheme>()!.ramp;
  final out = <String, Color>{
    'k-primary': c.primary,
    'k-on-primary': c.onPrimary,
    'k-primary-container': c.primaryContainer,
    'k-on-primary-container': c.onPrimaryContainer,
    'k-inverse-primary': c.inversePrimary,
    'k-secondary': c.secondary,
    'k-on-secondary': c.onSecondary,
    'k-secondary-container': c.secondaryContainer,
    'k-on-secondary-container': c.onSecondaryContainer,
    'k-error': c.error,
    'k-on-error': c.onError,
    'k-error-container': c.errorContainer,
    'k-on-error-container': c.onErrorContainer,
    'k-warning': w.color,
    'k-warning-container': w.container,
    'k-on-warning-container': w.onContainer,
    'k-surface': c.surface,
    'k-surface-container-lowest': c.surfaceContainerLowest,
    'k-surface-container-low': c.surfaceContainerLow,
    'k-surface-container': c.surfaceContainer,
    'k-surface-container-high': c.surfaceContainerHigh,
    'k-surface-container-highest': c.surfaceContainerHighest,
    'k-on-surface': c.onSurface,
    'k-on-surface-variant': c.onSurfaceVariant,
    'k-outline': c.outline,
    'k-outline-variant': c.outlineVariant,
    'k-inverse-surface': c.inverseSurface,
    'k-inverse-on-surface': c.onInverseSurface,
    't-merging': tok.merging,
    't-merging-container': tok.mergingContainer,
    't-on-merging-container': tok.onMergingContainer,
    't-completed': tok.completed,
    't-completed-container': tok.completedContainer,
    't-on-completed-container': tok.onCompletedContainer,
  };
  for (var i = 0; i < 5; i++) {
    out['k-viz-${i + 1}'] = viz[i];
  }
  for (final k in FileKind.values) {
    final tone = tok.tone(k);
    out['t-${k.name}'] = tone.fg;
    out['t-${k.name}-bg'] = tone.bg;
    out['t-${k.name}-viz'] = tone.viz;
  }
  return out;
}

bool _near(Color a, Color b) =>
    (a.r * 255 - b.r * 255).abs().round() <= 1 &&
    (a.g * 255 - b.g * 255).abs().round() <= 1 &&
    (a.b * 255 - b.b * 255).abs().round() <= 1;

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

void main() {
  final css = File('specs/design/Trawl-project/trawl-tokens.css').readAsStringSync();
  final cases = {
    'light': AppTheme.light(),
    'dark': AppTheme.dark(),
    'incognito': AppTheme.incognito(),
  };
  for (final e in cases.entries) {
    test('Buoy ${e.key} matches trawl-tokens.css', () {
      final want = _block(css, e.key);
      final got = _dart(e.value);
      final bad = <String>[];
      for (final k in want.keys) {
        if (!k.startsWith('k-') && !k.startsWith('t-')) continue;
        final g = got[k];
        if (g == null) {
          bad.add('$k: missing in Dart');
        } else if (!_near(g, want[k]!)) {
          bad.add('$k: css ${_hex(want[k]!)} dart ${_hex(g)}');
        }
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
    });
  }

  test('the parts tints equal the board', () {
    final css = File('specs/design/Trawl-project/trawl-tokens.css').readAsStringSync();
    if (!css.contains('--t-parts:')) return markTestSkipped('This copy of the design is older than the tint.');
    for (final (mode, tok) in [('light', TrawlTokens.light), ('dark', TrawlTokens.dark)]) {
      final block = RegExp('\\[data-mode="$mode"\\]\\{(.*?)\\n\\}', dotAll: true).firstMatch(css)!.group(1)!;
      String of(Color c) => 'rgba(${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()},${c.a.toStringAsFixed(2).substring(1)})';
      expect(block, contains('--t-parts:${of(tok.parts)};'));
      expect(block, contains('--t-parts-paused:${of(tok.partsPaused)};'));
    }
  });
}
