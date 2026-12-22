import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/channel/api.g.dart';
import '../../../core/data/downloads.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/app_theme.dart';
import 'row_text.dart';

/// Whether the row of [r] has a tint behind it: while it downloads or is paused, and has finished ranges to show.
bool isTinted(DlRow r, List<int>? fill) =>
    (r.state == DlState.downloading || r.state == DlState.paused) && fill != null && fill.isNotEmpty;

/// [isTinted] for one id, for what changes its colour on the tint.
final tintedProvider = Provider.autoDispose.family<bool, int>((ref, id) {
  final r = ref.watch(rowProvider(id));
  return r != null && isTinted(r, ref.watch(progressProvider(id).select((p) => p?.fill)));
});

/// What is finished: ranges of the file for a web download, 20 cells of 0 to 1 for a torrent.
@immutable
class PartsFill {
  const PartsFill.ranges(this.values) : cells = false;
  const PartsFill.cells(this.values) : cells = true;

  factory PartsFill.of(DlRow r, List<int> fill) => isTorrent(r)
      ? PartsFill.cells(density([for (final v in fill) v / 100]))
      : PartsFill.ranges([for (final v in fill) v / 10000]);

  final List<double> values;
  final bool cells;

  static const cellCount = 20;

  /// Any number of [from] cells as [cellCount], each the average of what it covers.
  static List<double> density(List<double> from) {
    final step = from.length / cellCount;
    return [
      for (var i = 0; i < cellCount; i++)
        [
          for (var k = (i * step).floor(); k < math.min(from.length, ((i + 1) * step).ceil()); k++)
            from[k] * (math.min(k + 1, (i + 1) * step) - math.max(k, i * step)),
        ].fold(0.0, (a, b) => a + b) / step,
    ];
  }

  /// Ends move from where they were; a range that is new grows from its start. Never past [to].
  static PartsFill lerp(PartsFill from, PartsFill to, double t) {
    if (t >= 1 || from.cells != to.cells) return to;
    final a = from.values, b = to.values;
    if (to.cells) return PartsFill.cells([for (var i = 0; i < b.length; i++) ui.lerpDouble(a[i], b[i], t)!]);
    final out = <double>[];
    for (var i = 0; i < b.length; i += 2) {
      final start = b[i], end = b[i + 1];
      var was = start;
      for (var k = 0; k < a.length; k += 2) {
        if (a[k] >= start && a[k] <= end) was = math.max(was, math.min(a[k + 1], end));
      }
      out..add(start)..add(ui.lerpDouble(was, end, t)!);
    }
    return PartsFill.ranges(out);
  }

  @override
  bool operator ==(Object other) => other is PartsFill && other.cells == cells && listEquals(other.values, values);

  @override
  int get hashCode => Object.hash(cells, Object.hashAll(values));
}

class _FillTween extends Tween<PartsFill> {
  _FillTween({super.end});

  @override
  PartsFill lerp(double t) => PartsFill.lerp(begin!, end!, t);
}

/// What to fill across a row [width] wide: from, to, and how much of the tint (0 to 1). Edges are sharp.
/// Ranges closer than [PartsTint.minGap] join.
@visibleForTesting
List<(double, double, double)> tintBands(PartsFill fill, double width) {
  final v = fill.values;
  if (fill.cells) return [for (final (i, d) in v.indexed) (i / v.length * width, (i + 1) / v.length * width, d)];
  final out = <(double, double, double)>[];
  for (var i = 0; i < v.length; i += 2) {
    final a = v[i] * width, b = v[i + 1] * width;
    if (b <= a) continue;
    if (out.isNotEmpty && a - out.last.$2 < PartsTint.minGap) {
      out.last = (out.last.$1, b, 1);
    } else {
      out.add((a, b, 1));
    }
  }
  return out;
}

/// The faint tint behind a row that shows which ranges are finished (HANDOFF rule 16). The row's width is the
/// whole file. It says nothing a screen reader needs: the bar has the total and Details has the parts.
class PartsTint extends ConsumerStatefulWidget {
  const PartsTint({super.key, required this.row});
  final DlRow row;

  static const double minGap = 8;

  @override
  ConsumerState<PartsTint> createState() => _PartsTintState();
}

class _PartsTintState extends ConsumerState<PartsTint> {
  /// Stays while the tint fades out.
  PartsFill? _last;

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final fill = ref.watch(progressProvider(r.id).select((p) => p?.fill)) ?? r.fill;
    final shown = isTinted(r, fill);
    if (shown) _last = PartsFill.of(r, fill!);
    final last = _last;
    if (last == null) return const SizedBox.shrink();
    final t = context.trawl;
    final color = r.state == DlState.paused ? t.partsPaused : t.parts;
    final level = TrawlMotion.levelOf(context);
    final off = level == MotionLevel.off;
    return IgnorePointer(
      child: RepaintBoundary(
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: shown ? color : color.withValues(alpha: 0)),
          duration: off ? Duration.zero : (shown ? TrawlMotion.fxFast : TrawlMotion.fxDefault),
          curve: TrawlMotion.curveEffects,
          builder: (context, c, _) => TweenAnimationBuilder<PartsFill>(
            tween: _FillTween(end: last),
            duration: off ? Duration.zero : TrawlMotion.standardCurve.settle,
            curve: TrawlMotion.standardCurve,
            builder: (context, f, _) => CustomPaint(painter: _TintPainter(f, c!), size: Size.infinite),
          ),
        ),
      ),
    );
  }
}

class _TintPainter extends CustomPainter {
  _TintPainter(this.fill, this.color);
  final PartsFill fill;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0) return;
    // Not smoothed: neighbours that share an edge would show a seam.
    final paint = Paint()..isAntiAlias = false;
    for (final (a, b, d) in tintBands(fill, size.width)) {
      canvas.drawRect(Rect.fromLTRB(a, 0, b, size.height), paint..color = color.withValues(alpha: color.a * d));
    }
  }

  @override
  bool shouldRepaint(_TintPainter old) => old.fill != fill || old.color != color;
}
