import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
import '../../shared/widgets/file_type_tile.dart';
import '../../shared/widgets/state_button.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/add_entry.dart';
import '../downloads/downloads_commands.dart';
import '../downloads/widgets/download_row.dart';
import '../downloads/widgets/empty_block.dart';
import '../downloads/widgets/filter_sheet.dart' show typeChips;
import 'home_state.dart';
import 'widgets/smart_bar.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  bool _searching = false;

  @override
  Widget build(BuildContext context) {
    final system = ref.watch(systemStateProvider).valueOrNull;
    final offline = system?.network == 'none';
    final counts = ref.watch(countsProvider);
    return TrawlHeaderPage(
      header: TrawlAppBar(
        title: greeting(ref.watch(nowProvider)),
        subtitle: _searching ? null : homeSubtitle(counts, offline: offline),
        showBrand: true,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, navBarBottomPadding(context)),
        children: [
          TrawlHeaderPage.gap(),
          if (_searching)
            SmartSearch(onClose: () => setState(() => _searching = false))
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TrawlSpace.sectionGap,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TrawlSpace.lg,
                  children: [
                    SmartBarField(onTap: () => setState(() => _searching = true)),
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
        tile(Icons.swap_vert_rounded, 'Torrent', () => showTrawlSnackBar(context, 'Torrents are coming soon.')),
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

class _Sections extends ConsumerWidget {
  const _Sections();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = ref.watch(countsProvider.select((c) => c.byTab[ListTab.all] ?? 0));
    final active = ref.watch(activeIdsProvider);
    final recent = ref.watch(recentIdsProvider);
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
        if (active.isNotEmpty) section('Active', _ActiveCard(ids: active)),
        if (recent.isNotEmpty)
          section('Recent', TrawlGroup(children: [for (final id in recent) _CompactRow(key: ValueKey('r$id'), id: id)])),
        section('Storage used by Trawl', const _Storage(), seeAll: false),
      ],
    );
  }
}

/// The running downloads: the speed and the first one big, the rest as short rows.
class _ActiveCard extends ConsumerWidget {
  const _ActiveCard({required this.ids});
  final List<int> ids;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = ref.watch(rowProvider(ids.first));
    final speed = ref.watch(progressProvider(ids.first))?.speed ?? 0;
    final hero = speed > 0 && first?.state == DlState.downloading;
    final rest = hero ? ids.skip(1) : ids;
    return TrawlGroup(
      children: [
        if (hero) _Hero(row: first!),
        for (final id in rest) _CompactRow(key: ValueKey('a$id'), id: id),
      ],
    );
  }
}

class _Hero extends ConsumerWidget {
  const _Hero({required this.row});
  final DlRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = ref.watch(progressProvider(row.id));
    final speed = p?.speed ?? row.speed;
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final parts = formatSpeed(speed, bits: bits).split(' ');
    final pct = p?.percent ?? row.percent;
    final tab = [FontFeature.tabularFigures()];
    return Padding(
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
            child: Text(row.name, style: text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: DownloadBar(mode: DownloadBarMode.down, value: pct < 0 ? null : pct / 1000, semanticLabel: 'Progress of ${row.name}'),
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
    );
  }
}

/// A short row: tile, name, one line, one button. Tap opens details.
class _CompactRow extends ConsumerWidget {
  const _CompactRow({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(rowProvider(id));
    if (r == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final mode = barMode(r);
    final cmd = DownloadCommands(context);
    final btn = switch (buttonFor(r)) {
      RowButton.pause => StateButton(kind: StateButtonKind.pause, onPressed: () => cmd.pause([id])),
      RowButton.resume => StateButton(kind: StateButtonKind.resume, onPressed: () => cmd.start([id])),
      RowButton.open => StateButton(kind: StateButtonKind.open, onPressed: () => cmd.open(id)),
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
                child: FileTypeTile(kind: toneKind(r)),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: TrawlSpace.xs),
                  child: Consumer(
                  builder: (context, ref, _) {
                    final p = ref.watch(progressProvider(id)) ?? DlProgress(id: id, doneBytes: r.doneBytes, speed: r.speed, etaSec: r.etaSec, percent: r.percent);
                    final t = rowText(r, p, bits: ref.watch(settingProvider('ui.speedUnit')) == 'bits');
                    final line = switch (r.state) {
                      DlState.downloading => [
                        if (p.speed > 0) formatSpeed(p.speed, bits: ref.watch(settingProvider('ui.speedUnit')) == 'bits'),
                        if (r.totalBytes >= 0 && r.state == DlState.downloading && p.speed <= 0) formatPair(p.doneBytes, r.totalBytes),
                      ].join(' · '),
                      _ => t.text.replaceAll('\n', ' · '),
                    };
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(r.name, style: text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                        if (mode != null) DownloadBar(mode: mode, value: p.percent < 0 ? null : p.percent / 1000, semanticLabel: 'Progress of ${r.name}'),
                        Text(line, style: text.bodySmall!.copyWith(color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    );
                  },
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
