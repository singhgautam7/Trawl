// Bar chart for sizes (Analytics): bytes per day or per type, in the same shape
// as Kuber's money chart: single or stacked bars, one bar selected (others at 38%) or bars after an
// index faded to 50% (future years), compact labels on the right, dashed
// gridlines, solid baseline. fl_chart, like the rest of Trawl's charts.

import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import 'chart_motion.dart';
import 'trawl_bar_style.dart';

class TrawlBar {
  final String label;

  /// Stack segments bottom to top.
  final List<double> values;
  const TrawlBar(this.label, this.values);
  double get total => values.fold(0.0, (s, v) => s + v);
}

class TrawlBarChart extends StatelessWidget {
  final List<TrawlBar> bars;
  final List<Color> colors;
  final int? selected;
  final int? fadeFrom;
  final double height;

  /// Axis label for a value, for example `formatBytes`.
  final String Function(double) formatAxis;

  const TrawlBarChart({
    super.key,
    required this.bars,
    required this.colors,
    required this.formatAxis,
    this.selected,
    this.fadeFrom,
    this.height = 132,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final maxY = max(1.0, bars.fold(0.0, (m, b) => max(m, b.total))) * 1.1;
    final width = bars.length > 14 ? 8.0 : 14.0;
    return SizedBox(
      height: height + 24,
      child: ChartDrawIn(
        kind: ChartKind.bars,
        count: bars.length,
        builder: (context, p) => BarChart(
        BarChartData(
          maxY: maxY,
          alignment: BarChartAlignment.spaceAround,
          barTouchData: BarTouchData(enabled: false),
          borderData: FlBorderData(
            show: true,
            border: Border(bottom: BorderSide(color: cs.outlineVariant)),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY / 3,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: cs.outlineVariant, strokeWidth: 1, dashArray: [4, 4]),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                interval: maxY / 3,
                getTitlesWidget: (v, meta) => v == meta.max
                    ? const SizedBox.shrink()
                    : Text(formatAxis(v),
                        style: tt.labelSmall!.copyWith(color: cs.onSurfaceVariant)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                getTitlesWidget: (v, meta) {
                  final i = v.toInt();
                  if (i < 0 || i >= bars.length) return const SizedBox.shrink();
                  final every = (bars.length / 6).ceil();
                  if (i % every != 0 && i != selected) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(bars[i].label,
                        style: tt.labelSmall!.copyWith(
                            color: i == selected ? cs.onSurface : cs.onSurfaceVariant,
                            fontWeight: i == selected ? FontWeight.w700 : null)),
                  );
                },
              ),
            ),
          ),
          barGroups: riseBars([
            for (var i = 0; i < bars.length; i++)
              BarChartGroupData(x: i, barRods: [
                () {
                  final alpha = selected != null && i != selected
                      ? 0.38
                      : (fadeFrom != null && i >= fadeFrom! ? 0.5 : 1.0);
                  var from = 0.0;
                  final stack = <BarChartRodStackItem>[];
                  for (var s = 0; s < bars[i].values.length; s++) {
                    final to = from + bars[i].values[s];
                    stack.add(BarChartRodStackItem(
                        from, to, colors[s % colors.length].withValues(alpha: alpha)));
                    from = to;
                  }
                  return BarChartRodData(
                    toY: bars[i].total,
                    width: width,
                    rodStackItems: stack,
                    color: colors.first.withValues(alpha: alpha),
                    borderRadius: TrawlBarStyle.rod(width),
                  );
                }(),
              ]),
          ], p),
        ),
        duration: chartSwapDuration(context, drawing: isDrawing(p)),
        curve: chartSwapCurve(context),
      ),
      ),
    );
  }
}
