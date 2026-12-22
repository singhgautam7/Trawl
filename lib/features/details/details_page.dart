import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/download_bar.dart';
import '../../shared/widgets/error_banner.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_list.dart';
import '../../shared/widgets/trawl_skeleton.dart';
import '../add/kit.dart';
import '../downloads/widgets/row_text.dart' as rows;
import '../torrent/torrent_sheets.dart';
import '../torrent/torrent_tabs.dart';
import 'details_actions.dart';
import 'details_widgets.dart';
import 'fix_actions.dart';
import 'refresh_link_sheet.dart';

enum _View { active, stream, merging, done, failed }

_View _viewOf(DlRow r) {
  if (r.state == DlState.completed) return _View.done;
  if (r.state == DlState.failed || r.state == DlState.needsAction) return _View.failed;
  if (r.state == DlState.merging) return _View.merging;
  if (r.type == DlType.hls || r.type == DlType.dash) return _View.stream;
  return _View.active;
}

bool _running(DlState s) =>
    s == DlState.downloading || s == DlState.probing || s == DlState.retrying || s == DlState.verifying;

/// A pushed page for one download (boards I1 to I7, I12, I13).
class DetailsPage extends ConsumerWidget {
  const DetailsPage({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(detailsProvider(id));
    return Scaffold(
      body: d.when(
        loading: () => const _Loading(),
        error: (e, _) => _Message(
          child: ErrorBanner(
            message: errorFor(null).message,
            actions: [ErrorBannerAction('Try again', () => ref.invalidate(detailsProvider(id)))],
          ),
        ),
        data: (det) => det == null
            ? _Message(
                child: TrawlEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Download not found',
                  description: 'It may have been removed.',
                  actionLabel: 'Back',
                  onAction: () => context.pop(),
                ),
              )
            : _Body(id: id, d: det),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TrawlHeaderPage(
    header: const TrawlAppBar(showBack: true, showBrand: false),
    body: ListView(
      padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
      children: [TrawlHeaderPage.gap(), child],
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => TrawlHeaderPage(
    header: const TrawlAppBar(showBack: true, showBrand: false),
    body: ListView(
      padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
      physics: const NeverScrollableScrollPhysics(),
      children: [
        TrawlHeaderPage.gap(),
        const Row(
          spacing: TrawlSpace.lg,
          children: [
            TrawlSkeleton(width: 56, height: 56, borderRadius: TrawlShape.large),
            Expanded(child: TrawlSkeleton(height: 28)),
          ],
        ),
        const SizedBox(height: TrawlSpace.sectionGap),
        const TrawlSkeleton(height: 260, borderRadius: TrawlShape.largeIncreased),
        const SizedBox(height: TrawlSpace.sectionGap),
        const TrawlSkeleton(height: 160, borderRadius: TrawlShape.largeIncreased),
      ],
    ),
  );
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.id, required this.d});
  final int id;
  final DlDetails d;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  final _scroll = ScrollController();

  /// The name moves into the header once the one in the page has scrolled away (board I2).
  var _titled = false;

  int get id => widget.id;
  DlDetails get d => widget.d;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final t = _scroll.hasClients && _scroll.offset > _titleOffset;
      if (t != _titled) setState(() => _titled = t);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static const _titleOffset = 72.0;

  @override
  Widget build(BuildContext context) {
    // The row itself drives the layout; its progress numbers live in HeroNumbers.
    final row = ref.watch(rowProvider(id)) ?? d.row;
    final view = _viewOf(row);
    final api = ref.read(downloadsApiProvider);
    final cs = Theme.of(context).colorScheme;

    Future<void> run(Future<CommandResult> f) async {
      final r = await f;
      if (context.mounted) reportResult(context, r);
    }

    Future<void> remove() async {
      final root = Navigator.of(context, rootNavigator: true);
      final r = await api.remove([id], false);
      if (!context.mounted) return;
      if (!reportResult(context, r)) return;
      context.pop();
      if (root.mounted && root.overlay != null) {
        showTrawlSnackBar(
          root.context,
          'Removed',
          overlay: root.overlay,
          actionLabel: 'Undo',
          onAction: () => api.undoRemove([id]),
        );
      }
    }

    final running = _running(row.state);
    final canResume = row.state == DlState.paused ||
        row.state == DlState.queued ||
        row.state == DlState.scheduled ||
        row.state == DlState.waitingForNetwork ||
        row.state == DlState.waitingForSlot;
    final torrent = rows.isTorrent(row);
    final overflow = torrent
        ? torrentOverflow(context, ref, row, move: () => showMoveOrRename(context, ref, d), remove: remove)
        : [
      TrawlOverflowItem(icon: Icons.link_rounded, label: 'Refresh link', onTap: () => showRefreshLinkSheet(context, id)),
      TrawlOverflowItem(icon: Icons.download_rounded, label: 'Re-download', onTap: () => run(api.redownload(id))),
      TrawlOverflowItem(icon: Icons.verified_rounded, label: 'Verify checksum', onTap: () => verifyChecksum(context, ref, d)),
      TrawlOverflowItem(
        icon: Icons.content_copy_rounded,
        label: 'Copy link',
        onTap: () async {
          await copyText(d.url);
          if (context.mounted) showTrawlSnackBar(context, 'Link copied');
        },
      ),
      // ponytail: there is no share-text command in the contract, so this copies the link.
      TrawlOverflowItem(
        icon: Icons.share_rounded,
        label: 'Share link',
        onTap: () async {
          await copyText(d.url);
          if (context.mounted) showTrawlSnackBar(context, 'Link copied');
        },
      ),
      TrawlOverflowItem(icon: Icons.drive_file_move_rounded, label: 'Move or rename', onTap: () => showMoveOrRename(context, ref, d)),
      TrawlOverflowItem(icon: Icons.build_rounded, label: 'Repair', onTap: () => run(api.fix(id, FixAction.retryMissingPieces))),
      TrawlOverflowItem(icon: Icons.delete_rounded, label: 'Remove', onTap: remove, isDestructive: true, dividerBefore: true),
    ];

    return TrawlHeaderPage(
      header: TrawlAppBar(
        showBack: true,
        showBrand: false,
        title: _titled ? rows.rowName(row) : null,
        overflow: overflow,
        actions: [
          if (running || canResume)
            AppIconButton(
              icon: running ? Icons.pause_rounded : Icons.play_arrow_rounded,
              semanticLabel: running ? 'Pause' : 'Resume',
              onPressed: () => run(running ? api.pause([id]) : api.start([id])),
            ),
        ],
      ),
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              TrawlSpace.screenMargin,
              0,
              TrawlSpace.screenMargin,
              systemNavBarInset(context) + TrawlSpace.xxl,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverList.list(
                  children: [
                    TrawlHeaderPage.gap(),
                    for (final w in [
                      Row(
                        spacing: TrawlSpace.lg,
                        children: [
                          BigKindTile(kind: rows.toneKind(row)),
                          Expanded(
                            child: Text(softPath(rows.rowName(row)), maxLines: 3, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleLarge),
                          ),
                        ],
                      ),
                      ..._sections(context, ref, row, view, running, canResume, cs, run),
                    ]) ...[w, const SizedBox(height: TrawlSpace.sectionGap)],
                  ],
                ),
                if (torrent) TorrentTabs(id: id),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    WidgetRef ref,
    DlRow row,
    _View view,
    bool running,
    bool canResume,
    ColorScheme cs,
    Future<void> Function(Future<CommandResult>) run,
  ) {
    final api = ref.read(downloadsApiProvider);
    final tt = Theme.of(context).textTheme;
    final t = context.trawl;
    final pct = row.percent < 0 ? null : (row.percent / 10).floor();
    final showParts = ref.watch(settingProvider('ui.showParts')) != false;
    final video = d.tracks.where((k) => k.role == 'video').firstOrNull ?? d.tracks.firstOrNull;
    final stateButtons = cardButtons([
      if (running) ('Pause', Icons.pause_rounded, () => run(api.pause([row.id]))) else ('Resume', Icons.play_arrow_rounded, () => run(api.start([row.id]))),
      ('Limit', Icons.speed_rounded, () => showSpeedLimit(context, row.id, d.speedLimit)),
    ]);
    final waitDef = row.waitReason == null
        ? null
        : errorFor(switch (row.waitReason) {
            'offline' => 'E-01',
            'wifi' => 'E-02',
            'roaming' => 'E-47',
            'battery' || 'saver' || 'charging' => 'E-48',
            'dataLimit' => 'E-47',
            _ => 'E-02',
          });

    final Widget top = switch (view) {
      _View.active => DetailCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 20,
          children: [
            HeroNumbers(id: row.id),
            if (rows.isTorrent(row)) ...[
              DownloadBar(
                mode: rows.barMode(row) ?? DownloadBarMode.wait,
                value: row.percent < 0 ? null : row.percent / 1000,
                semanticLabel: 'Progress',
              ),
              SwarmLine(id: row.id),
            ],
            if (waitDef != null) Text(waitDef.variants[row.waitReason] ?? waitDef.message, style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
            // A torrent's card has no parts and no buttons: the header pauses it (board I8).
            if (!rows.isTorrent(row)) ...[if (showParts) PartsBlock(parts: d.parts), stateButtons],
          ],
        ),
      ),
      _View.stream => DetailCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 20,
          children: [
            HeroNumbers(
              id: row.id,
              detail: (_) => video == null ? null : '${video.piecesDone} of ${countWord(video.piecesTotal, 'piece')}',
            ),
            if (video != null && showParts) PiecesBlock(track: video),
            stateButtons,
          ],
        ),
      ),
      _View.merging => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.sectionGap,
        children: [
          DetailCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 20,
              children: [
                HeroNumbers(
                  id: row.id,
                  merging: true,
                  detail: (p) => row.totalBytes < 0 || p.percent < 0
                      ? null
                      : '${formatBytes((row.totalBytes * p.percent / 1000).round())} of ${formatBytes(row.totalBytes)}',
                ),
                DownloadBar(
                  mode: DownloadBarMode.merge,
                  value: row.percent < 0 ? null : row.percent / 1000,
                  semanticLabel: 'Merging',
                ),
                MergeSteps(tracks: d.tracks),
              ],
            ),
          ),
          Row(
            spacing: TrawlSpace.md,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 20, color: cs.onSurfaceVariant),
              Expanded(child: Text('The pieces are kept until the video is finished.', style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant))),
            ],
          ),
        ],
      ),
      _View.done => DetailCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 20,
          children: [
            Row(
              spacing: TrawlSpace.lg,
              children: [
                BigKindTile(kind: rows.toneKind(row), icon: Icons.check_rounded, completed: true),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(formatBytes(row.totalBytes < 0 ? row.doneBytes : row.totalBytes), style: tt.titleLarge),
                    Text(
                      row.completedAt == null ? 'Finished' : 'Finished ${_lower(formatDate(row.completedAt!))}',
                      style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ],
            ),
            if (row.torrent?.sharing ?? false) ...[
              Text(
                'Sharing \u00b7 ratio ${rows.ratioText(row.torrent!)}',
                style: tt.bodyMedium!.copyWith(color: t.completed),
              ),
              SwarmLine(id: row.id),
              AppButton(
                label: 'Stop sharing',
                type: AppButtonType.outline,
                fullWidth: true,
                onPressed: () => run(ref.read(torrentsApiProvider).stopSharing(row.id)),
              ),
            ],
            cardButtons([
              ('Open', null, () => run(api.open(row.id))),
              ('Share', null, () => run(api.share([row.id]))),
            ]),
          ],
        ),
      ),
      _View.failed => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.sectionGap,
        children: [
          _failBanner(context, ref, row, pct),
          DetailCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                FailBar(row: row),
                DefaultTextStyle.merge(
                  style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(row.totalBytes > 0 ? formatPair(row.doneBytes, row.totalBytes) : formatBytes(row.doneBytes)),
                      if (row.completedAt != null) Text('Stopped ${formatClock(row.completedAt!)}'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    };

    final isStream = d.tracks.isNotEmpty || row.type == DlType.hls || row.type == DlType.dash;
    // A torrent has its tabs instead of the sections.
    if (rows.isTorrent(row)) {
      return [
        if (rows.isQuiet(row))
          ErrorBanner(
            message: errorFor('E-56').message,
            tone: ErrorBannerTone.warning,
            actions: [
              ErrorBannerAction(FixButton.pause.label, () => run(api.pause([row.id]))),
              ErrorBannerAction(FixButton.addTrackers.label, () => addTrackers(context, ref, row.id)),
            ],
          ),
        top,
      ];
    }
    return [
      top,
      if (view == _View.active && d.parts.length > 1 && ref.watch(settingProvider('ui.showParts')) != false)
        PartsList(parts: d.parts, running: running),
      if (view == _View.done) ..._doneSections(context, row, t) else ...[
        _section('File', [
          KV('Folder', softPath(d.folderLabel)),
          KV('Type', _typeLine(row)),
          KV('Can resume', row.canResume ? 'Yes' : 'No'),
          KV('Link', d.url, mono: true, copy: () => copyText(d.url)),
        ]),
        if (isStream)
          _section('Stream', [
            KV('Quality', d.quality ?? '\u2013'),
            KV('Audio', _labels(d.tracks, 'audio')),
            KV('Subtitles', _labels(d.tracks, 'subtitle')),
            KV('Saves as', d.container ?? 'MP4'),
          ]),
        if (d.expectedChecksum != null)
          _section('Checksum', [
            KV('Expected ${_sumName(d.checksumType)}', d.expectedChecksum!, mono: true, copy: () => copyText(d.expectedChecksum!)),
            const KV('Verify', 'When it finishes'),
          ]),
        if (view == _View.failed)
          _section('Error', [
            KV('Code', d.httpCode?.toString() ?? row.errorId ?? '\u2013'),
            if (row.completedAt != null) KV('Time', formatDate(row.completedAt!)),
            TrawlListRow(
              minHeight: 48,
              title: 'Copy details',
              trailing: Icon(Icons.content_copy_rounded, size: 20, color: cs.onSurfaceVariant),
              onTap: () => copyText('${row.errorId ?? ''} ${d.httpCode ?? ''} ${d.url}'.trim()),
            ),
          ])
        else ...[
          _section('Request', [
            KV('Referer', d.pageUrl == null ? 'None' : hostOf(d.pageUrl!)),
            KV('User agent', d.userAgent ?? 'Default'),
            KV('Headers', d.headers.isEmpty ? 'None' : countWord(d.headers.length, 'header')),
          ]),
          _section('Stats', [
            KV('Average speed', formatSpeed(d.avgSpeed)),
            KV('Active time', formatDuration(d.activeMs)),
            if (d.startedAt != null) KV('Started', formatDate(d.startedAt!)),
            KV('Retries', '${d.retries}'),
          ]),
        ],
      ],
    ];
  }

  Widget _failBanner(BuildContext context, WidgetRef ref, DlRow row, int? pct) {
    final def = errorFor(row.errorId);
    final variant = row.errorArgs?['variant'];
    final message = fillMessage(def.variants[variant] ?? def.template, row.errorArgs);
    return ErrorBanner(
      title: message,
      message: pct == null || pct == 0 ? 'Nothing was lost.' : 'The $pct% you have is safe.',
      actions: [
        for (final b in def.buttons.take(3))
          ErrorBannerAction(b.label, () => runFix(context, ref, row.id, b)),
      ],
    );
  }

  List<Widget> _doneSections(BuildContext context, DlRow row, TrawlTokens t) => [
    if (d.actualChecksum != null)
      _section('Checksum', [
        KV(_sumName(d.checksumType), d.actualChecksum!, mono: true, copy: () => copyText(d.actualChecksum!)),
        if (d.checksumOk != null)
          TrawlListRow(
            minHeight: 72,
            leading: SizedBox(
              width: 40,
              child: Icon(
                d.checksumOk! ? Icons.verified_rounded : Icons.gpp_bad_rounded,
                color: d.checksumOk! ? t.completed : Theme.of(context).colorScheme.error,
              ),
            ),
            title: d.checksumOk! ? 'Verified' : errorFor('E-15').title,
            subtitle: d.checksumOk! ? 'The file matches its checksum' : errorFor('E-15').message,
          ),
      ]),
    _section('File', [
      KV('Folder', softPath(d.folderLabel)),
      KV('Type', _typeLine(row)),
    ]),
    _section('Stats', [
      KV('Average speed', formatSpeed(d.avgSpeed)),
      KV('Active time', formatDuration(d.activeMs)),
      if (d.parts.isNotEmpty) KV('Parts used', '${d.parts.length}'),
    ]),
  ];

  Widget _section(String title, List<Widget> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [sectionHeader(title), group(rows)],
  );

  String _labels(List<TrackInfo> tracks, String role) {
    final l = [for (final k in tracks) if (k.role == role) k.label];
    return l.isEmpty ? 'None' : l.join(', ');
  }

  String _sumName(String? t) => switch (t) {
    'md5' => 'MD5',
    'sha1' => 'SHA-1',
    _ => 'SHA-256',
  };

  String _typeLine(DlRow r) {
    final (_, ext) = splitExtension(r.name);
    final noun = switch (r.kind) {
      FileKind.video => 'Video',
      FileKind.music => 'Music',
      FileKind.photo => 'Photo',
      FileKind.document => 'Document',
      FileKind.compressed => 'Compressed file',
      FileKind.program => 'Program',
      FileKind.subtitle => 'Subtitles',
      FileKind.torrent => 'Torrent',
      FileKind.stream => 'Stream',
      FileKind.other => ext == '.iso' ? 'Disc image' : 'File',
    };
    return ext.isEmpty ? noun : '$noun ($ext)';
  }

  String _lower(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);
}
