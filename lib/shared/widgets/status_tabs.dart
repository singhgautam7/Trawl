import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart';

/// One tab of [StatusTabs]: a name and how many downloads it holds.
class StatusTab {
  const StatusTab(this.label, this.count);
  final String label;
  final int count;
}

/// The Downloads tabs: All, Downloading, Queued, Downloaded, Failed, each with
/// its count. The selected tab is a 12 dp squircle in primary, the others are
/// pills. Scrolls sideways, so large text never overflows.
class StatusTabs extends StatelessWidget {
  const StatusTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
  });

  final List<StatusTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;
  final EdgeInsets padding;

  /// Visible height of a tab; the touch target around it is 48.
  static const double tabHeight = 40;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        spacing: TrawlSpace.sm,
        children: [
          for (var i = 0; i < tabs.length; i++)
            _Tab(
              tab: tabs[i],
              selected: i == selected,
              onTap: () => onSelected(i),
            ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.tab, required this.selected, required this.onTap});

  final StatusTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.labelLarge!;
    final fg = selected ? cs.onPrimary : cs.onSurface;
    final level = TrawlMotion.levelOf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '${tab.label}, ${tab.count}',
      onTap: onTap,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
        child: Center(
          child: Pressable(
            kind: PressKind.chip,
            child: AnimatedContainer(
              duration: level == MotionLevel.off
                  ? Duration.zero
                  : TrawlMotion.fxFast,
              curve: TrawlMotion.curveEffects,
              constraints: const BoxConstraints(minHeight: StatusTabs.tabHeight),
              decoration: BoxDecoration(
                color: selected ? cs.primary : cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(
                    selected ? TrawlShape.medium : TrawlShape.full),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(
                      selected ? TrawlShape.medium : TrawlShape.full),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: TrawlSpace.md + 2,
                        vertical: TrawlSpace.sm),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        Text(tab.label, style: text.copyWith(color: fg)),
                        Text('${tab.count}',
                            style: text.copyWith(
                                color: fg, fontWeight: FontWeight.w500)),
                      ],
                    ),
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
