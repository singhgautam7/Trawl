import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
import '../downloads_commands.dart';
import '../selection_actions.dart';
import 'download_sheets.dart';
import 'row_text.dart';
import 'selection_bar.dart';
import '../../browser/open_browser.dart';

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

    // The same rules as selection mode, asked for one row.
    final can = selectionActions([r]);
    _Item? of(DlAction a, {String? hint}) {
      final ids = can[a];
      if (ids == null) return null;
      final label = actionLabel(a, ids, [r]);
      return _Item(actionIcon(a, label), label, act(() => runAction(pageContext, a, ids, [r])), hint: hint);
    }

    final done = r.state == DlState.completed;
    final torrent = isTorrent(r);
    final groups = <List<_Item?>>[
      [
        of(DlAction.open),
        if (done) _Item(Icons.folder_open_rounded, 'Open folder', act(() => cmd.openFolder(id))),
        of(DlAction.share),
        of(DlAction.pause),
        of(DlAction.resume),
        of(DlAction.stopSharing),
        of(DlAction.details),
      ],
      [
        of(DlAction.toTop),
        of(DlAction.schedule),
        of(DlAction.unschedule),
        of(DlAction.speedLimit, hint: limit == null || limit <= 0 ? 'Off' : formatSpeed(limit, bits: bits)),
        of(DlAction.move),
        of(DlAction.rename),
        of(DlAction.edit),
        if (done && !torrent) _Item(Icons.verified_outlined, 'Verify checksum', act(() => cmd.verify(id))),
        of(DlAction.refreshLink),
        if (!done && !torrent)
          _Item(Icons.open_in_browser_rounded, 'Open in browser', act(() async {
            final url = await cmd.link(id);
            if (url != null && pageContext.mounted) openBrowser(GoRouter.of(pageContext), input: url);
          })),
        of(DlAction.redownload),
        of(DlAction.copyLinks),
        of(DlAction.shareLinks),
        of(DlAction.recheck),
        of(DlAction.reannounce),
        // Until the file list is here there is no torrent file to save.
        if (torrent && !(r.torrent?.gettingInfo ?? false))
          _Item(Icons.save_alt_rounded, 'Save torrent file', act(() => cmd.saveTorrentFile(id))),
      ],
      [_Item(Icons.delete_outline_rounded, 'Remove', act(() => confirmRemove(pageContext, [id])), destructive: true)],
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
            if (g.nonNulls.isNotEmpty) TrawlGroup(children: [for (final i in g.nonNulls) _ItemRow(item: i)]),
        ],
      ),
    );
  }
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
