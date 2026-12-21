import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import 'trawl_ink_well.dart';
import '../../core/theme/app_theme.dart';

/// One row of [showTrawlMenu], or a divider.
@immutable
class TrawlMenuEntry<T> {
  const TrawlMenuEntry({
    required this.value,
    required this.label,
    this.icon,
    this.subtitle,
    this.destructive = false,
    this.selected = false,
  })  : divider = false,
        header = false;

  const TrawlMenuEntry.divider()
      : value = null,
        label = '',
        icon = null,
        subtitle = null,
        destructive = false,
        selected = false,
        divider = true,
        header = false;

  /// Non-tappable caps label that names the group of rows below it.
  const TrawlMenuEntry.header(this.label)
      : value = null,
        icon = null,
        subtitle = null,
        destructive = false,
        selected = false,
        divider = false,
        header = true;

  final T? value;
  final String label;
  final IconData? icon;
  final String? subtitle;
  final bool destructive;

  /// secondaryContainer row + trailing check.
  final bool selected;
  final bool divider;
  final bool header;
}

/// The anchored overflow menu (components/overflow-menu.md, board 2e):
/// surfaceContainer, radius 20, 1dp outlineVariant, no shadow, padding 8, min
/// width 200; rows min 48, radius 12, icon 20 + gap 12, labelLarge with an
/// optional bodySmall line.
///
/// Copied from PostPurush `core/widgets/app_menu.dart` (anchoring to the
/// control that raised it) and restyled to the spec.
Future<T?> showTrawlMenu<T>({
  required BuildContext context,
  required List<TrawlMenuEntry<T>> entries,
  double minWidth = 200,
}) {
  final cs = Theme.of(context).colorScheme;
  final button = context.findRenderObject()! as RenderBox;
  final overlay = Navigator.of(context, rootNavigator: true)
      .overlay!
      .context
      .findRenderObject()! as RenderBox;
  final topLeft = button.localToGlobal(Offset.zero, ancestor: overlay);
  final bottomRight =
      button.localToGlobal(button.size.bottomRight(Offset.zero), ancestor: overlay);

  // Opens below the anchor; when that would run off the bottom (a sheet's
  // action row), it opens above instead of sliding up over the anchor. The
  // height is estimated from the row metrics below.
  final menuHeight = 2 * TrawlSpace.sm + 2 +
      entries.fold<double>(
        0,
        (h, e) => h +
            (e.divider
                ? 17
                : e.header
                    ? 32
                    : e.subtitle != null
                        ? 60
                        : TrawlSpace.tapTarget),
      );
  final bottomLimit = overlay.size.height -
      MediaQuery.viewPaddingOf(context).bottom -
      TrawlSpace.sm;
  final above = bottomRight.dy + TrawlSpace.xs + menuHeight > bottomLimit &&
      topLeft.dy - TrawlSpace.xs - menuHeight > 0;
  final top = above
      ? topLeft.dy - TrawlSpace.xs - menuHeight
      : bottomRight.dy + TrawlSpace.xs;

  // Flutter's popup grows from the anchor corner on its own; we set the
  // spring (fast) and the exit (fx.instant fade). Subtle: springSubtle.
  final level = TrawlMotion.levelOf(context);
  final inC = TrawlMotion.spatialCurve(level, TrawlMotion.fastCurve);
  return showMenu<T>(
    context: context,
    popUpAnimationStyle: level == MotionLevel.off
        ? AnimationStyle(
            duration: TrawlMotion.fxInstant,
            reverseDuration: TrawlMotion.fxInstant)
        : AnimationStyle(
            curve: inC.clamped,
            duration: inC.settle,
            reverseDuration: TrawlMotion.fxInstant),
    useRootNavigator: true,
    position: RelativeRect.fromLTRB(
      topLeft.dx,
      top,
      overlay.size.width - bottomRight.dx,
      overlay.size.height - top,
    ),
    color: cs.surfaceContainer,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    menuPadding: const EdgeInsets.all(TrawlSpace.sm),
    shape: RoundedRectangleBorder(
      borderRadius: TrawlShape.cardR,
      side: BorderSide(color: cs.outlineVariant),
    ),
    constraints: BoxConstraints(minWidth: minWidth, maxWidth: 320),
    items: [
      for (final e in entries)
        if (e.divider)
          PopupMenuItem<T>(
            enabled: false,
            height: 17,
            padding: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: TrawlSpace.md, vertical: TrawlSpace.sm),
              child: Divider(color: cs.outlineVariant, height: 1),
            ),
          )
        else if (e.header)
          PopupMenuItem<T>(
            enabled: false,
            height: 32,
            padding: const EdgeInsets.fromLTRB(
                TrawlSpace.md, TrawlSpace.sm, TrawlSpace.md, TrawlSpace.xs),
            child: Text(
              e.label.toUpperCase(),
              style: Theme.of(context).textTheme.labelMedium!.copyWith(
                    letterSpacing: 0.8,
                    color: cs.onSurfaceVariant,
                  ),
            ),
          )
        else
          _MenuItem<T>(entry: e),
    ],
  );
}

/// A menu item with the shared tap response (pressed layer, 8 dp clip), in
/// place of PopupMenuItem's default ink. Pops the route with the value.
class _MenuItem<T> extends PopupMenuEntry<T> {
  const _MenuItem({super.key, required this.entry});

  final TrawlMenuEntry<T> entry;

  @override
  double get height => 0;

  @override
  bool represents(T? value) => entry.value == value;

  @override
  State<_MenuItem<T>> createState() => _MenuItemState<T>();
}

class _MenuItemState<T> extends State<_MenuItem<T>> {
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: true,
        child: TrawlInkWell(
          borderRadius: TrawlShape.mediumR,
          material: true,
          onTap: () => Navigator.pop<T>(context, widget.entry.value),
          child: _MenuRow<T>(entry: widget.entry),
        ),
      );
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({required this.entry});

  final TrawlMenuEntry<T> entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final fg = entry.destructive
        ? cs.error
        : (entry.selected ? cs.onSecondaryContainer : cs.onSurface);
    final iconColor = entry.destructive
        ? cs.error
        : (entry.selected ? cs.onSecondaryContainer : cs.onSurfaceVariant);
    return Container(
      constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
      padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.md),
      decoration: BoxDecoration(
        color: entry.selected ? cs.secondaryContainer : Colors.transparent,
        borderRadius: TrawlShape.mediumR,
      ),
      child: Row(
        children: [
          if (entry.icon != null) ...[
            Icon(entry.icon, size: 20, color: iconColor),
            const SizedBox(width: TrawlSpace.md),
          ],
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: TrawlSpace.sm),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.label,
                      style: theme.textTheme.labelLarge!.copyWith(color: fg)),
                  if (entry.subtitle != null)
                    Text(
                      entry.subtitle!,
                      style: theme.textTheme.bodySmall!
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
          if (entry.selected) ...[
            const SizedBox(width: TrawlSpace.md),
            Icon(Icons.check_rounded, size: 20, color: cs.onSecondaryContainer),
          ],
        ],
      ),
    );
  }
}
