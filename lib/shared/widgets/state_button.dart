import 'package:flutter/material.dart';

import '../../core/motion/motion.dart';
import '../../core/theme/app_theme.dart';
import 'app_icon_button.dart';

/// The one button of a download row. One per state: Pause while it runs,
/// Resume when paused, Fix when it needs the person, Open when finished.
/// Everything else is in the item sheet.
enum StateButtonKind { pause, resume, fix, open, add }

class StateButton extends StatelessWidget {
  const StateButton({super.key, required this.kind, required this.onPressed, this.onTint = false});

  final StateButtonKind kind;
  final VoidCallback? onPressed;

  /// As in [AppIconButton].
  final bool onTint;

  /// Height of the Fix pill.
  static const double fixHeight = 32;

  String get label => switch (kind) {
        StateButtonKind.pause => 'Pause',
        StateButtonKind.resume => 'Resume',
        StateButtonKind.fix => 'Fix',
        StateButtonKind.open => 'Open',
        StateButtonKind.add => 'Add',
      };

  IconData get _icon => switch (kind) {
        StateButtonKind.pause => Icons.pause_rounded,
        StateButtonKind.resume => Icons.play_arrow_rounded,
        StateButtonKind.open => Icons.file_open_rounded,
        StateButtonKind.add => Icons.add_rounded,
        StateButtonKind.fix => Icons.build_rounded,
      };

  @override
  Widget build(BuildContext context) {
    if (kind != StateButtonKind.fix) {
      // 40 dp disc in a 48 dp target. The icon swaps on springFast and the
      // disc colour fades in 150 ms (Subtle and Off cross-fade or snap).
      return AppIconButton(
        icon: _icon,
        semanticLabel: label,
        kind: kind == StateButtonKind.resume
            ? AppIconButtonKind.tonal
            : AppIconButtonKind.standard,
        onPressed: onPressed,
        onTint: onTint,
        animateColor: true,
      );
    }
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: SizedBox(
        height: TrawlSpace.tapTarget,
        child: Center(
          child: Pressable(
            kind: PressKind.button,
            enabled: onPressed != null,
            restRadius: fixHeight / 2,
            builder: (context, radius, pressed) => Material(
              color: cs.secondaryContainer,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(radius)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: fixHeight),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: TrawlSpace.md),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.labelLarge!.copyWith(
                            color: cs.onSecondaryContainer),
                      ),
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
