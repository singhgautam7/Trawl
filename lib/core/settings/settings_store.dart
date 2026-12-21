import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/apis.dart';
import 'setting_def.dart';

/// Overridden in main with the values from [bootSettings].
final catalogProvider = Provider<SettingsCatalog>((ref) => throw UnimplementedError('override catalogProvider'));
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override prefsProvider'));

const _first = ['ui.theme', 'ui.accent', 'ui.dynamicColor', 'ui.expressive', 'ui.black', 'ui.reduceMotion'];
const _onboardedKey = 'ui.onboarded';

/// What the first frame needs, read before runApp. Engine settings load after.
class Boot {
  Boot(this.catalog, this.prefs);
  final SettingsCatalog catalog;
  final SharedPreferences prefs;

  /// Theme mode, family, dynamic colour, expressive, pure black and motion, by key.
  late final Map<String, Object?> first = {
    for (final k in _first) k: _readPref(prefs, catalog[k]) ?? catalog[k].defaultValue,
  };

  bool get onboarded => prefs.getBool(_onboardedKey) ?? false;

  List<Override> get overrides => [catalogProvider.overrideWithValue(catalog), prefsProvider.overrideWithValue(prefs)];
}

Future<Boot> bootSettings({AssetBundle? bundle}) async =>
    Boot(await SettingsCatalog.load(bundle), await SharedPreferences.getInstance());

Object? _readPref(SharedPreferences prefs, SettingDef d) {
  final raw = prefs.get(d.key);
  if (raw == null) return null;
  final v = raw is List
      ? [for (final s in raw) d.options.where((o) => '${o.value}' == s).map((o) => o.value).firstOrNull ?? s]
      : raw;
  return d.isValid(v) ? v : null;
}

Future<void> _writePref(SharedPreferences prefs, String key, Object? v) => switch (v) {
  bool() => prefs.setBool(key, v),
  int() => prefs.setInt(key, v),
  double() => prefs.setDouble(key, v),
  String() => prefs.setString(key, v),
  List() => prefs.setStringList(key, [for (final e in v) '$e']),
  _ => prefs.remove(key),
};

/// Every value by key, readable at once after boot. `ui` keys come from SharedPreferences,
/// `engine` keys from Kotlin once [loadEngine] finishes.
class SettingsNotifier extends Notifier<Map<String, Object?>> {
  var _disposed = false;

  SettingsCatalog get _cat => ref.read(catalogProvider);

  @override
  Map<String, Object?> build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final prefs = ref.read(prefsProvider);
    final m = {
      for (final d in _cat.byKey.values)
        if (d.hasValue) d.key: d.store == SettingStore.ui ? _readPref(prefs, d) ?? d.defaultValue : d.defaultValue,
    };
    Future.microtask(loadEngine);
    return m;
  }

  Future<void> loadEngine() async {
    if (_disposed) return;
    final all = await ref.read(settingsApiProvider).getAll();
    if (_disposed) return;
    state = {
      ...state,
      for (final e in all.entries)
        if (_cat.byKey[e.key] case final d? when d.store == SettingStore.engine && (d.secret || d.isValid(e.value)))
          e.key: e.value,
    };
  }

  /// Updates at once and undoes the change when Kotlin refuses it. False when the value
  /// is not allowed or was refused.
  Future<bool> setSetting(String key, Object? value) async {
    final d = _cat.byKey[key];
    if (d == null || !d.hasValue || !d.isValid(value)) return false;
    final old = state[key];
    final shown = d.secret ? (value as String).isNotEmpty : value;
    state = {...state, key: shown};
    if (d.store == SettingStore.ui) {
      await _writePref(ref.read(prefsProvider), key, value);
      return true;
    }
    var ok = false;
    try {
      ok = await ref.read(settingsApiProvider).set(key, value);
    } finally {
      if (!ok && !_disposed && state[key] == shown) state = {...state, key: old};
    }
    return ok;
  }

  Future<void> resetAll() async {
    final prefs = ref.read(prefsProvider);
    state = {
      for (final d in _cat.byKey.values)
        if (d.hasValue) d.key: d.defaultValue,
    };
    for (final d in _cat.byKey.values) {
      if (d.store == SettingStore.ui) await prefs.remove(d.key);
    }
    await ref.read(settingsApiProvider).resetAll();
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, Map<String, Object?>>(SettingsNotifier.new);

/// One value. Only rebuilds when this key changes.
final settingProvider = Provider.family<Object?, String>(
  (ref, key) => ref.watch(settingsProvider.select((m) => m[key])),
);

class OnboardedNotifier extends Notifier<bool> {
  @override
  bool build() => ref.read(prefsProvider).getBool(_onboardedKey) ?? false;

  Future<void> finish() async {
    state = true;
    await ref.read(prefsProvider).setBool(_onboardedKey, true);
  }
}

final onboardedProvider = NotifierProvider<OnboardedNotifier, bool>(OnboardedNotifier.new);
