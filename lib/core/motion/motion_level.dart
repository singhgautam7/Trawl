import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How much Trawl moves.
enum MotionLevel { expressive, subtle, off }

/// What the person picked. Auto resolves from the phone (see [resolveMotionLevel]).
enum MotionPreference { auto, expressive, subtle, off }

/// Result of the one-off device check. [unknown] until the check has run
/// (Auto then behaves as Expressive).
enum DeviceClass { unknown, normal, low }

/// Total RAM under this (MB, as Android reports it) is a low-end phone
/// ("under 4 GB"). Android reports less than the nominal size (a 4 GB phone
/// shows about 3.6 to 3.8 GB, a 3 GB phone about 2.8 GB), so the cut is 3.5 GB.
const int kLowRamMb = 3584;

DeviceClass classifyDevice({required int? ramMb, bool lowRamFlag = false}) =>
    lowRamFlag || (ramMb != null && ramMb < kLowRamMb)
        ? DeviceClass.low
        : DeviceClass.normal;

/// Level for [pref] on a phone of class [device]. The phone wins: with
/// [systemOff] (Remove animations) the answer is always Off.
MotionLevel resolveMotionLevel(
  MotionPreference pref,
  DeviceClass device, {
  bool systemOff = false,
}) {
  if (systemOff) return MotionLevel.off;
  return switch (pref) {
    MotionPreference.expressive => MotionLevel.expressive,
    MotionPreference.subtle => MotionLevel.subtle,
    MotionPreference.off => MotionLevel.off,
    MotionPreference.auto => device == DeviceClass.low
        ? MotionLevel.subtle
        : MotionLevel.expressive,
  };
}

/// Device class. [check] is called once after the first frame; whoever
/// persists the result restores it with [restore] on the next start.
class MotionDeviceNotifier extends Notifier<DeviceClass> {
  @override
  DeviceClass build() => DeviceClass.unknown;

  void restore(DeviceClass c) => state = c;

  /// [probe] returns (total RAM in MB, isLowRamDevice); null = not Android.
  /// Returns the class so the caller can store it.
  Future<DeviceClass> check(Future<(int, bool)?> Function() probe) async {
    if (state != DeviceClass.unknown) return state;
    try {
      final r = await probe();
      state = r == null
          ? DeviceClass.normal
          : classifyDevice(ramMb: r.$1, lowRamFlag: r.$2);
    } catch (e) {
      debugPrint('Trawl: device class check failed (non-fatal): $e');
    }
    return state;
  }
}

final motionDeviceProvider =
    NotifierProvider<MotionDeviceNotifier, DeviceClass>(
        MotionDeviceNotifier.new);

/// The level for everything below it. One instance sits above the navigator
/// (see `TrawlApp`); `TrawlMotion.levelOf` reads it.
class MotionScope extends InheritedWidget {
  const MotionScope({
    super.key,
    required this.level,
    required this.systemOff,
    required super.child,
  });

  /// Effective level (already Off when [systemOff]).
  final MotionLevel level;

  /// The phone's Remove animations is on.
  final bool systemOff;

  static MotionScope? maybeOf(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<MotionScope>();

  @override
  bool updateShouldNotify(MotionScope old) =>
      old.level != level || old.systemOff != systemOff;
}
