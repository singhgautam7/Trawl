import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart';
import 'app_icon_button.dart';

/// Content size changes inside a sheet (a field appears, a section expands)
/// ease on springStandard instead of jumping. Idle cost is nil: AnimatedSize
/// only runs when its child's size changes. Subtle: springSubtle; Off: snaps.
Widget sheetReflow(BuildContext context, Widget child) {
  final level = TrawlMotion.levelOf(context);
  final curve = TrawlMotion.spatialCurve(level, TrawlMotion.standardCurve).clamped;
  return AnimatedSize(
    alignment: Alignment.topCenter,
    clipBehavior: Clip.none,
    // Off snaps. Not Duration.zero: a zero-length AnimatedSize throws
    // "mutated in its own performLayout" on a size change, and dropping the
    // AnimatedSize at Off would lose the child's state when the level flips.
    duration: level == MotionLevel.off ? const Duration(milliseconds: 1) : curve.settle,
    curve: curve,
    child: child,
  );
}

/// The shell for every bottom sheet (components/bottom-sheets.md, board 2f).
///
/// surfaceContainerLow, top radius 28, a 32x4 handle in a 24 band; header
/// padding L20 R16 B12 with an optional 48 leading, a caps overline
/// ([subtitle]), the titleLarge [title], a bodyMedium [description] and the
/// close button; body padding 20 with a divider under the header once the body
/// scrolls; pinned [actions] padded 16 / 20 / 24.
///
/// Structure adapted from Mull `shared/widgets/app_bottom_sheet.dart`.
class TrawlBottomSheet extends StatefulWidget {
  /// Primary title (titleLarge). Null for a headerless sheet (with
  /// [showClose] false the header row is left out and the body starts under
  /// the handle, e.g. the trial sheet, whose headline is part of the body).
  final String? title;

  /// Optional caps overline above the title (e.g. "Expense", category name).
  final String? subtitle;

  /// Optional one-line bodyMedium under the title.
  final String? description;

  /// Optional leading widget in the header (48 tile).
  final Widget? leadingIcon;

  /// Body content placed inside the scrollable area.
  final Widget child;

  /// Optional widget pinned between the header and the scrolling body (e.g. a
  /// search field), inset 20 on both sides. It does not scroll, so the sheet's
  /// keyboard padding keeps it visible. Null leaves the layout unchanged.
  final Widget? pinned;

  /// Optional actions widget pinned at the bottom.
  final Widget? actions;

  /// Shows the header close button (default). Confirmation sheets whose
  /// actions include Cancel turn it off.
  final bool showClose;

  /// Small action in the header before the close button, e.g. an "i".
  final Widget? headerAction;

  /// Body padding, for bodies that run closer to the edge than 20.
  final EdgeInsetsGeometry bodyPadding;

  /// Controller for the body scroll, for sheets that scroll a section into
  /// view (e.g. after expanding it).
  final ScrollController? scrollController;

  /// Eases body size changes ([sheetReflow]). Turn off for a body that runs
  /// its own size animation and scrolls with it (a second, lagging size
  /// animation would clamp that scroll).
  final bool reflow;

  const TrawlBottomSheet({
    super.key,
    this.title,
    this.subtitle,
    this.description,
    this.leadingIcon,
    required this.child,
    this.pinned,
    this.actions,
    this.showClose = true,
    this.headerAction,
    this.bodyPadding = const EdgeInsets.fromLTRB(20, 4, 20, 16),
    this.scrollController,
    this.reflow = true,
  });

  @override
  State<TrawlBottomSheet> createState() => _TrawlBottomSheetState();
}

class _TrawlBottomSheetState extends State<TrawlBottomSheet> {
  final ValueNotifier<bool> _scrolled = ValueNotifier(false);
  // Body content continues under the pinned actions: show the fade.
  final ValueNotifier<bool> _more = ValueNotifier(false);

  @override
  void dispose() {
    _scrolled.dispose();
    _more.dispose();
    super.dispose();
  }

  void _track(int depth, ScrollMetrics m) {
    if (depth != 0 || m.axis != Axis.vertical) return;
    _scrolled.value = m.pixels > 0;
    _more.value = m.extentAfter > 0;
  }

  bool _onScroll(ScrollNotification n) {
    _track(n.depth, n.metrics);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: TrawlShape.sheetR,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 24,
              child: Center(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: TrawlShape.fullR,
                  ),
                ),
              ),
            ),
            if (widget.title != null || widget.showClose || widget.headerAction != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
              child: Row(
                children: [
                  if (widget.leadingIcon != null) ...[
                    widget.leadingIcon!,
                    const SizedBox(width: TrawlSpace.lg),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.subtitle != null)
                          Text(
                            widget.subtitle!.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium!.copyWith(
                              letterSpacing: 0.8,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        if (widget.title != null)
                        Text(
                          widget.title!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge!
                              .copyWith(color: cs.onSurface),
                        ),
                        if (widget.description != null)
                          Text(
                            widget.description!,
                            style: theme.textTheme.bodyMedium!
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  if (widget.headerAction != null) widget.headerAction!,
                  if (widget.showClose) ...[
                    const SizedBox(width: TrawlSpace.sm),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      semanticLabel: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ],
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: _scrolled,
              builder: (context, scrolled, _) => Divider(
                height: 1,
                thickness: 1,
                color: scrolled ? cs.outlineVariant : Colors.transparent,
              ),
            ),
            if (widget.pinned != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: widget.pinned!,
              ),
            Flexible(
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (n) {
                  _track(n.depth, n.metrics);
                  return false;
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: Stack(
                    children: [
                      SingleChildScrollView(
                        controller: widget.scrollController,
                        padding: widget.bodyPadding,
                        child: widget.reflow ? sheetReflow(context, widget.child) : widget.child,
                      ),
                      // Same 24 fade as TrawlFormScaffold's pinned Save, only
                      // while content runs on under the actions.
                      if (widget.actions != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 24,
                          child: IgnorePointer(
                            child: ValueListenableBuilder<bool>(
                              valueListenable: _more,
                              builder: (context, more, _) => AnimatedOpacity(
                                opacity: more ? 1 : 0,
                                duration: TrawlMotion.of(context, TrawlMotion.fast),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        cs.surfaceContainerLow.withValues(alpha: 0),
                                        cs.surfaceContainerLow,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (widget.actions != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: sheetReflow(context, widget.actions!),
              ),
          ],
        ),
      ),
    );
  }
}
