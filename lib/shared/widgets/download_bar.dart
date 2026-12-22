import 'dart:ui' show lerpDouble;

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

  /// Just finished: the bar closes toward the tile.
  done,
}

/// The progress bar of a download (design board R1): 12 dp tall, 4 dp stroke,
/// round ends, a stop dot at the track end. Only [DownloadBarMode.down]
/// waves, and only while Motion is Expressive; the loop stops by itself when
/// the row is off screen (its ticker is muted with the tab).
///
/// A change of [mode] is animated by the bar itself (HANDOFF section 9): the
/// wave settles flat or rises, and the colour changes. Both only repaint.
///
/// [value] is 0 to 1 and eases on springStandard (jumps at Off). Null means
/// the total is unknown, and no percent is made up: the moving segment while
/// work is under way (see [_DownloadBarState._indeterminate]), else an empty track.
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

/// What the bar looks like, apart from how far it is.
class _Look {
  const _Look(this.color, this.track, this.amplitude, [this.closed = 0]);
  final Color color;
  final Color track;
  final double amplitude;

  /// 1: the bar has closed into nothing.
  final double closed;

  static _Look lerp(_Look a, _Look b, double t) => _Look(
        Color.lerp(a.color, b.color, t)!,
        Color.lerp(a.track, b.track, t)!,
        lerpDouble(a.amplitude, b.amplitude, t)!,
        lerpDouble(a.closed, b.closed, t)!,
      );

  @override
  bool operator ==(Object other) =>
      other is _Look &&
      other.color == color &&
      other.track == track &&
      other.amplitude == amplitude &&
      other.closed == closed;

  @override
  int get hashCode => Object.hash(color, track, amplitude, closed);
}

class _DownloadBarState extends State<DownloadBar>
    with TickerProviderStateMixin {
  static const _waveCycle = Duration(milliseconds: 1400);
  static const _sweepCycle = Duration(milliseconds: 1600);

  late final AnimationController _loop =
      AnimationController(vsync: this, duration: _waveCycle);

  /// Runs only while the look changes; a bar that never changes has none.
  AnimationController? _change;
  _Look? _from;
  Curve _curve = TrawlMotion.curveEffects;

  /// The value shown while a merge changes colour, before it restarts at 0.
  double? _held;
  int _restarts = 0;

  static bool _unknown(DownloadBar bar) =>
      bar.mode == DownloadBarMode.probe ||
      (bar.value == null && bar.mode != DownloadBarMode.done);

  /// The moving segment is for work that is under way. A row that waits, is paused or
  /// failed with no size keeps a still, empty track.
  bool get _indeterminate => switch (widget.mode) {
        DownloadBarMode.probe => true,
        DownloadBarMode.down || DownloadBarMode.verify || DownloadBarMode.merge => widget.value == null,
        _ => false,
      };

  double get _t => _change == null ? 1 : _curve.transform(_change!.value);

  bool get _changing => _change?.isAnimating ?? false;

  /// What [bar] looks like once it has settled.
  _Look _look(DownloadBar bar) {
    final cs = Theme.of(context).colorScheme;
    final t = context.trawl;
    final track = cs.surfaceContainerHighest;
    final (color, trackColor) = switch (bar.mode) {
      DownloadBarMode.down => (cs.primary, cs.secondaryContainer),
      DownloadBarMode.wait || DownloadBarMode.probe => (cs.outline, track),
      DownloadBarMode.retry => (context.trawlWarning.color, track),
      DownloadBarMode.verify || DownloadBarMode.merge => (t.merging, track),
      DownloadBarMode.seed => (t.completed, track),
      DownloadBarMode.fail => (cs.error, track),
      DownloadBarMode.done => (t.completed, track.withValues(alpha: 0)),
    };
    final waves = bar.mode == DownloadBarMode.down &&
        !_unknown(bar) &&
        TrawlMotion.levelOf(context) == MotionLevel.expressive;
    return _Look(color, trackColor, waves ? waveAmplitude : 0,
        bar.mode == DownloadBarMode.done ? 1 : 0);
  }

  /// Runs the loop only when something moves: the wave on a live download (or
  /// one that is settling), or the sweep of an unknown total.
  void _sync() {
    final level = TrawlMotion.levelOf(context);
    final waves = !_indeterminate &&
        (_look(widget).amplitude > 0 ||
            (_changing && _from!.amplitude > 0));
    final sweeps = _indeterminate && level != MotionLevel.off;
    final want = waves || sweeps;
    final cycle = sweeps ? _sweepCycle : _waveCycle;
    if (_loop.duration != cycle) {
      _loop.duration = cycle;
      _loop.stop();
    }
    if (want && !_loop.isAnimating) {
      _loop.repeat();
    } else if (!want && _loop.isAnimating) {
      _loop.stop();
    }
  }

  /// How long the change into [mode] takes; null changes at once.
  Duration? _changeTime(MotionLevel level) => switch ((level, widget.mode)) {
        (MotionLevel.expressive, DownloadBarMode.done) =>
          TrawlMotion.defaultCurve.settle,
        (_, DownloadBarMode.done) => null,
        (MotionLevel.expressive, _) => TrawlMotion.fxDefault,
        (MotionLevel.subtle, DownloadBarMode.fail || DownloadBarMode.merge) =>
          TrawlMotion.fxDefault,
        (MotionLevel.subtle, _) => TrawlMotion.fxFast,
        (MotionLevel.off, DownloadBarMode.wait || DownloadBarMode.down) =>
          TrawlMotion.fxInstant,
        (MotionLevel.off, _) => null,
      };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(DownloadBar old) {
    super.didUpdateWidget(old);
    if (old.mode != widget.mode) _startChange(old);
    _sync();
  }

  /// [old] is what was on screen. A page that isn't in front just shows the new state.
  void _startChange(DownloadBar old) {
    final level = TrawlMotion.levelOf(context);
    final time = _changeTime(level);
    final merges = widget.mode == DownloadBarMode.merge &&
        level != MotionLevel.off &&
        old.value != null;
    if (time == null || !TickerMode.valuesOf(context).enabled) {
      _change?.value = 1;
      _held = null;
      return;
    }
    // Where it is now, also part way through an earlier change.
    _from = _changing ? _Look.lerp(_from!, _look(old), _t) : _look(old);
    _held = merges ? old.value : null;
    _curve = widget.mode == DownloadBarMode.done
        ? TrawlMotion.defaultCurve.clamped
        : TrawlMotion.curveEffects;
    _change ??= AnimationController(vsync: this)
      ..addStatusListener((s) {
        if (s != AnimationStatus.completed) return;
        setState(() {
          if (_held != null) _restarts++;
          _held = null;
        });
        _sync();
      });
    _change!
      ..duration = time
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _loop.dispose();
    _change?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final level = TrawlMotion.levelOf(context);
    final to = _look(widget);
    final done = widget.mode == DownloadBarMode.done;
    final v = _held ?? (done ? widget.value ?? 1 : widget.value);
    final percent = v == null || v.isNaN || _indeterminate || done ? null : (v * 100).round();
    final Widget bar;
    if (_indeterminate) {
      bar = CustomPaint(
        painter: _SweepPainter(
          color: to.color,
          track: to.track,
          sweep: level == MotionLevel.off ? null : _loop,
        ),
      );
    } else {
      final curve =
          TrawlMotion.spatialCurve(level, TrawlMotion.standardCurve);
      bar = TweenAnimationBuilder<double>(
        key: ValueKey(_restarts),
        // Only a restart builds anew with a begin; else the first value just shows.
        tween: Tween(
          begin: _restarts > 0 ? 0 : null,
          end: v == null || v.isNaN ? 0.0 : v.clamp(0.0, 1.0),
        ),
        duration: level == MotionLevel.off ? Duration.zero : curve.settle,
        curve: curve.clamped,
        builder: (context, value, _) => CustomPaint(
          painter: _BarPainter(
            value: value,
            from: _from,
            to: to,
            change: _change,
            curve: _curve,
            loop: _loop,
          ),
        ),
      );
    }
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

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.value,
    required this.from,
    required this.to,
    required this.change,
    required this.curve,
    required this.loop,
  }) : super(repaint: Listenable.merge([loop, change]));

  final double value;
  final _Look? from;
  final _Look to;
  final Animation<double>? change;
  final Curve curve;
  final Animation<double> loop;

  static const _stroke = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final c = change;
    final look = c == null || from == null || c.value >= 1
        ? to
        : _Look.lerp(from!, to, curve.transform(c.value));
    paintLinearProgress(
      canvas,
      size,
      value: value * (1 - look.closed),
      stroke: _stroke,
      indicator: look.color,
      track: look.track,
      amplitude: look.amplitude,
      phase: loop.value,
    );
  }

  @override
  bool shouldRepaint(_BarPainter o) =>
      o.value != value || o.to != to || o.from != from || o.change != change;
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
