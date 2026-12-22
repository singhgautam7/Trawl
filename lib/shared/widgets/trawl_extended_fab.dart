import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart';
import 'trawl_ink_well.dart';

/// Bottom offset shared with the main nav bar (`app_scaffold.dart`): the
/// system inset, but never less than 22.
double _navBottom(BuildContext context) {
  final inset = MediaQueryData.fromView(View.of(context)).viewPadding.bottom;
  return inset > 22 ? inset : 22.0;
}

/// Shared visibility for the extended FAB: scrolling content down hides it,
/// scrolling up (or reaching the top) shows it again, like the HeadShorts
/// reader. Driven by [TrawlFabScrollWatcher] above the navigator, so screens
/// need no wiring.
final ValueNotifier<bool> trawlFabVisible = ValueNotifier<bool>(true);

/// Listens to every vertical scroll in the app and updates [trawlFabVisible].
class TrawlFabScrollWatcher extends StatelessWidget {
  final Widget child;
  const TrawlFabScrollWatcher({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        // Driven by the real scroll delta (drag and fling), not the
        // UserScrollNotification direction, which flips to "forward" at
        // the end of many upward drags.
        if (n is ScrollUpdateNotification && n.metrics.axis == Axis.vertical) {
          final delta = n.scrollDelta ?? 0;
          if (n.metrics.extentBefore <= 0 || delta < -2) {
            trawlFabVisible.value = true;
          } else if (delta > 2) {
            trawlFabVisible.value = false;
          }
        }
        return false;
      },
      child: child,
    );
  }
}

/// The primary create action of a pushed list screen: an extended FAB at the
/// bottom centre with the main nav bar's metrics (56 high, stadium,
/// primaryContainer, the same bottom offset) and the same surface fade
/// behind it. It slides away while scrolling down and back on scrolling up.
///
/// Use as `Scaffold.floatingActionButton` with [trawlFabLocation]. Lists
/// should leave [TrawlExtendedFab.clearance] of bottom padding so the last
/// row can scroll clear of it.
class TrawlExtendedFab extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// Optional secondary create action: a 56 dp round secondaryContainer
  /// button to the left of the main one (e.g. Add group next to Add
  /// category). [secondaryLabel] is its tooltip and TalkBack label.
  final IconData? secondaryIcon;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  const TrawlExtendedFab({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.secondaryIcon,
    this.secondaryLabel,
    this.onSecondary,
  });

  /// Bottom padding a list needs so its last item clears the FAB.
  static const double clearance = 56 + 22 + 32;

  @override
  State<TrawlExtendedFab> createState() => _TrawlExtendedFabState();
}

class _TrawlExtendedFabState extends State<TrawlExtendedFab> {
  @override
  void initState() {
    super.initState();
    // A newly opened screen always starts with its FAB showing. After the
    // frame: this can mount in the middle of a build, and the bar listens.
    WidgetsBinding.instance.addPostFrameCallback((_) => trawlFabVisible.value = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bottom = _navBottom(context);
    final level = TrawlMotion.levelOf(context);
    // Hide on scroll: y 0 -> 88 dp on springStandard (springSubtle at Subtle);
    // Off only fades.
    final slide = TrawlMotion.spatialCurve(level, TrawlMotion.standardCurve);
    return SizedBox(
      width: MediaQuery.sizeOf(context).width,
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          // The nav bar's scrim: content fades out under the button. It
          // hides and shows with the button.
          Positioned(
            left: 0,
            right: 0,
            bottom: -bottom,
            height: bottom + 56 + 32,
            child: IgnorePointer(
              child: ValueListenableBuilder<bool>(
                valueListenable: trawlFabVisible,
                builder: (context, visible, child) => AnimatedOpacity(
                  opacity: visible ? 1 : 0,
                  duration: TrawlMotion.fxDefault,
                  child: child,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        cs.surface.withValues(alpha: 0),
                        cs.surface.withValues(alpha: 0.92),
                        cs.surface,
                      ],
                      stops: const [0.0, 0.55, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: trawlFabVisible,
            builder: (context, visible, child) => TweenAnimationBuilder<double>(
              tween: Tween(end: visible || level == MotionLevel.off ? 0.0 : 88.0),
              duration: level == MotionLevel.off ? Duration.zero : slide.settle,
              curve: slide,
              builder: (context, dy, child) =>
                  Transform.translate(offset: Offset(0, dy), child: child),
              child: AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: TrawlMotion.fxFast,
                child: IgnorePointer(ignoring: !visible, child: child),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.secondaryIcon != null) ...[
                  Tooltip(
                    message: widget.secondaryLabel ?? '',
                    triggerMode: TooltipTriggerMode.longPress,
                    child: Semantics(
                      button: true,
                      label: widget.secondaryLabel,
                      onTap: widget.onSecondary,
                      excludeSemantics: true,
                      child: Pressable(
                        kind: PressKind.fab,
                        restRadius: 28,
                        builder: (context, radius, _) => Material(
                          color: cs.secondaryContainer,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(radius)),
                          clipBehavior: Clip.antiAlias,
                          child: TrawlInkWell(
                            onTap: widget.onSecondary,
                            child: SizedBox(
                              width: 56,
                              height: 56,
                              child: Icon(widget.secondaryIcon,
                                  size: 24, color: cs.onSecondaryContainer),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Pressable(
              kind: PressKind.fab,
              restRadius: 28,
              builder: (context, radius, _) => Material(
                color: cs.primaryContainer,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(radius)),
                clipBehavior: Clip.antiAlias,
                child: TrawlInkWell(
                  onTap: widget.onPressed,
                  child: Container(
                    height: 56,
                    padding: const EdgeInsets.only(left: 20, right: 24),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(widget.icon, size: 24, color: cs.onPrimaryContainer),
                        const SizedBox(width: 10),
                        Text(
                          widget.label,
                          style: theme.textTheme.labelLarge!.copyWith(
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom centre, at the main nav bar's bottom offset.
const FloatingActionButtonLocation trawlFabLocation = _TrawlFabLocation();

class _TrawlFabLocation extends FloatingActionButtonLocation {
  const _TrawlFabLocation();

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry g) {
    final inset = g.minViewPadding.bottom;
    final bottom = inset > 22 ? inset : 22.0;
    final x = (g.scaffoldSize.width - g.floatingActionButtonSize.width) / 2;
    final y = g.contentBottom - g.floatingActionButtonSize.height - bottom;
    return Offset(x, y);
  }
}
