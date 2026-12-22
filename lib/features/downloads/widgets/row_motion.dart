import 'package:flutter/material.dart';

import '../../../core/motion/motion.dart';
import '../../../core/theme/app_theme.dart';

/// How long a finished row shows its check before it leaves (HANDOFF section 9).
const finishHold = Duration(milliseconds: 600);

/// False for a page that is not in front: what changes there just shows its new state.
bool rowOnScreen(BuildContext context) => TickerMode.valuesOf(context).enabled;

/// Cross-fades to [child] when [tag] changes. A rebuild with the same tag (a progress
/// update) only swaps the child, and no controller exists until the first change.
class RowSwap extends StatefulWidget {
  const RowSwap({super.key, required this.tag, required this.duration, this.grow = false, required this.child});

  final Object tag;

  /// For the change to [tag]; null changes at once.
  final Duration? duration;

  /// The new child also grows in (the check on a finished row).
  final bool grow;
  final Widget child;

  @override
  State<RowSwap> createState() => _RowSwapState();
}

class _RowSwapState extends State<RowSwap> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  Widget? _old;
  Object? _oldTag;

  @override
  void didUpdateWidget(RowSwap old) {
    super.didUpdateWidget(old);
    if (old.tag == widget.tag) return;
    final d = widget.duration;
    if (d == null || !rowOnScreen(context)) {
      _c?.value = 1;
      _old = null;
      return;
    }
    _old = old.child;
    _oldTag = old.tag;
    _c ??= AnimationController(vsync: this)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed && _old != null) setState(() => _old = null);
      });
    _c!
      ..duration = d
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final old = _old;
    final moving = old != null;
    // The fade is over early, so a spring's long tail never leaves the new child pale.
    final fade = moving
        ? _c!.drive(CurveTween(
            curve: Interval(0, (TrawlMotion.fxFast.inMilliseconds / _c!.duration!.inMilliseconds).clamp(0.0, 1.0)),
          ))
        : kAlwaysCompleteAnimation;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (moving)
          Positioned(
            key: ValueKey(_oldTag),
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: ExcludeSemantics(child: FadeTransition(opacity: ReverseAnimation(fade), child: old)),
            ),
          ),
        KeyedSubtree(
          key: ValueKey(widget.tag),
          child: FadeTransition(
            opacity: fade,
            child: ScaleTransition(
              scale: moving && widget.grow
                  ? _c!.drive(Tween(begin: 0.6, end: 1.0).chain(CurveTween(curve: TrawlMotion.defaultCurve)))
                  : kAlwaysCompleteAnimation,
              child: widget.child,
            ),
          ),
        ),
      ],
    );
  }
}

/// The bar's place. It opens and closes with height and fade when the bar comes or goes;
/// a row that never gains or loses its bar holds no controller.
class BarSlot extends StatefulWidget {
  const BarSlot({super.key, this.child});

  /// Null when the state has no bar.
  final Widget? child;

  @override
  State<BarSlot> createState() => _BarSlotState();
}

class _BarSlotState extends State<BarSlot> {
  /// What is drawn while closing.
  Widget? _last;

  /// Null until the bar first comes or goes.
  bool? _open;

  @override
  void didUpdateWidget(BarSlot old) {
    super.didUpdateWidget(old);
    if ((old.child == null) == (widget.child == null)) return;
    if (!rowOnScreen(context)) {
      _open = null;
      return;
    }
    _last = old.child;
    if (_open == null) {
      // ExpandCollapse animates only changes, so it starts as the row was and flips a frame later.
      _open = old.child != null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _open = widget.child != null);
      });
    } else {
      _open = widget.child != null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = _open;
    if (open == null) return widget.child ?? const SizedBox.shrink();
    return ExpandCollapse(expanded: open, child: widget.child ?? _last ?? const SizedBox.shrink());
  }
}
