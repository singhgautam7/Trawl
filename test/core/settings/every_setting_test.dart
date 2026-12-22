import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/features/settings/settings_model.dart';

/// A setting that is shown and read nowhere changes nothing.
void main() {
  test('every setting is read somewhere or not shown', () {
    final source = [
      for (final root in ['lib', 'android/app/src/main/kotlin'])
        for (final f in Directory(root).listSync(recursive: true).whereType<File>())
          // settings_model names keys only to order and hide rows.
          if ((f.path.endsWith('.dart') || f.path.endsWith('.kt')) &&
              !f.path.endsWith('.g.dart') &&
              !f.path.endsWith('.g.kt') &&
              !f.path.endsWith('settings_model.dart'))
            f.readAsStringSync(),
    ].join('\n');
    // Also keys put together from a fixed start, as in "fs.typeFolder." + type.
    final starts = [for (final m in RegExp(r'''["']([a-z]+\.[\w.]*\.)(?:["']\s*\+|\$)''').allMatches(source)) m[1]!];
    final keys = [for (final d in jsonDecode(File('assets/settings.json').readAsStringSync()) as List) (d as Map)['key'] as String];

    expect([
      for (final k in keys)
        if (!notShown.contains(k) && !source.contains("'$k'") && !source.contains('"$k"') && !starts.any(k.startsWith)) k,
    ], isEmpty);
  });
}
