import 'package:trawl/core/utils/locale_font.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'trawl_bottom_sheet.dart';
import 'settings_widgets.dart' show SquircleIcon;
import 'trawl_ink_well.dart';

class SettingsChoice<T> {
  final T value;
  final String label;
  final String? subtitle;
  final IconData icon;

  /// Drawn in place of [icon], such as a logo in its own colours.
  final Widget? glyph;
  const SettingsChoice({
    required this.value,
    required this.label,
    required this.icon,
    this.subtitle,
    this.glyph,
  });
}

/// Bottom sheet for picking a single value from a short list.
/// Used by Theme, Bottom Navigation, Number Format, Horizontal Swipe.
class SettingsChoiceSheet<T> extends StatelessWidget {
  final String title;
  final String? subtitle; // uppercase eyebrow under the title
  final List<SettingsChoice<T>> choices;
  final T selectedValue;
  final ValueChanged<T> onSelected;

  const SettingsChoiceSheet({
    super.key,
    required this.title,
    this.subtitle,
    required this.choices,
    required this.selectedValue,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return TrawlBottomSheet(
      title: title,
      subtitle: subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: choices.map((c) {
          final cs = Theme.of(context).colorScheme;
          final isSel = c.value == selectedValue;
          return Padding(
            padding: const EdgeInsets.only(bottom: TrawlSpace.xs),
            child: TrawlInkWell(
              material: true,
              borderRadius: BorderRadius.circular(TrawlShape.largeIncreased),
              onTap: () {
                onSelected(c.value);
                Navigator.of(context).pop();
              },
              child: Ink(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isSel
                      ? cs.primary.withValues(alpha: 0.08)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(
                    TrawlShape.largeIncreased,
                  ),
                  border: Border.all(
                    color: isSel
                        ? cs.primary.withValues(alpha: 0.25)
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  children: [
                    if (c.glyph case final g?)
                      // Light in both themes: logos are drawn for a light ground.
                      Container(
                        width: 34,
                        height: 34,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: cs.brightness == Brightness.dark ? cs.inverseSurface : cs.surfaceContainerLowest,
                          borderRadius: TrawlShape.mediumR,
                        ),
                        child: FittedBox(child: g),
                      )
                    else
                      SquircleIcon(
                        icon: c.icon,
                        color: isSel ? cs.primary : cs.onSurfaceVariant,
                        size: 18,
                        padding: 8,
                      ),
                    const SizedBox(width: TrawlSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.label,
                            style: localeFont(
                              fontSize: 14,
                              fontWeight: isSel
                                  ? FontWeight.w600
                                  : FontWeight.w600,
                              color: isSel ? cs.primary : cs.onSurface,
                            ),
                          ),
                          if (c.subtitle case final s?) ...[
                            const SizedBox(height: 2),
                            Text(
                              s,
                              style: localeFont(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (isSel)
                      Icon(
                        Icons.check_circle_rounded,
                        color: cs.primary,
                        size: 22,
                      )
                    else
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.5),
                            width: 2,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
