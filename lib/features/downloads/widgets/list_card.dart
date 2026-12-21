import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// One row's slice of a grouped card, so a lazy list still looks like one 20 dp card:
/// the first slice has the rounded top, the last the rounded bottom, and a 1 dp divider
/// sits between slices.
class ListCardSlice extends StatelessWidget {
  const ListCardSlice({super.key, required this.first, required this.last, required this.child});
  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainer,
      shape: _SliceBorder(first: first, last: last, color: cs.outlineVariant),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!first) Divider(height: 1, thickness: 1, color: cs.outlineVariant),
          child,
        ],
      ),
    );
  }
}

class _SliceBorder extends ShapeBorder {
  const _SliceBorder({required this.first, required this.last, required this.color});
  final bool first;
  final bool last;
  final Color color;

  static const double _r = TrawlShape.largeIncreased;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()
    ..addRRect(RRect.fromRectAndCorners(
      rect,
      topLeft: first ? const Radius.circular(_r) : Radius.zero,
      topRight: first ? const Radius.circular(_r) : Radius.zero,
      bottomLeft: last ? const Radius.circular(_r) : Radius.zero,
      bottomRight: last ? const Radius.circular(_r) : Radius.zero,
    ));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color;
    const r = _r - 0.5;
    final l = rect.left + 0.5, rt = rect.right - 0.5;
    final t = first ? rect.top + 0.5 : rect.top;
    final b = last ? rect.bottom - 0.5 : rect.bottom;
    const arc = Radius.circular(r);
    final path = Path()..moveTo(l, last ? b - r : b);
    path.lineTo(l, first ? t + r : t);
    if (first) {
      path.arcToPoint(Offset(l + r, t), radius: arc);
      path.lineTo(rt - r, t);
      path.arcToPoint(Offset(rt, t + r), radius: arc);
    } else {
      path.moveTo(rt, t);
    }
    path.lineTo(rt, last ? b - r : b);
    if (last) {
      path.arcToPoint(Offset(rt - r, b), radius: arc);
      path.lineTo(l + r, b);
      path.arcToPoint(Offset(l, b - r), radius: arc);
    }
    canvas.drawPath(path, paint);
  }

  @override
  ShapeBorder scale(double t) => this;
}
