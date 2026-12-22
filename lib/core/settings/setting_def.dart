import 'dart:convert';

import 'package:flutter/services.dart';

import '../format/format.dart';

enum SettingType { toggle, slider, choice, number, action, text, multi, screen, folder, time }

enum SettingStore { engine, ui }

class SettingOption {
  const SettingOption(this.value, this.label);
  final Object value;
  final String label;
}

/// One row of assets/settings.json. Defaults and limits live there and nowhere else.
class SettingDef {
  SettingDef.fromJson(Map<String, dynamic> j)
    : key = j['key'] as String,
      label = j['label'] as String,
      sub = j['sub'] as String?,
      type = SettingType.values.byName(j['type'] as String),
      defaultValue = j['default'],
      options = [
        for (final o in (j['options'] as List?) ?? const []) SettingOption(o['v'] as Object, o['l'] as String),
      ],
      min = j['min'] as num?,
      max = j['max'] as num?,
      step = j['step'] as num?,
      unit = (j['unit'] as String?) ?? '',
      presets = ((j['presets'] as List?) ?? const []).cast<num>(),
      maxLength = j['maxLength'] as int?,
      builtin = ((j['builtin'] as Map?) ?? const {}).cast<String, String>(),
      page = j['page'] as String,
      group = j['group'] as String,
      store = SettingStore.values.byName(j['store'] as String),
      soon = j['soon'] == true,
      secret = j['secret'] == true;

  final String key;
  final String label;
  final String? sub;
  final SettingType type;
  final Object? defaultValue;
  final List<SettingOption> options;
  final num? min;
  final num? max;
  final num? step;

  /// "", bytes, bytesPerSec, days, ms, min or %.
  final String unit;
  final List<num> presets;
  final int? maxLength;

  /// `fs.typeMap` only: the extensions each file type starts with, split by spaces.
  final Map<String, String> builtin;

  /// "Downloads › Advanced".
  final String page;
  final String group;
  final SettingStore store;

  /// Listed but disabled under the "Coming soon" note.
  final bool soon;

  /// Write-only. The value reads back as true when set.
  final bool secret;

  bool get isWildcard => key.endsWith('*');

  /// Rows that hold a value (not buttons or links to other screens).
  bool get hasValue => type != SettingType.action && type != SettingType.screen && !isWildcard;

  /// The page names, cleaned of the notes the catalogue left in a few of them.
  List<String> get pagePath => page.replaceAll(RegExp(r'\s*\(.*\)'), '').split(' › ');

  /// Whether [v] is allowed: the type, the options and the limits.
  bool isValid(Object? v) => switch (type) {
    SettingType.toggle => v is bool,
    SettingType.slider ||
    SettingType.number => v is num && (v is int || defaultValue is double) && v >= min! && v <= max!,
    SettingType.choice => options.isEmpty ? v is String : options.any((o) => o.value == v),
    SettingType.multi =>
      v is List &&
          v.toSet().length == v.length &&
          v.every((e) => options.isEmpty ? e is String : options.any((o) => o.value == e)),
    SettingType.time => v is int && v >= 0 && v < 1440,
    SettingType.text => v is String && (maxLength == null || v.length <= maxLength!),
    SettingType.folder => v is String,
    SettingType.action || SettingType.screen => false,
  };

  /// The value as the row shows it: "3", "Off", "2 GB", "5 of 8", "2:00 AM", "Every day", "Not set".
  String display(Object? v) {
    switch (type) {
      case SettingType.toggle:
        return v == true ? 'On' : 'Off';
      case SettingType.slider:
        return _withUnit(v);
      case SettingType.number:
        return v is num && v == 0 && min == 0 ? 'Off' : _withUnit(v);
      case SettingType.choice:
        return options.where((o) => o.value == v).map((o) => o.label).firstOrNull ?? '$v';
      case SettingType.multi:
        final n = v is List ? v.length : 0;
        if (n == 0) return 'None';
        if (options.isEmpty) return '$n';
        // Only the days setting has whole-number options.
        if (n == options.length) {
          return options.first.value is int ? 'Every day' : 'All';
        }
        return '$n of ${options.length}';
      case SettingType.time:
        return v is int ? formatMinutes(v) : '';
      case SettingType.text:
        if (secret) return v == true ? 'Set' : 'Not set';
        return v is String && v.isNotEmpty ? v : 'Not set';
      case SettingType.folder:
        if (v is! String || v.isEmpty) return 'Not set';
        final last = Uri.decodeComponent(v).split(RegExp(r'[/:]')).where((s) => s.isNotEmpty);
        return last.isEmpty ? v : last.last;
      case SettingType.action || SettingType.screen:
        return '';
    }
  }

  String _withUnit(Object? v) {
    if (v is! num) return '$v';
    final n = v == v.roundToDouble() ? v.round() : v;
    return switch (unit) {
      'bytes' => formatBytes(n.round()),
      'bytesPerSec' => formatSpeed(n.round()),
      'days' => countWord(n.round(), 'day'),
      'ms' => n >= 1000 && n % 1000 == 0 ? '${n ~/ 1000} s' : '$n ms',
      'min' => n >= 60 && n % 60 == 0 ? '${n ~/ 60} h' : '$n min',
      '%' => '$n%',
      _ => '$n',
    };
  }
}

const _typeFolderKinds = [
  'videos',
  'music',
  'photos',
  'documents',
  'compressed',
  'programs',
  'torrents',
  'subtitles',
  'others',
];

class SettingsCatalog {
  SettingsCatalog._(this.defs, this.byKey);

  /// The rows as in the file, in order. `fs.typeFolder.*` is one row here.
  final List<SettingDef> defs;

  /// Every key that holds a value. `fs.typeFolder.*` is its nine keys.
  final Map<String, SettingDef> byKey;

  static Future<SettingsCatalog> load([AssetBundle? bundle]) async =>
      parse(await (bundle ?? rootBundle).loadString('assets/settings.json'));

  static SettingsCatalog parse(String json) {
    final defs = <SettingDef>[];
    final byKey = <String, SettingDef>{};
    for (final raw in (jsonDecode(json) as List).cast<Map<String, dynamic>>()) {
      final d = SettingDef.fromJson(raw);
      defs.add(d);
      if (d.isWildcard) {
        final base = d.key.substring(0, d.key.length - 1);
        for (final k in _typeFolderKinds) {
          byKey['$base$k'] = SettingDef.fromJson({
            ...raw,
            'key': '$base$k',
            'label': k[0].toUpperCase() + k.substring(1),
          });
        }
      } else {
        byKey[d.key] = d;
      }
    }
    return SettingsCatalog._(defs, byKey);
  }

  SettingDef operator [](String key) => byKey[key] ?? (throw ArgumentError('Unknown setting $key'));

  /// Rows whose label, hint, page or option names hold every word of [query]. Label hits first.
  List<SettingDef> search(String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final hits = <(int, SettingDef)>[];
    for (final d in defs) {
      final label = d.label.toLowerCase();
      final rest = [d.sub ?? '', d.page, ...d.options.map((o) => o.label)].join(' ').toLowerCase();
      if (words.every((w) => label.contains(w))) {
        hits.add((0, d));
      } else if (words.every((w) => label.contains(w) || rest.contains(w))) {
        hits.add((1, d));
      }
    }
    hits.sort((a, b) => a.$1.compareTo(b.$1)); // stable in Dart 3
    return [for (final h in hits) h.$2];
  }
}
