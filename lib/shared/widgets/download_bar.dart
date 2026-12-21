import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart';
import 'trawl_progress.dart';

/// What the bar is saying. Colour and shape follow the state, never colour
/// alone: the row's text says the same in words.
enum DownloadBarMode {
  /// Bytes are moving: primary, wavy.
  down,

  /// Waiting, paused, queued: neutral, flat. Never red.
  wait,

  /// Trying again: warning.
  retry,

  /// Checking the link: a moving segment, no value.
  probe,

  /// Checking the file: merging tone.
  verify,

  /// Merging video and audio: merging tone, bytes written out of the total.
  merge,

  /// Sharing a finished torrent: completed tone.
  seed,

  /// Needs the person: error.
  fail,
}

/// The progress bar of a download (design board R1): 12 dp tall, 4 dp stroke,
/// round ends, a stop dot at the track end. Only [DownloadBarMode.down]
/// waves, and only while Motion is Expressive; the loop stops by itself when
/// the row is off screen (its ticker is muted with the tab).
///
/// [value] is 0 to 1 and eases on springStandard (jumps at Off). Null means
/// the total is unknown: the moving segment is drawn, never a made-up percent.
class DownloadBar extends StatefulWidget {
  const DownloadBar({
    super.key,
    required this.mode,
    this.value,
    this.semanticLabel = 'Progress',
  });

  final DownloadBarMode mode;
  final double? value;

  /// Spoken before the percent.
  final String semanticLabel;

  /// Height of the drawing. Rows keep this in every state so they don't jump.
  static const double height = 12;

  @override
  State<DownloadBar> createState() => _DownloadBarState();
}

class _DownloadBarState extends State<DownloadBar>
    with SingleTickerProviderStateMixin {
  static const _waveCycle = Duration(milliseconds: 1400);
  static const _sweepCycle = Duration(milliseconds: 1600);

  late final AnimationController _loop =
      AnimationController(vsync: this, duration: _waveCycle);

  bool get _indeterminate =>
      widget.mode == DownloadBarMode.probe || widget.value == null;

  /// Runs the loop only when something moves: the wave on a live download, or
  /// the sweep of an unknown total.
  void _sync(MotionLevel level) {
    final waves = widget.mode == DownloadBarMode.down &&
        !_indeterminate &&
        level == MotionLevel.expressive;
    final sweeps = _indeterminate && level != MotionLevel.off;
    final want = waves || sweeps;
    _loop.duration = sweeps ? _sweepCycle : _waveCycle;
    if (want && !_loop.isAnimating) {
      _loop.repeat();
    } else if (!want && _loop.isAnimating) {
      _loop.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(TrawlMotion.levelOf(context));
  }

  @override
  void didUpdateWidget(DownloadBar old) {
    super.didUpdateWidget(old);
    _sync(TrawlMotion.levelOf(context));
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  (Color, Color) _colors(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = context.trawl;
    final w = context.trawlWarning;
    final track = cs.surfaceContainerHighest;
    return switch (widget.mode) {
      DownloadBarMode.down => (cs.primary, cs.secondaryContainer),
      DownloadBarMode.wait || DownloadBarMode.probe => (cs.outline, track),
      DownloadBarMode.retry => (w.color, track),
      DownloadBarMode.verify || DownloadBarMode.merge => (t.merging, track),
      DownloadBarMode.seed => (t.completed, track),
      DownloadBarMode.fail => (cs.error, track),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (color, track) = _colors(context);
    final v = widget.value;
    final percent = v == null || _indeterminate ? null : (v * 100).round();
    final Widget bar = _indeterminate
        ? CustomPaint(
            painter: _SweepPainter(
              color: color,
              track: track,
              sweep: TrawlMotion.levelOf(context) == MotionLevel.off
                  ? null
                  : _loop,
            ),
          )
        : TrawlLinearProgress(
            value: v!,
            flat: widget.mode != DownloadBarMode.down ||
                TrawlMotion.levelOf(context) != MotionLevel.expressive,
            color: color,
            trackColor: track,
            wave: widget.mode == DownloadBarMode.down ? _loop : null,
          );
    return Semantics(
      label: widget.semanticLabel,
      value: percent == null ? null : '$percent percent',
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            height: DownloadBar.height,
            width: double.infinity,
            child: bar,
          ),
        ),
      ),
    );
  }
}

/// Track with one segment sliding across it. Still when [sweep] is null.
class _SweepPainter extends CustomPainter {
  _SweepPainter({required this.color, required this.track, this.sweep})
      : super(repaint: sweep);

  final Color color;
  final Color track;
  final Animation<double>? sweep;

  static const _stroke = 4.0;
  static const _share = 0.25;

  /// Sweep position that puts the still segment at 30% to 55%, as on the board.
  static const _stillAt = 0.44;

  @override
  void paint(Canvas canvas, Size size) {
    const half = _stroke / 2;
    final cy = size.height / 2;
    final p = Paint()
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(half, cy), Offset(size.width - half, cy), p..color = track);
    final len = size.width * _share;
    // Travels from fully off the left edge to fully off the right edge.
    final t = sweep?.value ?? _stillAt;
    final start = -len + t * (size.width + len);
    final a = start.clamp(half, size.width - half);
    final b = (start + len).clamp(half, size.width - half);
    if (b - a > 0.5) {
      canvas.drawLine(Offset(a, cy), Offset(b, cy), p..color = color);
    }
  }

  @override
  bool shouldRepaint(_SweepPainter o) =>
      o.color != color || o.track != track || o.sweep != sweep;
}
