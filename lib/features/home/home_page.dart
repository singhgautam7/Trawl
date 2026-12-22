import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../torrent/torrent_entry.dart';
import '../torrent/torrent_pill.dart';
import '../../app/nav_shell.dart';
import '../../app/routes.dart';
import '../../core/channel/api.g.dart' hide FileKind;
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/animated_amount.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/download_bar.dart';
import '../../shared/widgets/state_button.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/add_entry.dart';
import '../downloads/downloads_commands.dart';
import '../downloads/widgets/animated_rows.dart';
import '../downloads/widgets/download_row.dart';
import '../downloads/widgets/empty_block.dart';
import '../downloads/widgets/filter_sheet.dart' show typeChips;
import '../downloads/widgets/list_card.dart';
import '../downloads/widgets/row_motion.dart';
import 'home_state.dart';
import 'widgets/smart_bar.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  void _search(bool on) => ref.read(homeSearchingProvider.notifier).state = on;

  @override
  Widget build(BuildContext context) {
    final system = ref.watch(systemStateProvider).valueOrNull;
    final offline = system?.network == 'none';
    final counts = ref.watch(countsProvider);
    final searching = ref.watch(homeSearchingProvider);
    final page = TrawlHeaderPage(
      header: TrawlAppBar(
        title: greeting(ref.watch(nowProvider)),
        subtitle: searching ? null : homeSubtitle(counts, offline: offline),
        showBrand: true,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, navBarBottomPadding(context)),
        children: [
          TrawlHeaderPage.gap(),
          if (searching)
            SmartSearch(onClose: () => _search(false))
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TrawlSpace.sectionGap,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TrawlSpace.lg,
                  children: [
                    SmartBarField(onTap: () => _search(true)),
                    const _Shortcuts(),
                    if (offline) const _OfflineBanner(),
                    if (system != null && !system.notifications && !ref.watch(notifBannerDismissedProvider)) const _NotifBanner(),
                  ],
                ),
                const _Sections(),
              ],
            ),
        ],
      ),
    );
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _search(false);
      },
      child: page,
    );
  }
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts();

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String label, VoidCallback onTap) => Expanded(
      child: Semantics(
        button: true,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: TrawlShape.cardR,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: DecoratedBox(
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.secondaryContainer, borderRadius: TrawlShape.cardR),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: TrawlSpace.sm, horizontal: TrawlSpace.xs),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 20, color: Theme.of(context).colorScheme.onSecondaryContainer),
                    Text(label, style: Theme.of(context).textTheme.labelSmall!.copyWith(color: Theme.of(context).colorScheme.onSecondaryContainer), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      spacing: TrawlSpace.md,
      children: [
        tile(Icons.public_rounded, 'Browser', () => context.push(Routes.browser)),
        tile(Icons.swap_vert_rounded, 'Torrent', () => pickTorrent(context)),
        tile(Icons.speed_rounded, 'Speed test', () => context.push(Routes.speedTest)),
        tile(Icons.schedule_rounded, 'Scheduler', () => context.push(Routes.queue)),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.message, required this.actions});
  final IconData icon;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: TrawlShape.cardR),
      child: Padding(
        padding: const EdgeInsets.all(TrawlSpace.cardPadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: TrawlSpace.md,
          children: [
            Icon(icon, color: cs.onSurfaceVariant),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: TrawlSpace.md,
                children: [
                  Text(message, style: Theme.of(context).textTheme.bodyMedium),
                  Wrap(spacing: TrawlSpace.sm, runSpacing: TrawlSpace.sm, children: actions),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfflineBanner extends ConsumerWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Banner(
    icon: Icons.wifi_off_rounded,
    message: errorFor('E-01').message,
    actions: [
      AppButton(
        label: FixButton.openNetworkSettings.label,
        type: AppButtonType.primary,
        height: 40,
        filled: true,
        onPressed: () => ref.read(systemApiProvider).openSettings('network'),
      ),
    ],
  );
}

class _NotifBanner extends ConsumerWidget {
  const _NotifBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Banner(
    icon: Icons.notifications_off_outlined,
    message: errorFor('E-19').message,
    actions: [
      AppButton(
        label: FixButton.turnOnNotifications.label,
        type: AppButtonType.primary,
        height: 40,
        onPressed: () => ref.read(systemApiProvider).requestNotifications(),
      ),
      AppButton(
        label: FixButton.notNow.label,
        type: AppButtonType.outline,
        height: 40,
        onPressed: () => ref.read(notifBannerDismissedProvider.notifier).state = true,
      ),
    ],
  );
}

class _Sections extends ConsumerStatefulWidget {
  const _Sections();

  @override
  ConsumerState<_Sections> createState() => _SectionsState();
}

class _SectionsState extends ConsumerState<_Sections> {
  /// A section stays until its last row has left.
  bool _active = false;
  bool _recent = false;

  @override
  Widget build(BuildContext context) {
    final total = ref.watch(countsProvider.select((c) => c.byTab[ListTab.all] ?? 0));
    final active = ref.watch(activeIdsProvider);
    final recent = ref.watch(recentIdsProvider);
    _active |= active.isNotEmpty;
    _recent |= recent.isNotEmpty;
    Widget section(String title, Widget child, {bool seeAll = true}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TrawlSectionHeader(
          title: title,
          trailing: seeAll ? TrawlSectionAction(label: 'See all', onTap: () => context.go(Routes.downloads)) : null,
        ),
        child,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TrawlSpace.sectionGap,
      children: [
        if (total == 0)
          EmptyBlock(
            icon: Icons.download_rounded,
            title: 'No downloads yet',
            description: 'Paste a link, or open a page and Trawl will find the files on it.',
            actions: [
              AppButton(label: 'Add a link', icon: Icons.add_rounded, type: AppButtonType.primary, height: 40, onPressed: () => openAdd(context)),
              AppButton(label: 'Open browser', type: AppButtonType.outline, height: 40, onPressed: () => context.push(Routes.browser)),
            ],
          ),
        if (_active)
          KeyedSubtree(
            key: const ValueKey('active'),
            child: section(
              'Active',
              _Card(
                ids: active,
                hold: (id) => ref.read(rowProvider(id))?.state == DlState.completed,
                onEmpty: () => setState(() => _active = false),
                row: (id) => _ActiveRow(id: id, first: active.firstOrNull == id),
              ),
            ),
          ),
        if (_recent)
          KeyedSubtree(
            key: const ValueKey('recent'),
            child: section(
              'Recent',
              _Card(ids: recent, onEmpty: () => setState(() => _recent = false), row: (id) => _RecentRow(id: id)),
            ),
          ),
        section('Storage used by Trawl', const _Storage(), seeAll: false),
      ],
    );
  }
}

/// A short card of rows that come and go as the rows of Downloads do.
class _Card extends StatelessWidget {
  const _Card({required this.ids, required this.row, required this.onEmpty, this.hold});
  final List<int> ids;
  final Widget Function(int id) row;
  final VoidCallback onEmpty;

  /// Whether a leaving row shows its check first.
  final bool Function(int id)? hold;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    // ponytail: shrink-wrapped, which is fine for three rows.
    shrinkWrap: true,
    primary: false,
    physics: const NeverScrollableScrollPhysics(),
    slivers: [
      AnimatedRows(
        scope: 0,
        padding: EdgeInsets.zero,
        entries: [for (final id in ids) ListEntry.row(id)],
        hold: (e) => hold?.call(e.id!) ?? false,
        empty: SliverToBoxAdapter(child: _Emptied(onEmpty)),
        // Without this a row's button and words are read as one.
        builder: (context, e, first, last) => Semantics(
          explicitChildNodes: true,
          child: ListCardSlice(first: first, last: last, child: row(e.id!)),
        ),
      ),
    ],
  );
}

class _Emptied extends StatefulWidget {
  const _Emptied(this.onEmpty);
  final VoidCallback onEmpty;

  @override
  State<_Emptied> createState() => _EmptiedState();
}

class _EmptiedState extends State<_Emptied> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onEmpty();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// A running download: the first one big while bytes move, else a short row.
class _ActiveRow extends ConsumerStatefulWidget {
  const _ActiveRow({required this.id, required this.first});
  final int id;
  final bool first;

  @override
  ConsumerState<_ActiveRow> createState() => _ActiveRowState();
}

class _ActiveRowState extends ConsumerState<_ActiveRow> {
  /// Keeps the bar, and so its change, when the row goes from big to short.
  final _bar = GlobalKey();
  DlRow? _last;

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final r = ref.watch(rowProvider(id)) ?? _last;
    if (r == null) return const SizedBox.shrink();
    _last = r;
    final moving = ref.watch(progressProvider(id).select((p) => (p?.speed ?? r.speed) > 0));
    return RowFinish(
      row: r,
      stays: () => false,
      builder: (context, check, closing) => widget.first && moving && r.state == DlState.downloading
          ? _Hero(row: r, barKey: _bar)
          : _CompactRow(row: r, barKey: _bar, check: check, closing: closing),
    );
  }
}

class _RecentRow extends ConsumerStatefulWidget {
  const _RecentRow({required this.id});
  final int id;

  @override
  ConsumerState<_RecentRow> createState() => _RecentRowState();
}

class _RecentRowState extends ConsumerState<_RecentRow> {
  DlRow? _last;

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(rowProvider(widget.id)) ?? _last;
    if (r == null) return const SizedBox.shrink();
    _last = r;
    return _CompactRow(row: r);
  }
}

class _Hero extends ConsumerWidget {
  const _Hero({required this.row, required this.barKey});
  final DlRow row;
  final Key barKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = ref.watch(progressProvider(row.id));
    final speed = p?.speed ?? row.speed;
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final parts = formatSpeed(speed, bits: bits).split(' ');
    final tab = [FontFeature.tabularFigures()];
    return InkWell(
      onTap: () => context.push(Routes.details(row.id)),
      child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 8, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    spacing: 4,
                    children: [
                      AnimatedValueText(value: speed.toDouble(), text: parts.first, style: text.headlineMedium!.copyWith(fontWeight: FontWeight.w700, fontFeatures: tab)),
                      Text(parts.skip(1).join(' '), style: text.titleMedium!.copyWith(color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
              AppIconButton(
                icon: Icons.pause_rounded,
                semanticLabel: 'Pause ${row.name}',
                kind: AppIconButtonKind.filled,
                onPressed: () => DownloadCommands(context).pause([row.id]),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 10, right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: TrawlSpace.xs,
              children: [
                Text(rowName(row), style: text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (isTorrent(row)) const TorrentPill(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: RowBar(key: barKey, row: row, mode: DownloadBarMode.down),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, right: 12),
            child: Consumer(
              builder: (context, ref, _) {
                final p = ref.watch(progressProvider(row.id));
                final left = formatTimeLeft(p?.etaSec ?? row.etaSec);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: TrawlSpace.sm,
                  children: [
                    Flexible(child: Text(row.totalBytes < 0 ? formatBytes(p?.doneBytes ?? row.doneBytes) : formatPair(p?.doneBytes ?? row.doneBytes, row.totalBytes), maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall!.copyWith(color: cs.onSurfaceVariant, fontFeatures: tab))),
                    if (left.isNotEmpty) Text(left, style: text.bodySmall!.copyWith(color: cs.onSurfaceVariant, fontFeatures: tab)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// A short row: tile, name, one line, one button. Tap opens details.
class _CompactRow extends StatelessWidget {
  const _CompactRow({required this.row, this.barKey, this.check = false, this.closing = false});
  final DlRow row;
  final Key? barKey;
  final bool check;
  final bool closing;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final id = r.id;
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final mode = closing ? DownloadBarMode.done : barMode(r);
    final cmd = DownloadCommands(context);
    final btn = switch (buttonFor(r)) {
      RowButton.pause => StateButton(kind: StateButtonKind.pause, onPressed: () => cmd.pause([id])),
      RowButton.resume => StateButton(kind: StateButtonKind.resume, onPressed: () => cmd.start([id])),
      RowButton.open => StateButton(kind: StateButtonKind.open, onPressed: () => cmd.open(id)),
      RowButton.stopSharing => AppIconButton(
        icon: Icons.stop_rounded,
        semanticLabel: 'Stop sharing',
        kind: AppIconButtonKind.tonal,
        onPressed: () => cmd.stopSharing(id),
      ),
      _ => null,
    };
    return InkWell(
      onTap: () => context.push(Routes.details(id)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(TrawlSpace.lg, TrawlSpace.sm, TrawlSpace.sm, TrawlSpace.sm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
          // Tile and title hang from the top, so they sit the same with a bar or without.
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: TrawlSpace.md,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: TrawlSpace.xs),
                child: RowTile(row: r, check: check),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: TrawlSpace.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rowName(r), style: text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      BarSlot(
                        child: mode == null
                            ? null
                            : Padding(padding: const EdgeInsets.only(top: TrawlSpace.xs), child: RowBar(key: barKey, row: r, mode: mode)),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: TrawlSpace.xs),
                        child: Consumer(
                          builder: (context, ref, _) {
                            final p = ref.watch(progressProvider(id)) ?? DlProgress(id: id, doneBytes: r.doneBytes, speed: r.speed, etaSec: r.etaSec, percent: r.percent, torrent: r.torrent);
                            final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
                            final line = r.state != DlState.downloading
                                ? rowText(r, p, bits: bits).line
                                : p.speed > 0
                                    ? formatSpeed(p.speed, bits: bits)
                                    : r.totalBytes >= 0
                                        ? formatPair(p.doneBytes, r.totalBytes)
                                        : '';
                            return RowSwap(
                              tag: r.state,
                              duration: wordsSwapTime(context),
                              child: Text(line, style: text.bodySmall!.copyWith(color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]), maxLines: 1, overflow: TextOverflow.ellipsis),
                            );
                          },
                        ),
                      ),
                      if (isTorrent(r)) const Padding(padding: EdgeInsets.only(top: TrawlSpace.xs), child: TorrentPill()),
                    ],
                  ),
                ),
              ),
              ?btn,
            ],
          ),
        ),
      ),
    );
  }
}

class _Storage extends ConsumerWidget {
  const _Storage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final use = (ref.watch(storageUseProvider).valueOrNull ?? const <KindBytes>[]).where((k) => k.bytes > 0).toList()
      ..sort((a, b) => b.bytes.compareTo(a.bytes));
    final sys = ref.watch(systemStateProvider).valueOrNull;
    final sum = use.fold<int>(0, (s, k) => s + k.bytes);
    final shown = use.take(5).toList();
    return TrawlCard(
      hero: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(sum == 0 ? 'Nothing yet' : formatBytes(sum), style: text.headlineSmall!.copyWith(fontWeight: FontWeight.w700)),
          if (sys != null) Text('${formatBytes(sys.freeBytes)} free of ${formatBytes(sys.totalBytes)}', style: text.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
          if (shown.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: TrawlSpace.md, bottom: 14),
              child: Semantics(
                label: 'Storage used by type',
                child: SizedBox(
                  height: 12,
                  child: Row(
                    spacing: 3,
                    children: [
                      for (final (i, k) in shown.indexed)
                        Expanded(
                          flex: k.bytes,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: context.trawl.tone(toneOfKind(k.kind)).viz,
                              borderRadius: BorderRadius.horizontal(
                                left: Radius.circular(i == 0 ? 6 : 3),
                                right: Radius.circular(i == shown.length - 1 ? 6 : 3),
                              ),
                            ),
                            child: const SizedBox(height: 12),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Column(
              spacing: TrawlSpace.sm,
              children: [
                for (final k in shown)
                  Row(
                    spacing: 10,
                    children: [
                      Container(width: 10, height: 10, decoration: BoxDecoration(color: context.trawl.tone(toneOfKind(k.kind)).viz, shape: BoxShape.circle)),
                      Expanded(child: Text(typeChips.firstWhere((t) => t.$1 == k.kind).$2, style: text.bodyMedium)),
                      Text(formatBytes(k.bytes), style: text.bodyMedium!.copyWith(fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()])),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
