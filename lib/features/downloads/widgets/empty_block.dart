import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// The empty and "no match" blocks of Downloads and Home: a 72 dp tile, one bold line,
/// an optional line of help, and buttons under them.
class EmptyBlock extends StatelessWidget {
  const EmptyBlock({super.key, required this.icon, required this.title, this.description, this.actions = const []});

  final IconData icon;
  final String title;
  final String? description;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: TrawlSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: TrawlSpace.md,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(TrawlShape.extraLarge - 4)),
              child: ExcludeSemantics(child: Icon(icon, size: 32, color: cs.onSecondaryContainer)),
            ),
            Column(
              spacing: TrawlSpace.xs,
              children: [
                Text(title, textAlign: TextAlign.center, style: text.titleMedium),
                if (description != null)
                  Text(description!, textAlign: TextAlign.center, style: text.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
            if (actions.isNotEmpty) Column(mainAxisSize: MainAxisSize.min, spacing: TrawlSpace.sm, children: actions),
          ],
        ),
      ),
    );
  }
}
