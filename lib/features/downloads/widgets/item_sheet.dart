import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/channel/api.g.dart' hide FileKind;
import '../../../core/data/downloads.dart';
import '../../../core/format/format.dart';
import '../../../core/motion/motion.dart';
import '../../../core/settings/settings_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/file_type_tile.dart';
import '../../../shared/widgets/trawl_bottom_sheet.dart';
import '../../../shared/widgets/trawl_ink_well.dart';
import '../../../shared/widgets/trawl_list.dart';
import '../../details/refresh_sheet.dart';
import '../downloads_commands.dart';
import 'download_sheets.dart';
import 'row_text.dart';

/// The sheet a row's three dots open (boards D12 to D14).
Future<void> showItemSheet(BuildContext context, int id) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useRootNavigator: true, // over the nav pill
  useSafeArea: true,
  sheetAnimationStyle: trawlSheetStyle(context),
  builder: (_) => UncontrolledProviderScope(
    container: ProviderScope.containerOf(context, listen: false),
    child: _ItemSheet(id: id, pageContext: context),
  ),
);

class _Item {
  const _Item(this.icon, this.label, this.onTap, {this.hint, this.destructive = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? hint;
  final bool destructive;
}

class _ItemSheet extends ConsumerWidget {
  const _ItemSheet({required this.id, required this.pageContext});
  final int id;
  final BuildContext pageContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(rowProvider(id));
    if (r == null) return const SizedBox.shrink();
    final cmd = DownloadCommands(pageContext);
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final limit = ref.watch(detailsProvider(id)).valueOrNull?.speedLimit;

    // Close the sheet, then act on the page, so a snack bar or sheet opens over the list.
    VoidCallback act(void Function() f) => () {
      Navigator.of(context).pop();
      f();
    };

    final done = r.state == DlState.completed;
    final failed = r.state == DlState.failed || r.state == DlState.needsAction;
    final details = _Item(Icons.info_outline_rounded, 'Details', act(() => pageContext.push(Routes.details(id))));
    final refresh = _Item(Icons.link_rounded, 'Refresh link', act(() => _refresh(pageContext, r)));
    final copy = _Item(Icons.content_copy_rounded, 'Copy link', act(() => cmd.copyLink(id)));
    final browser = _Item(Icons.open_in_browser_rounded, 'Open in browser', act(() async {
      final url = await cmd.link(id);
      if (url != null && pageContext.mounted) pageContext.push(Routes.browser, extra: url);
    }));
    final rename = _Item(Icons.drive_file_rename_outline_rounded, 'Rename', act(() => showRenameSheet(pageContext, r)));
    final move = _Item(Icons.drive_file_move_rounded, 'Move', act(() => showMoveSheet(pageContext, r)));
    final redo = _Item(Icons.replay_rounded, 'Re-download', act(() => cmd.redownload(id)));
    final remove = _Item(Icons.delete_outline_rounded, 'Remove', act(() => confirmRemove(pageContext, [id])), destructive: true);

    // A torrent has a magnet link and no web page, checksum or link to refresh.
    final torrent = isTorrent(r);
    final magnet = _Item(Icons.content_copy_rounded, 'Copy magnet', act(() => cmd.copyLink(id, said: 'Magnet link copied')));
    final recheck = _Item(Icons.rule_rounded, 'Recheck', act(() => cmd.recheck(id)));
    final reannounce = _Item(Icons.campaign_rounded, 'Reannounce', act(() => cmd.reannounce(id)));

    final groups = <List<_Item>>[
      if (torrent) ...[
        [
          if (done) _Item(Icons.file_open_rounded, 'Open', act(() => cmd.open(id))),
          if (done) _Item(Icons.share_rounded, 'Share', act(() => cmd.share([id]))),
          ?switch (buttonFor(r)) {
            RowButton.pause => _Item(Icons.pause_rounded, 'Pause', act(() => cmd.pause([id]))),
            RowButton.resume => _Item(Icons.play_arrow_rounded, 'Resume', act(() => cmd.start([id]))),
            RowButton.startNow => _Item(Icons.play_arrow_rounded, 'Start now', act(() => cmd.start([id]))),
            RowButton.retryNow => _Item(Icons.refresh_rounded, 'Retry now', act(() => cmd.start([id]))),
            RowButton.stopSharing => _Item(Icons.stop_rounded, 'Stop sharing', act(() => cmd.stopSharing(id))),
            _ => null,
          },
          details,
        ],
        [magnet, recheck, reannounce, rename, move],
      ] else if (done) ...[
        [
          _Item(Icons.file_open_rounded, 'Open', act(() => cmd.open(id))),
          _Item(Icons.share_rounded, 'Share', act(() => cmd.share([id]))),
          details,
        ],
        [
          rename,
          move,
          _Item(Icons.verified_outlined, 'Verify checksum', act(() => cmd.verify(id))),
          refresh,
          redo,
          copy,
        ],
      ] else if (failed)
        [refresh, browser, redo, copy, details]
      else ...[
        [
          ?switch (buttonFor(r)) {
            RowButton.pause => _Item(Icons.pause_rounded, 'Pause', act(() => cmd.pause([id]))),
            RowButton.resume => _Item(Icons.play_arrow_rounded, 'Resume', act(() => cmd.start([id]))),
            RowButton.startNow => _Item(Icons.play_arrow_rounded, 'Start now', act(() => cmd.start([id]))),
            RowButton.retryNow => _Item(Icons.refresh_rounded, 'Retry now', act(() => cmd.start([id]))),
            _ => null,
          },
          _Item(
            Icons.speed_rounded,
            'Speed limit',
            act(() => showLimitSheet(pageContext, r)),
            hint: limit == null || limit <= 0 ? 'Off' : formatSpeed(limit, bits: bits),
          ),
          details,
        ],
        [refresh, copy, browser, rename, move],
      ],
      [remove],
    ];

    return TrawlBottomSheet(
      title: rowName(r),
      description: rowSummary(r, bits: bits),
      leadingIcon: FileTypeTile(kind: toneKind(r)),
      bodyPadding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, TrawlSpace.xs, TrawlSpace.screenMargin, TrawlSpace.xl),
      child: Column(
        spacing: TrawlSpace.lg,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final g in groups)
            if (g.isNotEmpty) TrawlGroup(children: [for (final i in g) _ItemRow(item: i)]),
        ],
      ),
    );
  }

  /// Expired links open the Fix sheet; other rows open details, where a link can be pasted.
  void _refresh(BuildContext c, DlRow r) => showRefreshSheet(c, r.id);
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});
  final _Item item;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final color = item.destructive ? cs.error : cs.onSurface;
    return TrawlInkWell.row(
      onTap: item.onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg),
          child: Row(
            spacing: TrawlSpace.lg,
            children: [
              Icon(item.icon, size: 24, color: color),
              Expanded(child: Text(item.label, style: text.titleMedium!.copyWith(color: color))),
              if (item.hint != null) Text(item.hint!, style: text.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}
