import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Shake to add vibration strength. Persisted by index, so keep the order.
/// [ms] / [amp] go to Android's VibrationEffect.createOneShot; [fallbackMs] is
/// used on phones without amplitude control (they only have one strength, so
/// a longer buzz stands in for a stronger one).
enum ShakeVibration {
  off(0, 0, 0),
  light(30, 110, 25),
  medium(50, 200, 60),
  strong(80, 255, 110);

  final int ms;
  final int amp;
  final int fallbackMs;
  const ShakeVibration(this.ms, this.amp, this.fallbackMs);
}

const _shakeChannel = MethodChannel('com.grs.trawl/shake');

/// The five Trawl haptics (motion.md "Haptics"). Rules enforced here: the
/// Haptics switch must be on ([enabled], default off), at most one haptic per
/// 50 ms, none while a scroll is active ([scrolling], set by the listener in
/// app.dart). They do not depend on the Motion level.
///
/// Flutter has no CONFIRM / REJECT / GESTURE_THRESHOLD constants, so those use
/// the closest call (confirm = light, reject = heavy, threshold = medium).
abstract final class TrawlHaptics {
  /// The Haptics switch. Mirrors [hapticsEnabledProvider].
  static bool enabled = false;

  /// True between a scroll start and its end (fling included).
  static bool scrolling = false;

  static const Duration minGap = Duration(milliseconds: 50);

  /// Clock, replaceable in tests.
  static DateTime Function() now = DateTime.now;
  static DateTime? _last;

  /// Clears the throttle (tests).
  static void reset() => _last = null;

  static bool _allow() {
    if (!enabled || scrolling) return false;
    final t = now();
    final l = _last;
    if (l != null && t.difference(l) < minGap) return false;
    _last = t;
    return true;
  }

  /// A selection changed: switch, checkbox, radio, chip, segmented, tab, nav.
  static void tick() {
    if (_allow()) HapticFeedback.selectionClick();
  }

  /// A long press triggered (only at the trigger, not the hold).
  static void longPress() {
    if (_allow()) HapticFeedback.mediumImpact();
  }

  /// A drag crossed its commit point.
  static void threshold() {
    if (_allow()) HapticFeedback.mediumImpact();
  }

  /// Save or success.
  static void confirm() {
    if (_allow()) HapticFeedback.lightImpact();
  }

  /// An action failed.
  static void reject() {
    if (_allow()) HapticFeedback.heavyImpact();
  }

  /// Shake to add: a real vibration on the native Vibrator (not a keyboard
  /// tap click). It has its own Off level, so it does not depend on the
  /// Haptics switch (that switch is for UI taps and defaults to off).
  static void shake(ShakeVibration level) {
    if (level == ShakeVibration.off) return;
    _shakeChannel.invokeMethod<bool>('vibrate', {
      'ms': level.ms,
      'amp': level.amp,
      'fallbackMs': level.fallbackMs,
    }).catchError((Object e) {
      debugPrint('Trawl: shake vibration failed: $e');
      return false;
    });
  }
}
