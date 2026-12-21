import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart';
import 'trawl_app_bar.dart';
import 'trawl_ink_well.dart';

/// Selectable card (radio + title + one line). Selected = secondaryContainer
/// with a 2dp primary border.
class TrawlSelectCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  const TrawlSelectCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final fg = selected ? cs.onSecondaryContainer : cs.onSurface;
    return Pressable(
      kind: PressKind.card,
      child: Material(
      color: selected ? cs.secondaryContainer : cs.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: TrawlShape.largeR,
        side: BorderSide(
            color: selected ? cs.primary : cs.outlineVariant,
            width: selected ? 2 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: TrawlInkWell(
        onTap: () {
          if (!selected) TrawlHaptics.tick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: tt.titleSmall!.copyWith(color: fg)),
                    if (subtitle != null)
                      Text(subtitle!,
                          style: tt.bodySmall!.copyWith(
                              color: selected ? fg : cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }
}

/// Form screen with a pinned bottom action that never covers the form.
/// The action sits in the layout (not over the scroll area), so the scroll
/// viewport always ends where the button starts. The scaffold shrinks for the
/// keyboard, so a focused field scrolls to just above the button, and the
/// button rides on top of the keyboard. A short fade at the bottom of the
/// viewport keeps the floating look; it ignores taps.
class TrawlFormScaffold extends StatelessWidget {
  final TrawlAppBar? appBar;
  final Widget body;
  final Widget bottomAction;
  final EdgeInsets padding;
  final bool dismissKeyboardOnTap;

  const TrawlFormScaffold({
    super.key,
    this.appBar,
    required this.body,
    required this.bottomAction,
    this.padding = const EdgeInsets.fromLTRB(
      TrawlSpace.screenMargin,
      TrawlSpace.xs,
      TrawlSpace.screenMargin,
      0,
    ),
    this.dismissKeyboardOnTap = true,
  });

  static const double _fade = 24;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    final inset = MediaQuery.paddingOf(context).bottom;
    // The system inset only matters when the keyboard is closed.
    final bottom = keyboardUp ? TrawlSpace.sm : (inset > 22 ? inset : 22.0);

    Widget content = Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: padding + const EdgeInsets.only(bottom: _fade),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [TrawlHeaderPage.gap(), body],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _fade,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [cs.surface.withValues(alpha: 0), cs.surface],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            TrawlSpace.screenMargin,
            0,
            TrawlSpace.screenMargin,
            bottom,
          ),
          child: bottomAction,
        ),
      ],
    );
    if (dismissKeyboardOnTap) {
      // tap-exempt: dismiss
      content = GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.opaque,
        child: content,
      );
    }
    return Scaffold(
      backgroundColor: cs.surface,
      resizeToAvoidBottomInset: true,
      body: appBar == null
          ? content
          : TrawlHeaderPage(header: appBar!, body: content),
    );
  }
}
