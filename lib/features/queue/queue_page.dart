import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_button_group.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_menu.dart';
import '../../shared/widgets/trawl_skeleton.dart';
import '../add/add_entry.dart';
import '../add/kit.dart';
import 'queue_data.dart';
import 'queue_sheets.dart';
import 'schedule_view.dart';

/// Queue and schedule (boards Q1 to Q7).
class QueuePage extends ConsumerStatefulWidget {
  const QueuePage({super.key});

  @override
  ConsumerState<QueuePage> createState() => _QueuePageState();
}

class _QueuePageState extends ConsumerState<QueuePage> {
  var _schedule = false;

  @override
  Widget build(BuildContext context) {
    final api = ref.read(downloadsApiProvider);
    return Scaffold(
      body: TrawlHeaderPage(
        header: TrawlAppBar(
          title: 'Queue',
          showBack: true,
          showBrand: false,
          actions: [
            AppIconButton(icon: Icons.help_outline_rounded, semanticLabel: 'Why isn\u2019t it running?', onPressed: () => showWhyNot(context)),
          ],
          overflow: [
            TrawlOverflowItem(icon: Icons.pause_rounded, label: 'Pause all', onTap: () => api.pause(const [])),
            TrawlOverflowItem(icon: Icons.play_arrow_rounded, label: 'Resume all', onTap: () => api.start(const [])),
          ],
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, systemNavBarInset(context) + TrawlSpace.xxl),
          children: [
            TrawlHeaderPage.gap(),
            TrawlButtonGroup<bool>(
              height: 48,
              showCheck: false,
              options: const [TrawlButtonOption(value: false, label: 'Queue'), TrawlButtonOption(value: true, label: 'Schedule')],
              selected: _schedule,
              onChanged: (v) => setState(() => _schedule = v),
            ),
            const SizedBox(height: 20),
            if (_schedule) const ScheduleView() else const _QueueView(),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, this.onTap);
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Expanded(
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: TrawlShape.largeR,
        child: InkWell(
          borderRadius: TrawlShape.largeR,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant)),
                  Text(value, style: tt.titleMedium),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueView extends ConsumerWidget {
  const _QueueView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(queueIdsProvider);
    final atOnce = ref.watch(settingProvider('dl.maxConcurrent'));
    final wifi = ref.watch(settingProvider('net.wifiOnly')) == true;
    final limit = (ref.watch(settingProvider('dl.speedLimit')) as num).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionHeader('Limits'),
        Row(
          spacing: TrawlSpace.sm,
          children: [
            _Tile('At once', '$atOnce', () => showAtOnce(context)),
            _Tile('Wi-Fi only', wifi ? 'On' : 'Off', () => ref.read(settingsProvider.notifier).setSetting('net.wifiOnly', !wifi)),
            _Tile('Limit', limit == 0 ? 'Off' : formatSpeed(limit), () => showGlobalLimit(context)),
          ],
        ),
        const SizedBox(height: TrawlSpace.sectionGap),
        ids.when(
          loading: () => const Column(spacing: 8, children: [TrawlSkeleton(height: 72, borderRadius: TrawlShape.largeIncreased), TrawlSkeleton(height: 72, borderRadius: TrawlShape.largeIncreased)]),
          error: (_, _) => Text(errorFor(null).message),
          data: (list) => list.isEmpty
              ? TrawlEmptyState(
                  icon: Icons.queue_rounded,
                  title: 'Queue is empty.',
                  description: '',
                  actionLabel: 'Add a link',
                  onAction: () => openAdd(context),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [sectionHeader('In order'), QueueList(ids: list)],
                ),
        ),
      ],
    );
  }
}

/// The ids in a grouped card the person can reorder by dragging the handle.
class QueueList extends ConsumerWidget {
  const QueueList({super.key, required this.ids});
  final List<int> ids;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: TrawlShape.cardR, border: Border.all(color: cs.outlineVariant)),
      child: ClipRRect(
        borderRadius: TrawlShape.cardR,
        child: ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: ids.length,
          onReorderItem: (from, to) {
            if (from == to) return;
            final rest = [...ids]..removeAt(from);
            ref.read(downloadsApiProvider).reorder(ids[from], to >= rest.length ? null : rest[to]);
          },
          itemBuilder: (c, i) => QueueRow(key: ValueKey(ids[i]), id: ids[i], index: i, first: i == 0),
        ),
      ),
    );
  }
}

class QueueRow extends ConsumerWidget {
  const QueueRow({super.key, required this.id, required this.index, required this.first});
  final int id;
  final int index;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(rowProvider(id));
    if (r == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final api = ref.read(downloadsApiProvider);
    final running = r.state == DlState.downloading;
    final paused = r.state == DlState.paused;
    return Container(
      decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: cs.outlineVariant))),
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Row(
        spacing: 12,
        children: [
          ReorderableDragStartListener(
            index: index,
            child: SizedBox(
              width: 32,
              height: 48,
              child: Semantics(label: 'Reorder ${r.name}', child: Icon(Icons.drag_indicator_rounded, color: cs.outline)),
            ),
          ),
          kindTile(r.kind),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                _Line(id: id, index: index),
              ],
            ),
          ),
          Builder(
            builder: (c) => AppIconButton(
              icon: Icons.more_vert_rounded,
              semanticLabel: 'Queue options',
              size: 36,
              onPressed: () async {
                final v = await showTrawlMenu<String>(context: c, entries: [
                  const TrawlMenuEntry(value: 'top', label: 'Move to top'),
                  const TrawlMenuEntry(value: 'end', label: 'Move to end'),
                  TrawlMenuEntry(value: 'toggle', label: running ? 'Pause' : (paused ? 'Resume' : 'Start now')),
                  const TrawlMenuEntry(value: 'open', label: 'Details'),
                ]);
                switch (v) {
                  case 'top':
                    final ids = ref.read(queueIdsProvider).valueOrNull ?? const [];
                    if (ids.isNotEmpty && ids.first != id) api.reorder(id, ids.first);
                  case 'end':
                    api.reorder(id, null);
                  case 'toggle':
                    running ? api.pause([id]) : api.start([id]);
                  case 'open':
                    if (context.mounted) context.push(Routes.details(id));
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The detail line of a queue row: speed, merging percent, why it waits, or its place.
class _Line extends ConsumerWidget {
  const _Line({required this.id, required this.index});
  final int id;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(rowProvider(id))!;
    final p = r.state == DlState.downloading ? ref.watch(progressProvider(id)) : null;
    final cs = Theme.of(context).colorScheme;
    final merging = r.state == DlState.merging;
    final text = switch (r.state) {
      DlState.downloading => [if (p != null) formatSpeed(p.speed), formatTimeLeft(p?.etaSec ?? -1)].where((s) => s.isNotEmpty).join(', '),
      DlState.merging => r.percent < 0 ? 'Merging' : 'Merging \u00b7 ${(r.percent / 10).round()}%',
      DlState.waitingForNetwork => errorFor(r.waitReason == 'offline' ? 'E-01' : 'E-02').message,
      DlState.paused => 'Paused',
      DlState.probing => 'Checking the link',
      DlState.retrying => 'Trying again',
      _ => r.queuePos == 1 ? 'Next' : (r.queuePos == null ? 'Waiting for a free slot' : 'Queued, number ${r.queuePos}'),
    };
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall!.copyWith(color: merging ? context.trawl.merging : cs.onSurfaceVariant),
    );
  }
}
