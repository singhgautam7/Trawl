import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// v7.1.1 one corner rule for every vertical bar chart: top radius equals
/// bottom radius, at most [maxRadius], at most a third of the bar width (so
/// a year of hair-thin daily bars stays nearly square, never a pill), and at
/// most half the bar height (tiny bars stay clean).
///
/// Charts that can draw negative bars mirror the same radius downward.
/// Stacked joints are capped by this radius too, so no segment is top-heavy.
abstract final class TrawlBarStyle {
  /// The ceiling for every bar: TrawlRadius.md, the app's universal corner
  /// (was 4, which read sharp next to the 8-12 dp cards around the charts).
  static const double maxRadius = 8;

  static double radius(double barWidth, [double barHeight = double.infinity]) {
    final r = math.min(maxRadius, math.min(barWidth / 3, barHeight / 2));
    return r.isNaN || r < 0 ? 0 : r;
  }

  /// All four corners, for fl_chart `BarChartRodData.borderRadius`.
  static BorderRadius rod(double width) =>
      BorderRadius.all(Radius.circular(radius(width)));
}
