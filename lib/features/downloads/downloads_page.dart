import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/nav_shell.dart';
import '../../app/routes.dart';
import '../../core/channel/api.g.dart' hide FileKind;
import '../../core/channel/api.g.dart' as api show FileKind;
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/status_tabs.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_chips.dart';
import '../../shared/widgets/trawl_search_filter_bar.dart';
import '../../shared/widgets/trawl_skeleton.dart';
import '../add/add_entry.dart';
import 'downloads_commands.dart';
import 'downloads_state.dart';
import 'selection_actions.dart';
import 'widgets/animated_rows.dart';
import 'widgets/download_row.dart';
import 'widgets/download_sheets.dart';
import 'widgets/empty_block.dart';
import 'widgets/filter_sheet.dart';
import 'widgets/list_card.dart';
import 'widgets/selection_bar.dart';

String _dayLabel(int ms, DateTime now) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  return switch (today.difference(day).inDays) {
    0 => 'Today',
    1 => 'Yesterday',
    _ => formatDate(ms, now: now),
  };
}

/// The list in order with its group names.
/// With no grouping it follows the ids alone, so a row change never rebuilds it.
final _entriesProvider = Provider<AsyncValue<List<ListEntry>>>((ref) {
  final ids = ref.watch(downloadsProvider(ref.watch(listQueryProvider)));
  final group = ref.watch(settingProvider('ui.groupBy'));
  return ids.whenData((list) {
    if (group != 'type' && group != 'date') {
      return [for (final id in list) ListEntry.row(id)];
    }
    final rows = ref.watch(rowsStoreProvider);
    final now = DateTime.now();
    final groups = <String, List<int>>{};
    final order = <String, int>{};
    for (final id in list) {
      final r = rows[id];
      if (r == null) continue;
      final key = group == 'type'
          ? typeChips.where((t) => t.$1 == r.kind).map((t) => t.$2).firstOrNull ?? 'Others'
          : _dayLabel(r.addedAt, now);
      groups.putIfAbsent(key, () => []).add(id);
      order.putIfAbsent(key, () => group == 'type' ? typeChips.indexWhere((t) => t.$2 == key) : order.length);
    }
    final keys = groups.keys.toList()..sort((a, b) => order[a]!.compareTo(order[b]!));
    return [
      for (final k in keys) ...[
        ListEntry.header(k),
        for (final id in groups[k]!) ListEntry.row(id),
      ],
    ];
  });
});

/// The selection bar's height with its gap below.
const _barRoom = 96.0;

class DownloadsPage extends ConsumerStatefulWidget {
  const DownloadsPage({super.key});

  @override
  ConsumerState<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends ConsumerState<DownloadsPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearSelection() {
    ref.read(selectingProvider.notifier).state = false;
    ref.read(selectedIdsProvider.notifier).state = const {};
  }

  Future<void> _act(DlAction action, List<int> ids) async {
    final done = runAction(context, action, ids, ref.read(selectedRowsProvider));
    // Saying no to the re-download question keeps the selection.
    if (action == DlAction.redownload && !await done) return;
    if (mounted && endsSelection(action)) _clearSelection();
  }

  void _startSelecting() {
    ref.read(selectingProvider.notifier).state = true;
    ref.read(selectedIdsProvider.notifier).state = const {};
  }

  Future<void> _exportLinks() async {
    final text = await ref.read(downloadsApiProvider).exportLinks();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) DownloadCommands(context).say('Links copied');
  }

  Future<void> _importLinks() async {
    final text = await ref.read(systemApiProvider).pickTextFile();
    if (text == null || !mounted) return;
    final cmd = DownloadCommands(context);
    final links = await ref.read(downloadsApiProvider).parseLinks(text);
    if (links.isEmpty) {
      cmd.say('No links found in that file.');
      return;
    }
    await ref.read(downloadsApiProvider).addMany([
      for (final l in links) AddSpec(url: l, headers: const [], startNow: true, scheduled: false),
    ]);
    cmd.say('Added ${countWord(links.length, 'link')}');
  }

  @override
  Widget build(BuildContext context) {
    final selecting = ref.watch(selectingProvider);
    // The selection bar takes the nav pill's place.
    ref.listen(selectingProvider, (_, on) => ref.read(navHiddenProvider.notifier).state = on);
    final filter = ref.watch(listFilterProvider);
    final searching = filter.text.trim().isNotEmpty;
    final header = selecting ? _selectHeader() : _normalHeader(filter);
    // The bar sits where the nav pill was, so only a screen with no pill needs more room.
    final end = math.max(navBarBottomPadding(context), selecting ? _barRoom : 0.0);
    final page = Stack(
      children: [
        TrawlHeaderPage(
          header: header,
          body: CustomScrollView(
            slivers: [
              TrawlHeaderPage.sliverGap(),
              if (!searching) const SliverToBoxAdapter(child: _Tabs()),
              if (!searching && (ref.watch(settingProvider('ui.listFilters')) as List?)?.contains('type') != false)
                const SliverToBoxAdapter(child: _TypeChips()),
              if (searching) SliverToBoxAdapter(child: _SearchCount(text: filter.text)),
              const _Body(),
              SliverToBoxAdapter(child: SizedBox(height: end)),
            ],
          ),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: SelectionBar(onAction: _act)),
      ],
    );
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selecting) _clearSelection();
      },
      child: page,
    );
  }

  TrawlAppBar _normalHeader(ListFilter filter) => TrawlAppBar(
    title: 'Downloads',
    search: TrawlHeaderSearch(
      controller: _search,
      hint: 'Search downloads',
      onChanged: (t) => ref.read(listFilterProvider.notifier).update((s) => s.copyWith(text: t)),
    ),
    actions: [TrawlFilterButton(active: filter.filtered, onPressed: () => showFilterSheet(context))],
    overflow: [
      TrawlOverflowItem(icon: Icons.play_arrow_rounded, label: 'Start all', onTap: () => DownloadCommands(context).startAll()),
      TrawlOverflowItem(icon: Icons.pause_rounded, label: 'Pause all', onTap: () => DownloadCommands(context).pauseAll()),
      TrawlOverflowItem(icon: Icons.checklist_rounded, label: 'Select', onTap: _startSelecting),
      TrawlOverflowItem(icon: Icons.done_all_rounded, label: 'Remove finished', onTap: () => DownloadCommands(context).removeFinished()),
      TrawlOverflowItem(icon: Icons.content_copy_rounded, label: 'Copy all links', onTap: _exportLinks),
      TrawlOverflowItem(icon: Icons.upload_file_rounded, label: 'Add links from a file', onTap: _importLinks),
      TrawlOverflowItem(icon: Icons.schedule_rounded, label: 'Queue and scheduler', dividerBefore: true, onTap: () => context.push(Routes.queue)),
      TrawlOverflowItem(icon: Icons.help_outline_rounded, label: 'Help', onTap: () => context.push(Routes.howTo)),
    ],
  );

  /// Same height as the normal header, so the list stays where it is.
  TrawlAppBar _selectHeader() {
    final rows = ref.watch(selectedRowsProvider);
    final can = selectionActions(rows);
    return TrawlAppBar(
      title: '${rows.length} selected',
      background: Theme.of(context).colorScheme.surfaceContainer,
      showBack: true,
      closeIcon: true,
      floating: false,
      onBack: _clearSelection,
      actions: [
        AppIconButton(
          icon: Icons.select_all_rounded,
          semanticLabel: 'Select all',
          onPressed: () {
            final ids = ref.read(downloadsProvider(ref.read(listQueryProvider))).valueOrNull ?? const <int>[];
            ref.read(selectedIdsProvider.notifier).state = ids.toSet();
          },
        ),
        AppIconButton(
          icon: Icons.delete_outline_rounded,
          kind: AppIconButtonKind.danger,
          semanticLabel: 'Remove',
          onPressed: rows.isEmpty ? null : () => confirmRemove(context, [for (final r in rows) r.id], done: _clearSelection),
        ),
      ],
      overflow: [
        for (final a in splitActions(can.keys).$2)
          if (actionLabel(a, can[a]!, rows) case final label)
            TrawlOverflowItem(icon: actionIcon(a, label), label: label, onTap: () => _act(a, can[a]!)),
      ],
    );
  }
}

class _Tabs extends ConsumerWidget {
  const _Tabs();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = ref.watch(listTabsProvider);
    final counts = ref.watch(countsProvider.select((c) => c.byTab));
    final selected = ref.watch(listFilterProvider.select((f) => f.tab));
    final label = {for (final e in listTabDefs.values) e.$2: e.$1};
    return StatusTabs(
      tabs: [for (final t in tabs) StatusTab(label[t]!, counts[t] ?? 0)],
      selected: tabs.indexOf(selected).clamp(0, tabs.length - 1),
      onSelected: (i) => ref.read(listFilterProvider.notifier).update((f) => f.copyWith(tab: tabs[i])),
    );
  }
}

class _TypeChips extends ConsumerWidget {
  const _TypeChips();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kinds = ref.watch(listFilterProvider.select((f) => f.kinds));
    void pick(Set<api.FileKind> next) => ref.read(listFilterProvider.notifier).update((f) => f.copyWith(kinds: next));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, TrawlSpace.md, TrawlSpace.screenMargin, TrawlSpace.lg),
      child: Row(
        spacing: TrawlSpace.sm,
        children: [
          TrawlChip(label: 'All types', selected: kinds.isEmpty, onTap: () => pick({})),
          for (final (k, label, icon) in typeChips)
            TrawlChip(label: label, icon: icon, selected: kinds.contains(k), onTap: () => pick(kinds.contains(k) ? ({...kinds}..remove(k)) : {...kinds, k})),
        ],
      ),
    );
  }
}

class _SearchCount extends ConsumerWidget {
  const _SearchCount({required this.text});
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(filteredCountProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, TrawlSpace.sm, TrawlSpace.screenMargin, TrawlSpace.md),
      child: n == 0
          ? const SizedBox.shrink()
          : Text(countWord(n, 'download'), style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body();

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  /// The list on screen: it stays while the same rows are asked for in another order.
  (DlQuery, List<ListEntry>)? _last;

  static bool _sameRows(DlQuery a, DlQuery b) =>
      a.tab == b.tab && a.text == b.text && a.onlyErrors == b.onlyErrors && listEquals(a.kinds, b.kinds);

  @override
  Widget build(BuildContext context) {
    var entries = ref.watch(_entriesProvider);
    var query = ref.watch(listQueryProvider);
    final group = ref.watch(settingProvider('ui.groupBy'));
    final last = _last;
    if (entries.hasValue) {
      _last = (query, entries.requireValue);
    } else if (entries.isLoading && last != null && _sameRows(last.$1, query)) {
      (query, entries) = (last.$1, AsyncData(last.$2));
    }
    return entries.when(
      loading: () => const SliverToBoxAdapter(child: _Skeleton()),
      error: (e, _) => SliverToBoxAdapter(
        child: EmptyBlock(
          icon: Icons.error_outline_rounded,
          title: 'Can\u2019t show the list.',
          actions: [
            AppButton(
              label: 'Try again',
              height: 40,
              onPressed: () => ref.invalidate(downloadsProvider(ref.read(listQueryProvider))),
            ),
          ],
        ),
      ),
      data: (list) => AnimatedRows(
        // A new tab, filter or grouping is another list: nothing moves.
        scope: (query.tab, query.kinds.join(), query.onlyErrors, query.text, group),
        order: query.sort,
        entries: list,
        hold: (e) => e.id != null && ref.read(rowProvider(e.id!))?.state == DlState.completed,
        empty: SliverToBoxAdapter(child: _Empty()),
        builder: (context, e, first, last) {
          if (e.header != null) {
            return Padding(
              padding: EdgeInsets.only(top: e.header == list.firstOrNull?.header ? 0 : TrawlSpace.xl, bottom: TrawlSpace.sm),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  e.header!.toUpperCase(),
                  style: Theme.of(context).textTheme.labelMedium!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant, letterSpacing: 0.8),
                ),
              ),
            );
          }
          return ListCardSlice(first: first, last: last, child: DownloadRow(id: e.id!));
        },
      ),
    );
  }
}

class _Empty extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(listFilterProvider);
    final notifier = ref.read(listFilterProvider.notifier);
    final text = f.text.trim();
    Widget tonal(String label, VoidCallback onTap) => AppButton(label: label, height: 40, onPressed: onTap);
    if (text.isNotEmpty) {
      return EmptyBlock(
        icon: Icons.search_off_rounded,
        title: 'No match for \u2018$text\u2019.',
        actions: [tonal('Clear search', () => notifier.update((s) => s.copyWith(text: '')))],
      );
    }
    if (f.filtered) {
      return EmptyBlock(
        icon: Icons.filter_alt_off_rounded,
        title: 'No downloads of this type.',
        actions: [tonal('Reset filter', notifier.reset)],
      );
    }
    return switch (f.tab) {
      ListTab.all => EmptyBlock(
        icon: Icons.download_rounded,
        title: 'No downloads yet',
        description: 'Paste a link, or find files in the browser.',
        actions: [
          AppButton(label: 'Add a link', icon: Icons.add_rounded, type: AppButtonType.primary, height: 40, onPressed: () => openAdd(context)),
          _TextAction(label: 'Open browser', onTap: () => context.push(Routes.browser)),
          // The clipboard is read only now, on the tap.
          _TextAction(
            label: 'Paste from clipboard',
            onTap: () async {
              final clip = await Clipboard.getData(Clipboard.kTextPlain);
              if (context.mounted) openAdd(context, text: clip?.text);
            },
          ),
        ],
      ),
      ListTab.downloading => const EmptyBlock(icon: Icons.download_done_rounded, title: 'Nothing is downloading.'),
      ListTab.queued => const EmptyBlock(icon: Icons.format_list_numbered_rounded, title: 'Queue is empty.'),
      ListTab.finished => const EmptyBlock(icon: Icons.inventory_2_outlined, title: 'Finished downloads appear here.'),
      ListTab.failed => const EmptyBlock(icon: Icons.check_circle_outline_rounded, title: 'No problems.'),
      ListTab.paused => const EmptyBlock(icon: Icons.pause_circle_outline_rounded, title: 'Nothing is paused.'),
      ListTab.scheduled => const EmptyBlock(icon: Icons.schedule_rounded, title: 'Nothing is scheduled.'),
      ListTab.missing => const EmptyBlock(icon: Icons.folder_off_outlined, title: 'No missing files.'),
    };
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(minimumSize: const Size(0, TrawlSpace.tapTarget)),
    child: Text(label),
  );
}

/// What the list looks like while it loads (board D20).
class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Loading downloads',
      child: ExcludeSemantics(
        child: Column(
          children: [
            const SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: NeverScrollableScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
              child: Row(spacing: TrawlSpace.sm, children: [
                TrawlSkeleton(width: 66, height: 40, borderRadius: 20),
                TrawlSkeleton(width: 136, height: 40, borderRadius: 20),
                TrawlSkeleton(width: 100, height: 40, borderRadius: 20),
              ]),
            ),
            const SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: NeverScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(TrawlSpace.screenMargin, TrawlSpace.md, TrawlSpace.screenMargin, TrawlSpace.lg),
              child: Row(spacing: TrawlSpace.sm, children: [
                TrawlSkeleton(width: 110, height: 32, borderRadius: 16),
                TrawlSkeleton(width: 100, height: 32, borderRadius: 16),
                TrawlSkeleton(width: 92, height: 32, borderRadius: 16),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.screenMargin),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: cs.surfaceContainer,
                  shape: RoundedRectangleBorder(borderRadius: TrawlShape.cardR, side: BorderSide(color: cs.outlineVariant)),
                ),
                child: Column(
                  children: [
                    for (final (i, w) in const [170.0, 130.0, 150.0].indexed) ...[
                      if (i > 0) Divider(height: 1, color: cs.outlineVariant),
                      SizedBox(
                        height: DownloadRow.minHeight + TrawlSpace.xs,
                        child: Padding(
                          padding: const EdgeInsets.only(left: TrawlSpace.lg, right: TrawlSpace.xs),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: TrawlSpace.md,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: DownloadRow.top),
                                child: TrawlSkeleton(width: 40, height: 40),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: DownloadRow.top),
                                  child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: TrawlSpace.md,
                                  children: [
                                    TrawlSkeleton(width: w, height: 14, borderRadius: 6),
                                    const TrawlSkeleton(width: 180, height: 4, borderRadius: 6),
                                    const TrawlSkeleton(width: 110, height: 10, borderRadius: 6),
                                  ],
                                ),
                                ),
                              ),
                              const SizedBox(
                                width: 56,
                                child: Column(
                                  children: [
                                    SizedBox.square(dimension: TrawlSpace.tapTarget, child: Center(child: TrawlSkeleton(width: 36, height: 36, borderRadius: 18))),
                                    SizedBox.square(dimension: TrawlSpace.tapTarget, child: Center(child: TrawlSkeleton(width: 40, height: 40, borderRadius: 20))),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
