import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../motion/motion_level.dart';
import '../settings/settings_store.dart';
import 'theme_families.dart';

/// The theme choices, as a plain value.
@immutable
class ThemeSettings {
  const ThemeSettings({
    this.familyId = 'buoy',
    this.mode = ThemeMode.system,
    this.dynamicColor = false,
    this.expressive = true,
    this.pureBlack = false,
    this.motion = MotionPreference.auto,
  });

  /// A [TrawlFamily.id]. Unknown ids fall back to Buoy.
  final String familyId;
  final ThemeMode mode;

  /// Wallpaper colours (off by default).
  final bool dynamicColor;
  final bool expressive;
  final bool pureBlack;
  final MotionPreference motion;

  ThemeVariant get variant => ThemeVariant.values.firstWhere(
        (v) => TrawlFamily.of(v).id == familyId,
        orElse: () => ThemeVariant.buoy,
      );

  ThemeSettings copyWith({
    String? familyId,
    ThemeMode? mode,
    bool? dynamicColor,
    bool? expressive,
    bool? pureBlack,
    MotionPreference? motion,
  }) =>
      ThemeSettings(
        familyId: familyId ?? this.familyId,
        mode: mode ?? this.mode,
        dynamicColor: dynamicColor ?? this.dynamicColor,
        expressive: expressive ?? this.expressive,
        pureBlack: pureBlack ?? this.pureBlack,
        motion: motion ?? this.motion,
      );

  @override
  bool operator ==(Object other) =>
      other is ThemeSettings &&
      other.familyId == familyId &&
      other.mode == mode &&
      other.dynamicColor == dynamicColor &&
      other.expressive == expressive &&
      other.pureBlack == pureBlack &&
      other.motion == motion;

  @override
  int get hashCode =>
      Object.hash(familyId, mode, dynamicColor, expressive, pureBlack, motion);
}

/// Built from the settings keys, so a changed setting applies at once and the
/// first frame (settings are read before runApp) is already right.
final themeSettingsProvider = Provider<ThemeSettings>((ref) {
  T v<T>(String key, T fallback) {
    final x = ref.watch(settingProvider(key));
    return x is T ? x : fallback;
  }

  return ThemeSettings(
    familyId: v('ui.accent', 'buoy'),
    mode: ThemeMode.values.asNameMap()[v('ui.theme', 'system')] ?? ThemeMode.system,
    dynamicColor: v('ui.dynamicColor', false),
    expressive: v('ui.expressive', true),
    pureBlack: v('ui.black', false),
    motion: MotionPreference.values.asNameMap()[v('ui.reduceMotion', 'auto')] ??
        MotionPreference.auto,
  );
});

/// Effective level from the preference and the device class. The phone's
/// Remove animations is applied on top, per build, by `TrawlApp`.
final motionLevelProvider = Provider<MotionLevel>((ref) => resolveMotionLevel(
      ref.watch(themeSettingsProvider.select((s) => s.motion)),
      ref.watch(motionDeviceProvider),
    ));
