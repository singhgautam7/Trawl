import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../downloads_commands.dart';
import '../downloads_state.dart';
import 'download_sheets.dart';

/// The floating bar of selection mode (board D9): Resume, Pause, To top, Schedule, Remove.
class SelectionBar extends ConsumerWidget {
  const SelectionBar({super.key, required this.onDone});

  /// Leaves selection mode.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final ids = ref.watch(selectedIdsProvider);
    final none = ids.isEmpty;
    List<int> now() => ref.read(selectedIdsProvider).toList();
    Widget item(IconData icon, String label, VoidCallback? onTap, {Color? color}) => Expanded(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(TrawlShape.large),
          child: SizedBox(
            height: 56,
            child: Opacity(
              opacity: onTap == null ? 0.38 : 1,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 2,
                children: [
                  Icon(icon, size: 24, color: color ?? cs.onSurface),
                  Text(label, style: Theme.of(context).textTheme.labelSmall!.copyWith(color: color ?? cs.onSurface), maxLines: 1),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, math.max(TrawlSpace.xl, MediaQuery.paddingOf(context).bottom)),
      child: Material(
        color: cs.surfaceContainer,
        shape: StadiumBorder(side: BorderSide(color: cs.outlineVariant)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.sm, vertical: TrawlSpace.sm),
          child: Row(
            children: [
              item(Icons.play_arrow_rounded, 'Resume', none ? null : () => DownloadCommands(context).start(now())),
              item(Icons.pause_rounded, 'Pause', none ? null : () => DownloadCommands(context).pause(now())),
              item(Icons.vertical_align_top_rounded, 'To top', none ? null : () => DownloadCommands(context).toTop(now())),
              item(Icons.schedule_rounded, 'Schedule', none ? null : () => DownloadCommands(context).setScheduled(now(), true)),
              item(Icons.delete_outline_rounded, 'Remove', none ? null : () => confirmRemove(context, now(), done: onDone), color: cs.error),
            ],
          ),
        ),
      ),
    );
  }
}
