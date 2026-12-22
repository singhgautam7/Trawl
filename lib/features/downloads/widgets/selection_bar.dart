import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/channel/api.g.dart' hide FileKind;
import '../../../core/motion/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../details/refresh_sheet.dart';
import '../downloads_commands.dart';
import '../downloads_state.dart';
import '../selection_actions.dart';
import 'download_sheets.dart';
import 'row_text.dart';

/// Whether [action] leaves selection mode. A toggle keeps it.
bool endsSelection(DlAction action) =>
    !const {DlAction.pause, DlAction.resume, DlAction.schedule, DlAction.unschedule}.contains(action);

IconData actionIcon(DlAction action, String label) => switch (action) {
  DlAction.pause => Icons.pause_rounded,
  DlAction.resume => label == 'Retry' ? Icons.refresh_rounded : Icons.play_arrow_rounded,
  DlAction.toTop => Icons.vertical_align_top_rounded,
  DlAction.schedule => Icons.schedule_rounded,
  DlAction.unschedule => Icons.event_busy_rounded,
  DlAction.open => Icons.file_open_rounded,
  DlAction.share => Icons.share_rounded,
  DlAction.stopSharing => Icons.stop_rounded,
  DlAction.redownload => Icons.replay_rounded,
  DlAction.copyLinks => Icons.content_copy_rounded,
  DlAction.shareLinks => Icons.ios_share_rounded,
  DlAction.move => Icons.drive_file_move_rounded,
  DlAction.speedLimit => Icons.speed_rounded,
  DlAction.recheck => Icons.rule_rounded,
  DlAction.reannounce => Icons.campaign_rounded,
  DlAction.refreshLink => Icons.link_rounded,
  DlAction.rename => Icons.drive_file_rename_outline_rounded,
  DlAction.edit => Icons.edit_rounded,
  DlAction.details => Icons.info_outline_rounded,
};

/// Does [action] to [ids], which are some of [rows]. The row menu and selection mode share it.
/// False when the person was asked first and said no.
Future<bool> runAction(BuildContext context, DlAction action, List<int> ids, List<DlRow> rows) async {
  final cmd = DownloadCommands(context);
  final its = [for (final r in rows) if (ids.contains(r.id)) r];
  switch (action) {
    case DlAction.pause:
      await cmd.pause(ids);
    case DlAction.resume:
      await cmd.start(ids);
    case DlAction.toTop:
      await cmd.toTop(ids);
    case DlAction.schedule:
      await cmd.setScheduled(ids, true);
    case DlAction.unschedule:
      await cmd.setScheduled(ids, false);
    case DlAction.open:
      await cmd.open(ids.first);
    case DlAction.share:
      await cmd.share(ids);
    case DlAction.stopSharing:
      for (final id in ids) {
        await cmd.stopSharing(id);
      }
    case DlAction.redownload:
      if (!await confirmRedownload(context, its)) return false;
      for (final id in ids) {
        await cmd.redownload(id);
      }
    case DlAction.copyLinks:
      final what = its.every(isTorrent) ? 'Magnet link' : 'Link';
      await cmd.copyLinks(ids, said: ids.length == 1 ? '$what copied' : '${what}s copied');
    case DlAction.shareLinks:
      await cmd.shareLinks(ids);
    case DlAction.move:
      await showMoveSheet(context, ids);
    case DlAction.speedLimit:
      await showLimitSheet(context, its);
    case DlAction.recheck:
      for (final id in ids) {
        await cmd.recheck(id);
      }
    case DlAction.reannounce:
      for (final id in ids) {
        await cmd.reannounce(id);
      }
    case DlAction.refreshLink:
      showRefreshSheet(context, ids.first);
    case DlAction.rename:
      await showRenameSheet(context, its.first);
    case DlAction.edit:
      await showEditSheet(context, ids.first);
    case DlAction.details:
      await context.push(Routes.details(ids.first));
  }
  return true;
}

/// The floating bar of selection mode (board D9), where the nav pill was:
/// only what fits the selected downloads.
class SelectionBar extends ConsumerStatefulWidget {
  const SelectionBar({super.key, required this.onAction});

  final void Function(DlAction action, List<int> ids) onAction;

  @override
  ConsumerState<SelectionBar> createState() => _SelectionBarState();
}

class _SelectionBarState extends ConsumerState<SelectionBar> {
  /// What the bar last showed, kept while it slides away.
  Widget _last = const SizedBox.shrink();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rows = ref.watch(selectedRowsProvider);
    final can = selectionActions(rows);
    final shown = ref.watch(selectingProvider) && can.isNotEmpty;
    if (shown) {
      _last = Padding(
        padding: EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, math.max(TrawlSpace.xl, MediaQuery.paddingOf(context).bottom)),
        child: Material(
          color: cs.surfaceContainer,
          shape: StadiumBorder(side: BorderSide(color: cs.outlineVariant)),
          child: Padding(
            padding: const EdgeInsets.all(TrawlSpace.sm),
            child: Row(
              children: [
                for (final a in splitActions(can.keys).$1)
                  _item(context, a, actionLabel(a, can[a]!, rows, short: true), () => widget.onAction(a, can[a]!)),
              ],
            ),
          ),
        ),
      );
    }
    final off = TrawlMotion.levelOf(context) == MotionLevel.off;
    return IgnorePointer(
      ignoring: !shown,
      child: ExcludeSemantics(
        excluding: !shown,
        child: AnimatedSlide(
          offset: shown ? Offset.zero : const Offset(0, 1.2),
          duration: off ? Duration.zero : TrawlMotion.sheet,
          curve: TrawlMotion.curveEffects,
          child: _last,
        ),
      ),
    );
  }

  Widget _item(BuildContext context, DlAction a, String label, VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: TrawlShape.largeR,
          child: SizedBox(
            height: 56,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 2,
              children: [
                Icon(actionIcon(a, label), size: 24, color: cs.onSurface),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, style: Theme.of(context).textTheme.labelSmall!.copyWith(color: cs.onSurface), maxLines: 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
