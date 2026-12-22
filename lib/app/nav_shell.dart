import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/motion/motion.dart';
import '../core/settings/settings_store.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/breakpoints.dart';
import '../shared/widgets/trawl_nav_bar.dart';

/// A tap on a nav destination. Another tab: switch to it. The active tab:
/// scroll its list back to the top and stop there, nothing is popped.
void onTabSelected(StatefulNavigationShell shell, int i) {
  if (i != shell.currentIndex) {
    shell.goBranch(i);
    return;
  }
  scrollTabToTop(shell.route.branches[i].navigatorKey.currentContext);
}

/// Scrolls the first vertical scroll view of the topmost route under [nav]
/// to its start. Runs only on the tap. A no-op at the top.
void scrollTabToTop(BuildContext? nav) {
  if (nav == null) return;
  // Each route wraps its page in a PrimaryScrollController; the last one
  // found is the route on top.
  Element? route;
  void findRoute(Element e) {
    if (e.widget is PrimaryScrollController) {
      route = e;
      return;
    }
    e.visitChildren(findRoute);
  }

  nav.visitChildElements(findRoute);
  ScrollPosition? pos;
  void findScrollable(Element e) {
    if (pos != null) return;
    if (e is StatefulElement && e.state is ScrollableState) {
      final ScrollableState s = e.state as ScrollableState;
      if (axisDirectionToAxis(s.axisDirection) == Axis.vertical) {
        pos = s.position;
        return;
      }
    }
    e.visitChildren(findScrollable);
  }

  route?.visitChildren(findScrollable);
  final ScrollPosition? p = pos;
  if (p == null || p.pixels <= p.minScrollExtent) return;
  // Never jump: a jump lays out every row on the way in one frame. Longer
  // trips get more frames, on an even-speed curve.
  final double screens = (p.pixels - p.minScrollExtent) / p.viewportDimension;
  final int ms = (250 + screens * 40).clamp(250, 800).round();
  p.animateTo(
    p.minScrollExtent,
    duration: Duration(milliseconds: ms),
    curve: Curves.easeInOutSine,
  );
}

/// The branches as pages side by side, switched as a tab pager
/// does: a tap slides the whole page over in 300 ms, ease in and out (a far
/// tab slides in from next door), a sideways drag follows the finger, and a
/// new tap mid-slide carries on from where the pages are. The same at Subtle
/// (a slide has no overshoot and costs less than a fade); Off switches at once.
///
/// Not a `PageView`: that lays out a third page in the frame of a far jump and
/// cannot build or paint a page ahead of its visit. Here every built tab
/// keeps its layout, a slide moves finished layers, and a tab being warmed
/// ([WarmTab]) is painted for two frames at an opacity nobody can see.
class BranchStack extends StatefulWidget {
  const BranchStack({required this.index, required this.onSelect, required this.children, super.key});

  final int index;
  final ValueChanged<int> onSelect;
  final List<Widget> children;

  /// The branch being painted ahead of its first visit, if any.
  static final ValueNotifier<int?> warming = ValueNotifier<int?>(null);

  @override
  State<BranchStack> createState() => _BranchStackState();
}

class _BranchStackState extends State<BranchStack> with SingleTickerProviderStateMixin {
  /// One step of 8-bit alpha: painted, and not visible.
  static const double _unseen = 1 / 255;

  /// Where the view is on the strip, in pages.
  late final AnimationController _cam = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());

  /// Pages on the strip now, and where. At rest only the active one.
  late Map<int, int> _strip = <int, int>{widget.index: widget.index};

  bool _dragging = false;

  @override
  void didUpdateWidget(BranchStack old) {
    super.didUpdateWidget(old);
    if (widget.index == old.index) return;
    if (TrawlMotion.levelOf(context) == MotionLevel.off) {
      _rest();
      return;
    }
    _strip.putIfAbsent(widget.index, () {
      final int at = _strip[old.index]! + (widget.index > old.index ? 1 : -1);
      // Whatever was mid-slide there gives up its place.
      _strip.removeWhere((int _, int p) => p == at);
      return at;
    });
    // After this frame: a first visit builds the page in it, and the slide
    // must not spend its start on that.
    WidgetsBinding.instance.endOfFrame.then((_) {
      if (mounted && !_dragging) _settle(duration: TrawlMotion.tabSlide, curve: Curves.easeInOut);
    });
  }

  /// Slides to the active page and then leaves only it on the strip.
  void _settle({Duration? duration, Curve curve = Curves.easeOut}) {
    final double to = _strip[widget.index]!.toDouble();
    if (duration != null) {
      _cam.animateTo(to, duration: duration, curve: curve).whenComplete(_trim);
    } else {
      _cam.springTo(to, TrawlMotion.springStandard).whenComplete(_trim);
    }
  }

  void _trim() {
    if (!mounted || _dragging || _cam.isAnimating) return;
    setState(_rest);
  }

  void _rest() {
    _strip = <int, int>{widget.index: widget.index};
    _cam.value = widget.index.toDouble();
  }

  // ---- The finger. Vertical drags and the rows that scroll sideways win
  // ---- the arena before this does.

  void _dragStart(DragStartDetails d) {
    if (TrawlMotion.levelOf(context) == MotionLevel.off) return;
    _cam.stop();
    final int at = _strip[widget.index]!;
    setState(() {
      _dragging = true;
      if (widget.index > 0) _place(widget.index - 1, at - 1);
      if (widget.index < widget.children.length - 1) _place(widget.index + 1, at + 1);
    });
  }

  void _place(int page, int at) {
    _strip
      ..remove(page)
      ..removeWhere((int _, int p) => p == at)
      ..[page] = at;
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (!_dragging) return;
    final int at = _strip[widget.index]!;
    final double lo = at - (widget.index > 0 ? 1.0 : 0.0);
    final double hi = at + (widget.index < widget.children.length - 1 ? 1.0 : 0.0);
    _cam.value = (_cam.value - d.primaryDelta! / context.size!.width).clamp(lo, hi);
  }

  void _dragEnd(DragEndDetails d) {
    final double v = d.primaryVelocity ?? 0;
    final int step = !_dragging
        ? (v.abs() < 240 ? 0 : (v < 0 ? 1 : -1))
        : v.abs() >= 240
        ? (v < 0 ? 1 : -1)
        : (_cam.value - _strip[widget.index]!).round().clamp(-1, 1);
    _dragging = false;
    final int next = widget.index + step;
    if (step != 0 && next >= 0 && next < widget.children.length) {
      widget.onSelect(next); // didUpdateWidget slides the rest of the way
    } else {
      _settle();
    }
  }

  @override
  void dispose() {
    _cam.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onHorizontalDragStart: _dragStart,
    onHorizontalDragUpdate: _dragUpdate,
    onHorizontalDragEnd: _dragEnd,
    onHorizontalDragCancel: () {
      if (!_dragging) return;
      _dragging = false;
      _settle();
    },
    child: ValueListenableBuilder<int?>(
      valueListenable: BranchStack.warming,
      builder: (BuildContext context, int? warm, Widget? _) => Stack(
        fit: StackFit.expand,
        children: <Widget>[for (int i = 0; i < widget.children.length; i++) _page(i, warm)],
      ),
    ),
  );

  Widget _page(int i, int? warm) {
    final bool active = i == widget.index;
    final int? at = _strip[i];
    return Offstage(
      offstage: at == null && i != warm,
      child: IgnorePointer(
        ignoring: !active,
        child: ExcludeSemantics(
          excluding: !active,
          child: ExcludeFocus(
            excluding: !active,
            child: AnimatedBuilder(
              animation: _cam,
              builder: (BuildContext _, Widget? child) =>
                  FractionalTranslation(translation: Offset(at == null ? 0 : at - _cam.value, 0), child: child),
              child: Opacity(
                opacity: at == null ? _unseen : 1,
                child: RepaintBoundary(
                  // A branch not visited yet is empty: its page still has a ground.
                  // Material, not a plain colour: pages have no Scaffold and ink needs one.
                  child: Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: TickerMode(enabled: active, child: widget.children[i]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Builds, lays out and paints a tab while the app idles on another one, so
/// its first visit is a repaint (a cold tab can take 100 ms to its first frame). The router preloads the
/// branch; its [child] waits here until it is visited, or until [delay] after
/// start-up with no animation or scroll under way. Once built it stays.
class WarmTab extends StatefulWidget {
  const WarmTab({required this.branch, required this.delay, required this.child, super.key});

  /// Index of the branch.
  final int branch;
  final Duration delay;
  final Widget child;

  @override
  State<WarmTab> createState() => _WarmTabState();
}

class _WarmTabState extends State<WarmTab> {
  bool _built = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, _tryWarm);
  }

  Future<void> _tryWarm() async {
    if (!mounted || _built) return;
    if (TrawlHaptics.scrolling || SchedulerBinding.instance.transientCallbackCount > 0) {
      _timer = Timer(const Duration(milliseconds: 200), _tryWarm);
      return;
    }
    setState(() => _built = true);
    await WidgetsBinding.instance.endOfFrame;
    BranchStack.warming.value = widget.branch;
    await WidgetsBinding.instance.endOfFrame;
    if (BranchStack.warming.value == widget.branch) BranchStack.warming.value = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (TickerMode.valuesOf(context).enabled) _built = true;
    return _built ? widget.child : const SizedBox.expand();
  }
}

/// The search on Home is open, so Back closes it and does not leave the app.
final homeSearchingProvider = StateProvider<bool>((ref) => false);

/// True while a full-screen surface wants the pill gone (the selection
/// header, a full-screen viewer). The pill leaves downward on `navHide`.
final navHiddenProvider = StateProvider<bool>((ref) => false);

/// Hosts the destinations ([BranchStack]) and the floating nav: the pill with
/// the round Add button beside it, or a side rail from 840 dp.
///
/// The pill translates down 72 and fades out while the keyboard is open, a
/// selection is active ([navHiddenProvider]) or the page scrolls down past
/// 24 dp; any scroll up brings it back.
class NavShell extends ConsumerStatefulWidget {
  const NavShell({
    super.key,
    required this.child,
    required this.index,
    required this.onSelect,
    required this.onAdd,
    required this.onBrowser,
    required this.closeIn,
  });

  /// Asks what is open inside a tab (a search, a selection) to close, through its [PopScope].
  /// The router gives Back to the root navigator only, so a tab never hears it by itself.
  final Future<bool> Function(int tab) closeIn;

  /// The second round button of `ui.fabLayout`.
  final VoidCallback onBrowser;

  final Widget child;
  final int index;
  final ValueChanged<int> onSelect;

  /// The round Add button, or the rail's Add.
  final VoidCallback onAdd;

  @override
  ConsumerState<NavShell> createState() => _NavShellState();
}

class _NavShellState extends ConsumerState<NavShell> {
  double _lastOffset = 0;
  bool _scrollHidden = false;

  static const double _hideAfter = 24;
  static const double _minDelta = 2;

  /// Row height of the pill and the Add button.
  static const double _pillHeight = 56;
  static const double _gap = 10;

  /// Breathing room above the pill, where content fades under it.
  static const double _scrim = 32;

  /// Travel of the hide, down.
  static const double _hideShift = 72;

  @override
  void didUpdateWidget(NavShell old) {
    super.didUpdateWidget(old);
    if (widget.index != old.index) {
      _lastOffset = 0;
      _scrollHidden = false;
      // After the frame: closing changes providers.
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.closeIn(old.index));
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n is! ScrollUpdateNotification) {
      return false;
    }
    final offset = n.metrics.pixels;
    final delta = offset - _lastOffset;
    if (delta.abs() < _minDelta) return false;
    _lastOffset = offset;
    if (delta > 0 && offset > _hideAfter) {
      if (!_scrollHidden) setState(() => _scrollHidden = true);
    } else if (delta < 0 && _scrollHidden) {
      setState(() => _scrollHidden = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wide = MediaQuery.widthOf(context) >= TrawlBreakpoints.smallTablet;
    final lastTab = widget.index == trawlNavItems.length - 1;
    final layout = ref.watch(settingProvider('ui.fabLayout'));
    final two = layout == 'both' || layout == 'swapped';
    final add = TrawlNavFab(onTap: widget.onAdd);
    final browser = TrawlNavFab(onTap: widget.onBrowser, icon: Icons.language_rounded, semanticLabel: 'Browser');
    final fabs = !two ? [add] : (layout == 'both' ? [add, browser] : [browser, add]);
    final body = PopScope(
      canPop: widget.index == 0 && !ref.watch(homeSearchingProvider),
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final tab = widget.index;
        if (!await widget.closeIn(tab) && tab != 0) widget.onSelect(0);
      },
      child: widget.child,
    );
    if (wide) {
      return ColoredBox(
        color: cs.surface,
        child: Row(
          children: [
            TrawlNavRail(
              currentIndex: widget.index,
              onTabTapped: widget.onSelect,
              onAddTapped: widget.onAdd,
              showAdd: !lastTab,
              onBrowserTapped: two ? widget.onBrowser : null,
            ),
            Expanded(child: body),
          ],
        ),
      );
    }
    final hide = _scrollHidden ||
        ref.watch(navHiddenProvider) ||
        MediaQuery.viewInsetsOf(context).bottom > 0;
    final inset = MediaQuery.paddingOf(context).bottom;
    final bottom = inset > TrawlSpace.screenMargin + 2 ? inset : 22.0;
    return ColoredBox(
      color: cs.surface,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            Positioned.fill(child: body),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: hide ? 1.0 : 0.0),
                  duration: TrawlMotion.of(context, TrawlMotion.navHide),
                  curve: TrawlMotion.decelerate,
                  builder: (context, t, child) => Opacity(
                    opacity: 1 - t,
                    child: Transform.translate(
                      offset:
                          Offset(0, TrawlMotion.reduced(context) ? 0 : _hideShift * t),
                      child: IgnorePointer(ignoring: t > 0.5, child: child),
                    ),
                  ),
                  child: SizedBox(
                    height: bottom + _pillHeight + _scrim,
                    child: Stack(
                      children: [
                        // Content fades out under the pill: paint only, no blur.
                        Positioned.fill(
                          child: IgnorePointer(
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
                        Positioned(
                          left: TrawlSpace.lg,
                          right: TrawlSpace.lg,
                          bottom: bottom,
                          child: LayoutBuilder(
                            builder: (context, c) {
                              // The label goes first when it does not fit;
                              // after that the row scales down.
                              final labels = TrawlNavPill.widthFor(context,
                                          withLabel: true,
                                          selected: widget.index) +
                                      (_pillHeight + _gap) * fabs.length <=
                                  c.maxWidth * 1.06;
                              return Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: _gap,
                                    children: [
                                      TrawlNavPill(
                                        index: widget.index,
                                        onSelect: widget.onSelect,
                                        showLabels: labels,
                                      ),
                                      ...fabs,
                                    ],
                                  ),
                                ),
                              );
                            },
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
    );
  }
}
