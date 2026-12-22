// Files, Peers, Trackers and Info of one torrent (boards I8 to I11), and its menu.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/data/torrents.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/locale_font.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/part_map.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_ink_well.dart';
import '../../shared/widgets/trawl_chips.dart';
import '../add/kit.dart';
import '../details/details_actions.dart';
import '../details/details_widgets.dart';
import 'file_tree.dart';
import 'torrent_sheets.dart';

enum TorrentTab { files, peers, trackers, info }

const _priorities = [(2, 'First'), (1, 'Normal'), (0, 'Don\u2019t download')];

/// Sends a command, shows why it failed, and reads the details again.
Future<bool> _run(BuildContext context, WidgetRef ref, int id, Future<CommandResult> command) async {
  final r = await command;
  if (!context.mounted) return r.ok;
  ref.read(torrentDetailsProvider(id).notifier).refresh();
  return reportResult(context, r);
}

/// The menu of a torrent's details page: what fits a torrent, and nothing that doesn't.
List<TrawlOverflowItem> torrentOverflow(
  BuildContext context,
  WidgetRef ref,
  DlRow row, {
  required VoidCallback move,
  required VoidCallback remove,
}) {
  final api = ref.read(torrentsApiProvider);
  final id = row.id;
  Future<void> run(Future<CommandResult> Function() f, [String? done]) async {
    final r = await f();
    if (context.mounted && reportResult(context, r) && done != null) showTrawlSnackBar(context, done);
  }

  Future<void> withDetails(Future<void> Function(TorrentDetails) f) async {
    final d = await api.details(id);
    if (d != null && context.mounted) await f(d);
  }

  Future<void> copy(String Function(TorrentDetails) what, String said) => withDetails((d) async {
    await copyText(what(d));
    if (context.mounted) showTrawlSnackBar(context, said);
  });

  return [
    TrawlOverflowItem(icon: Icons.rule_rounded, label: 'Recheck', onTap: () => run(() => api.recheck(id))),
    TrawlOverflowItem(icon: Icons.campaign_rounded, label: 'Reannounce', onTap: () => run(() => api.reannounce(id))),
    TrawlOverflowItem(
      icon: Icons.tune_rounded,
      label: 'Seeding limits',
      onTap: () => withDetails((d) => showTorrentLimits(context, id, d.limits)),
    ),
    TrawlOverflowItem(icon: Icons.link_rounded, label: 'Copy magnet', onTap: () => copy((d) => d.magnet, 'Magnet link copied')),
    TrawlOverflowItem(icon: Icons.tag_rounded, label: 'Copy hash', onTap: () => copy((d) => d.infoHash, 'Hash copied')),
    TrawlOverflowItem(
      icon: Icons.save_alt_rounded,
      label: 'Save torrent file',
      onTap: () => run(() => api.saveTorrentFile(id), 'Torrent file saved'),
    ),
    if (row.torrent?.sharing ?? false)
      TrawlOverflowItem(icon: Icons.stop_rounded, label: 'Stop sharing', onTap: () => run(() => api.stopSharing(id))),
    TrawlOverflowItem(icon: Icons.drive_file_move_rounded, label: 'Move or rename', onTap: move),
    TrawlOverflowItem(icon: Icons.delete_rounded, label: 'Remove', onTap: remove, isDestructive: true, dividerBefore: true),
  ];
}

/// "12 peers, 31 seeds" and "Up 120 KB/s" under the big numbers. Follows progress.
class SwarmLine extends ConsumerWidget {
  const SwarmLine({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(progressProvider(id).select((p) => p?.torrent)) ?? ref.watch(rowProvider(id))?.torrent;
    if (live == null) return const SizedBox.shrink();
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: TrawlSpace.lg,
      children: [
        Text('${countWord(live.peers, 'peer')}, ${countWord(live.seeds, 'seed')}', style: style),
        Text('Up ${formatSpeed(live.upSpeed, bits: bits)}', style: style),
      ],
    );
  }
}

/// The tabs under the state card, as slivers so a long file list stays lazy.
class TorrentTabs extends ConsumerStatefulWidget {
  const TorrentTabs({super.key, required this.id});
  final int id;

  @override
  ConsumerState<TorrentTabs> createState() => _TorrentTabsState();
}

class _TorrentTabsState extends ConsumerState<TorrentTabs> {
  var _tab = TorrentTab.files;
  List<TorrentFile>? _files;
  var _nodes = <FileNode>[];

  int get id => widget.id;

  @override
  Widget build(BuildContext context) {
    final details = ref.watch(torrentDetailsProvider(id));
    final d = details.valueOrNull;
    final cs = Theme.of(context).colorScheme;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: TrawlSpace.lg),
            // Chips wrap with large text, so all four stay on screen.
            child: Wrap(
              spacing: TrawlSpace.sm,
              runSpacing: TrawlSpace.sm,
              children: [
                for (final (tab, label) in const [
                  (TorrentTab.files, 'Files'),
                  (TorrentTab.peers, 'Peers'),
                  (TorrentTab.trackers, 'Trackers'),
                  (TorrentTab.info, 'Info'),
                ])
                  TrawlChip(label: label, selected: _tab == tab, showCheck: false, onTap: () => setState(() => _tab = tab)),
              ],
            ),
          ),
        ),
        if (d == null)
          _words(details.isLoading ? 'Loading' : (details.hasError ? 'Couldn\u2019t read this torrent.' : 'Nothing to show yet.'))
        else
          ...switch (_tab) {
            TorrentTab.files => _filesTab(context, d),
            TorrentTab.peers => _peersTab(context, d),
            TorrentTab.trackers => _trackersTab(context, d),
            TorrentTab.info => _infoTab(context, d, cs),
          },
      ],
    );
  }

  Widget _words(String text, {Widget? action}) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.all(TrawlSpace.lg),
      child: Column(
        spacing: TrawlSpace.lg,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          ?action,
        ],
      ),
    ),
  );

  /// A card of rows built as they scroll into view.
  Widget _card(int count, Widget Function(int) row) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedSliver(
      decoration: cardDecoration(cs),
      sliver: SliverList.separated(
        itemCount: count,
        itemBuilder: (_, i) => row(i),
        separatorBuilder: (_, _) => Divider(height: 1, color: cs.outlineVariant),
      ),
    );
  }

  List<Widget> _filesTab(BuildContext context, TorrentDetails d) {
    if (d.files.isEmpty) return [_words(d.live.gettingInfo ? 'Getting torrent info' : 'No files.')];
    // The tree is built again only when a fresh read brings other files.
    if (!identical(_files, d.files)) {
      _files = d.files;
      _nodes = withoutRoot(fileNodes(d.files));
    }
    final byIndex = {for (final f in d.files) f.index: f};
    final wanted = {for (final f in d.files) if (f.priority > 0) f.index};
    Future<void> set(List<int> indexes, int priority) =>
        _run(context, ref, id, ref.read(torrentsApiProvider).setPriority(id, indexes, priority));
    return [
      _card(_nodes.length, (i) {
        final n = _nodes[i];
        var done = 0, on = 0;
        for (final k in n.indexes) {
          done += byIndex[k]!.doneBytes;
          if (wanted.contains(k)) on++;
        }
        final f = n.file;
        final detail = f == null
            ? '${countWord(n.indexes.length, 'file')}, ${formatBytes(n.size)}'
            : f.priority == 0
                ? 'Not downloading'
                : '${f.priority == 2 ? 'First \u00b7 ' : ''}${done >= n.size ? '${formatBytes(n.size)}, done' : formatPair(done, n.size)}';
        return FileRow(
          key: ValueKey((n.name, n.depth, n.indexes.first)),
          node: n,
          value: on == 0 ? false : (on == n.indexes.length ? true : null),
          detail: detail,
          onToggle: () => set(n.indexes, on == n.indexes.length ? 0 : 1),
          onTap: () async {
            final p = await showSheet<int>(context, (c) => _PrioritySheet(node: n));
            if (p != null && mounted) await set(n.indexes, p);
          },
        );
      }),
    ];
  }

  List<Widget> _peersTab(BuildContext context, TorrentDetails d) {
    if (ref.watch(settingProvider('tr.showPeers')) != true) {
      return [
        _words(
          'The peer list is turned off.',
          action: AppButton(
            label: 'Show peers',
            onPressed: () async {
              await ref.read(settingsProvider.notifier).setSetting('tr.showPeers', true);
              if (mounted) ref.read(torrentDetailsProvider(id).notifier).refresh();
            },
          ),
        ),
      ];
    }
    if (d.peers.isEmpty) return [_words('No peers yet.')];
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final small = tt.bodySmall!.copyWith(color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]);
    return [
      _card(d.peers.length, (i) {
        final p = d.peers[i];
        return MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg, vertical: TrawlSpace.md),
            child: Row(
              spacing: TrawlSpace.md,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.address, style: monoFont(fontSize: 12, height: 18 / 12, color: cs.onSurface)),
                      Text(p.encrypted ? 'Encrypted' : 'Plain', style: small),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(formatSpeed(p.downSpeed, bits: bits), style: tt.titleSmall!.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                    Text('${(p.percent / 10).floor()}% of file', style: small),
                  ],
                ),
              ],
            ),
          ),
        );
      }),
    ];
  }

  List<Widget> _trackersTab(BuildContext context, TorrentDetails d) {
    final api = ref.read(torrentsApiProvider);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final buttons = SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: TrawlSpace.lg),
        child: buttonRow([
          AppButton(
            label: 'Add trackers',
            height: TrawlSpace.tapTarget,
            fitLabel: true,
            onPressed: () async {
              if (await addTrackers(context, ref, id) && mounted) ref.read(torrentDetailsProvider(id).notifier).refresh();
            },
          ),
          AppButton(
            label: 'Reannounce',
            type: AppButtonType.outline,
            height: TrawlSpace.tapTarget,
            fitLabel: true,
            onPressed: () => _run(context, ref, id, api.reannounce(id)),
          ),
        ]),
      ),
    );
    if (d.trackers.isEmpty) return [_words('No trackers.'), buttons];
    return [
      _card(d.trackers.length, (i) {
        final t = d.trackers[i];
        return Padding(
          padding: const EdgeInsets.fromLTRB(TrawlSpace.lg, TrawlSpace.md, TrawlSpace.sm, TrawlSpace.md),
          child: Row(
            spacing: TrawlSpace.sm,
            children: [
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.url, style: monoFont(fontSize: 12, height: 18 / 12, color: cs.onSurface)),
                      Text(
                        trackerLine(t),
                        style: tt.bodySmall!.copyWith(color: t.status == 'failing' ? context.trawlWarning.color : cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              AppIconButton(
                icon: Icons.more_vert_rounded,
                semanticLabel: 'Tracker actions',
                size: 36,
                onPressed: () async {
                  final pick = await showSheet<int>(context, (c) => _TrackerSheet(url: t.url));
                  if (pick == null || !context.mounted) return;
                  if (pick == 0) {
                    await copyText(t.url);
                    if (context.mounted) showTrawlSnackBar(context, 'Tracker copied');
                  } else {
                    await _run(context, ref, id, api.removeTracker(id, t.url));
                  }
                },
              ),
            ],
          ),
        );
      }),
      buttons,
    ];
  }

  List<Widget> _infoTab(BuildContext context, TorrentDetails d, ColorScheme cs) {
    final limits = d.limits;
    final about = [
      if (limits.ratio > 0) ratioLimit(limits.ratio),
      if (limits.minutes > 0) minuteLimit(limits.minutes),
    ];
    final done = d.cells.where((c) => c >= 100).length;
    final rows = <Widget>[
      KV('Info hash', d.infoHash, mono: true, copy: () => copyText(d.infoHash)),
      KV('Magnet link', d.magnet, mono: true, copy: () => copyText(d.magnet)),
      if (d.pieceCount > 0) KV('Pieces', '${_grouped(d.pieceCount)} of ${formatBytes(d.pieceSize)}'),
      if (d.cells.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(TrawlSpace.lg),
          child: PiecesMap(
            pieces: [for (final c in d.cells) c >= 100 ? PieceState.done : (c > 0 ? PieceState.active : PieceState.pending)],
            semanticLabel: '$done of ${d.cells.length} shown pieces done',
          ),
        ),
      KV('Ratio', d.live.ratio.toStringAsFixed(2)),
      KV('Uploaded', formatBytes(d.uploaded)),
      if (d.isPrivate) const KV('Private', 'Yes'),
      // Nothing left to order once the files are here.
      if (ref.watch(rowProvider(id).select((r) => r?.state != DlState.completed)))
      SwitchRow(
        title: 'Download in order',
        subtitle: 'For previewing media',
        value: d.sequential,
        onChanged: (v) => _run(context, ref, id, ref.read(torrentsApiProvider).setSequential(id, v)),
      ),
      TrawlInkWell.row(
        onTap: () => showTorrentLimits(context, id, limits),
        child: IgnorePointer(
          child: KV('Seeding limits', !limits.enabled ? 'Off' : (about.isEmpty ? 'No limit' : about.join(' or '))),
        ),
      ),
    ];
    return [
      SliverToBoxAdapter(
        child: DecoratedBox(
          decoration: cardDecoration(cs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, w) in rows.indexed) ...[if (i > 0) Divider(height: 1, color: cs.outlineVariant), w],
            ],
          ),
        ),
      ),
    ];
  }
}

/// "3,016".
String _grouped(int n) => '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// "31 seeds, 12 peers, next in 24 min".
String trackerLine(TorrentTracker t, {DateTime? now}) {
  final wait = t.nextAt == null ? null : ((t.nextAt! - (now ?? DateTime.now()).millisecondsSinceEpoch) / 60000).ceil();
  final next = wait == null || wait <= 0 ? null : '$wait min';
  return switch (t.status) {
    'failing' => next == null ? 'Not answering' : 'Not answering, trying again in $next',
    'updating' => 'Updating',
    _ => [
      if (t.seeds >= 0) countWord(t.seeds, 'seed'),
      if (t.peers >= 0) countWord(t.peers, 'peer'),
      if (next != null) 'next in $next',
      if (t.seeds < 0 && t.peers < 0 && next == null) t.status == 'working' ? 'Working' : 'Waiting',
    ].join(', '),
  };
}

class _PrioritySheet extends StatelessWidget {
  const _PrioritySheet({required this.node});
  final FileNode node;

  @override
  Widget build(BuildContext context) {
    final now = node.file?.priority;
    return KitSheet(
      title: node.name,
      child: group([
        for (final (value, label) in _priorities)
          KitRow(
            title: label,
            trailing: value == now ? Icon(Icons.check_rounded, color: Theme.of(context).colorScheme.primary) : null,
            onTap: () => Navigator.of(context).pop(value),
          ),
      ]),
    );
  }
}

class _TrackerSheet extends StatelessWidget {
  const _TrackerSheet({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) => KitSheet(
    title: 'Tracker',
    description: url,
    child: group([
      KitRow(leading: const Icon(Icons.content_copy_rounded), title: 'Copy', onTap: () => Navigator.of(context).pop(0)),
      KitRow(leading: const Icon(Icons.delete_outline_rounded), title: 'Remove tracker', onTap: () => Navigator.of(context).pop(1)),
    ]),
  );
}
