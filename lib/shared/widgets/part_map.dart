import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart';

/// Tone of a part or piece that is partly done (`--k-viz-3`).
Color _activeTone(BuildContext context) => context.trawlChart.ramp[2];

/// One cell per connection, filled by its own progress (board I1). A finished
/// part is solid primary with a check, an active one is filled in the viz tone
/// with its percent underneath.
///
/// Draws in once when first shown: 30 ms apart, 200 ms each (Subtle: all fade
/// in together over 150 ms, Off: final state). A part that finishes changes
/// tone over 200 ms.
class PartMap extends StatefulWidget {
  const PartMap({super.key, required this.parts, this.columns = 8});

  /// Progress of each part, 0 to 1.
  final List<double> parts;
  final int columns;

  /// Height of a cell's bar.
  static const double cellHeight = 44;

  @override
  State<PartMap> createState() => _PartMapState();
}

class _PartMapState extends State<PartMap> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(vsync: this);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    switch (TrawlMotion.levelOf(context)) {
      case MotionLevel.expressive:
        final n = widget.parts.length;
        _in.duration = TrawlMotion.staggerStep * (n - 1) + TrawlMotion.fxDefault;
        _in.forward();
      case MotionLevel.subtle:
        _in.duration = TrawlMotion.fxFast;
        _in.forward();
      case MotionLevel.off:
        _in.value = 1;
    }
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  /// 0 to 1 for cell [i] while drawing in.
  double _reveal(int i, MotionLevel level) {
    if (level != MotionLevel.expressive) return _in.value;
    final total = _in.duration!.inMilliseconds;
    final start = TrawlMotion.staggerStep.inMilliseconds * i;
    final end = start + TrawlMotion.fxDefault.inMilliseconds;
    return Curves.easeOut.transform(
        ((_in.value * total - start) / (end - start)).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final parts = widget.parts;
    final done = parts.where((p) => p >= 1).length;
    final level = TrawlMotion.levelOf(context);
    final cols = widget.columns;
    final rows = (parts.length / cols).ceil();
    return Semantics(
      label: '${parts.length} parts, $done finished',
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _in,
            builder: (context, _) => Column(
              spacing: TrawlSpace.md,
              children: [
                for (var r = 0; r < rows; r++)
                  Row(
                    spacing: _gap,
                    children: [
                      for (var c = 0; c < cols; c++)
                        Expanded(
                          child: r * cols + c < parts.length
                              ? _Cell(
                                  value: parts[r * cols + c],
                                  reveal: _reveal(r * cols + c, level),
                                  fade: level == MotionLevel.subtle,
                                  startEdge: c == 0,
                                  endEdge: c == cols - 1 ||
                                      r * cols + c == parts.length - 1,
                                )
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const double _gap = 3;
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.value,
    required this.reveal,
    required this.fade,
    required this.startEdge,
    required this.endEdge,
  });

  final double value;
  final double reveal;
  final bool fade;
  final bool startEdge;
  final bool endEdge;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final done = value >= 1;
    final tone = done ? cs.primary : _activeTone(context);
    const corner = Radius.circular(TrawlShape.medium);
    const small = Radius.circular(TrawlShape.extraSmall);
    final radius = BorderRadius.horizontal(
      left: startEdge ? corner : small,
      right: endEdge ? corner : small,
    );
    final shown = value.clamp(0.0, 1.0) * (fade ? 1 : reveal);
    return Opacity(
      opacity: fade ? reveal : 1,
      child: Column(
        spacing: 6,
        children: [
          ClipRRect(
            borderRadius: radius,
            child: SizedBox(
              height: PartMap.cellHeight,
              width: double.infinity,
              child: ColoredBox(
                color: cs.surfaceContainerHighest,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: shown,
                    heightFactor: 1,
                    child: TweenAnimationBuilder<Color?>(
                      tween: ColorTween(end: tone),
                      duration: TrawlMotion.of(context, TrawlMotion.fxDefault),
                      builder: (context, c, _) => ColoredBox(color: c!),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 16,
            child: done
                ? Icon(Icons.check_rounded, size: 16, color: cs.primary)
                : Text(
                    '${(value * 100).floor()}',
                    style: Theme.of(context).textTheme.labelSmall!.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w500),
                  ),
          ),
        ],
      ),
    );
  }
}

/// State of one block of a [PiecesMap].
enum PieceState { done, active, pending }

/// The same idea for stream pieces and torrent pieces (boards I6, I11): one
/// small block per group of pieces. Done is primary, in progress is the viz
/// tone, not started is the track.
class PiecesMap extends StatelessWidget {
  const PiecesMap({
    super.key,
    required this.pieces,
    required this.semanticLabel,
    this.columns = 24,
  });

  final List<PieceState> pieces;

  /// For example "20 of 48 shown pieces done".
  final String semanticLabel;
  final int columns;

  static const double cellHeight = 14;
  static const double _gap = 3;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final active = _activeTone(context);
    final level = TrawlMotion.levelOf(context);
    final duration = level == MotionLevel.off ? Duration.zero : TrawlMotion.fxDefault;
    Color tone(PieceState s) => switch (s) {
          PieceState.done => cs.primary,
          PieceState.active => active,
          PieceState.pending => cs.surfaceContainerHighest,
        };
    final rows = (pieces.length / columns).ceil();
    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Column(
            spacing: _gap,
            children: [
              for (var r = 0; r < rows; r++)
                Row(
                  spacing: _gap,
                  children: [
                    for (var c = 0; c < columns; c++)
                      Expanded(
                        child: r * columns + c < pieces.length
                            ? AnimatedContainer(
                                duration: duration,
                                height: cellHeight,
                                decoration: BoxDecoration(
                                  color: tone(pieces[r * columns + c]),
                                  borderRadius: const BorderRadius.all(
                                      Radius.circular(3)),
                                ),
                              )
                            : const SizedBox(height: cellHeight),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
