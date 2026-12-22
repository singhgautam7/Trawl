import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart';

/// HANDOFF section 9, "Speed test line": linear, 500 ms. Jumps when motion is off.
const _grow = Duration(milliseconds: 500);

/// The download readings as a filled line, growing to each new point.
class SpeedLine extends StatelessWidget {
  const SpeedLine(this.points, {super.key});

  /// (fraction of the test, bytes per second).
  final List<(double, int)> points;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final off = TrawlMotion.levelOf(context) == MotionLevel.off;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: points.isEmpty ? 0 : points.last.$1),
          duration: off ? Duration.zero : _grow,
          builder: (_, to, _) => CustomPaint(
            size: const Size(double.infinity, TrawlSpace.xxxl * 2),
            painter: _Painter(points, to, cs.primary, cs.primaryContainer, cs.outlineVariant),
          ),
        ),
      ),
    );
  }
}

class _Painter extends CustomPainter {
  _Painter(this.points, this.to, this.stroke, this.fill, this.base);
  final List<(double, int)> points;
  final double to;
  final Color stroke, fill, base;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), Paint()..color = base);
    if (points.length < 2) return;
    final top = points.fold(1, (m, p) => math.max(m, p.$2)) * 1.15;
    // The first reading arrives a little in; the line starts at the edge, as on the board.
    final at = [
      for (final (x, y) in [(0.0, points.first.$2), ...points]) Offset(x * size.width, size.height * (1 - y / top)),
    ];
    final line = Path()..moveTo(at.first.dx, at.first.dy);
    for (final p in at.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    canvas.clipRect(Rect.fromLTRB(0, 0, to * size.width, size.height));
    canvas.drawPath(
      Path.from(line)
        ..lineTo(at.last.dx, size.height)
        ..lineTo(at.first.dx, size.height)
        ..close(),
      Paint()..color = fill,
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Painter old) => old.to != to || old.points != points || old.stroke != stroke || old.fill != fill;
}
