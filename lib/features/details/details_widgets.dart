// Pieces of the details page: the state card, its buttons, the sections.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/downloads.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../core/theme/app_theme.dart' as th show FileKind;
import '../../core/utils/locale_font.dart';
import '../../shared/widgets/animated_amount.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/download_bar.dart';
import '../../shared/widgets/file_type_tile.dart' show fileKindIcon;
import '../../shared/widgets/part_map.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart' show group, sectionHeader;

/// 56 dp tile with the kind's tone, radius 16 (the header of every details page).
class BigKindTile extends StatelessWidget {
  const BigKindTile({super.key, required this.kind, this.icon, this.completed = false});
  /// From the row, as the list's tile is, so a download has one icon everywhere.
  final th.FileKind kind;
  final IconData? icon;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    final t = context.trawl;
    final tone = t.tone(kind);
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: completed ? t.completedContainer : tone.bg,
        borderRadius: BorderRadius.circular(TrawlShape.large),
      ),
      child: Icon(icon ?? fileKindIcon(kind), size: 28, color: completed ? t.onCompletedContainer : tone.fg),
    );
  }
}

/// A card as the details boards draw it: 20 radius, 1 dp outline, 20 padding.
class DetailCard extends StatelessWidget {
  const DetailCard({super.key, required this.child, this.spacing = 20});
  final Widget child;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: TrawlShape.cardR,
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Padding(padding: const EdgeInsets.all(TrawlSpace.cardPaddingHero), child: child),
    );
  }
}

/// The big percent, bytes, speed and time left. Rebuilds with each progress event, nothing else does.
class HeroNumbers extends ConsumerWidget {
  const HeroNumbers({super.key, required this.id, this.detail, this.merging = false});
  final int id;

  /// Replaces the "3.7 of 5.9 GB" line (stream pieces, merge bytes).
  final String? Function(DlProgress)? detail;
  final bool merging;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(progressProvider(id));
    final row = ref.watch(rowProvider(id));
    if (p == null || row == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sub = tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant);
    final pct = p.percent < 0 ? null : (p.percent / 10).floor();
    final moving = p.speed > 0;
    final eta = formatTimeLeft(p.etaSec, approx: row.type == DlType.hls || row.type == DlType.dash);
    final right = merging ? 'Merging' : (moving ? formatSpeed(p.speed) : null);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedValueText(
                value: (pct ?? 0).toDouble(),
                text: pct == null ? '\u2013' : '$pct%',
                style: tt.displayMedium!.copyWith(fontWeight: FontWeight.w700, letterSpacing: -1),
              ),
              Text(detail?.call(p) ?? formatPair(p.doneBytes, row.totalBytes), style: sub),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (right != null)
              AnimatedValueText(
                value: p.speed.toDouble(),
                text: right,
                style: tt.titleLarge!.copyWith(color: merging ? context.trawl.merging : cs.primary),
              ),
            if (merging)
              Text('under a minute', style: sub)
            else if (eta.isNotEmpty)
              AnimatedValueText(value: -p.etaSec.toDouble(), text: eta, style: sub),
          ],
        ),
      ],
    );
  }
}

/// One cell per connection, from the details' part list.
List<double> partFractions(List<PartInfo> parts) => [
  for (final p in parts) p.end <= p.start ? 1.0 : (p.done / (p.end - p.start)).clamp(0.0, 1.0),
];

/// "8 parts, 1 finished".
String partsLine(List<double> parts) {
  final done = parts.where((p) => p >= 1).length;
  return '${countWord(parts.length, 'part')}, $done finished';
}

class PartsBlock extends StatelessWidget {
  const PartsBlock({super.key, required this.parts});
  final List<PartInfo> parts;

  @override
  Widget build(BuildContext context) {
    final f = partFractions(parts);
    if (f.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: TrawlSpace.sm,
      children: [
        Semantics(label: partsLine(f), child: ExcludeSemantics(child: PartMap(parts: f))),
        Text(partsLine(f), style: Theme.of(context).textTheme.bodySmall!.copyWith(color: cs.onSurfaceVariant)),
      ],
    );
  }
}

/// Range, percent and speed of each part (HANDOFF rule 17), in file order.
class PartsList extends ConsumerStatefulWidget {
  const PartsList({super.key, required this.parts, required this.running});
  final List<PartInfo> parts;
  final bool running;

  static const int few = 8;

  @override
  ConsumerState<PartsList> createState() => _PartsListState();
}

class _PartsListState extends ConsumerState<PartsList> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final base = Theme.of(context).textTheme.bodyMedium!.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final quiet = base.copyWith(color: cs.onSurfaceVariant);
    final strong = base.copyWith(fontWeight: FontWeight.w600);
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final f = partFractions(widget.parts);

    Widget line(int i) {
      final p = widget.parts[i];
      final done = f[i] >= 1;
      final range = formatRange(p.start, p.end + 1);
      final percent = '${(f[i] * 100).floor()}%';
      final right = done ? 'Done' : (!widget.running ? 'Paused' : (p.speed > 0 ? formatSpeed(p.speed, bits: bits) : 'Waiting'));
      return Semantics(
        label: 'Part ${i + 1}, $range, $percent, $right',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg, vertical: TrawlSpace.sm),
            child: Row(
              spacing: TrawlSpace.md,
              children: [
                ConstrainedBox(constraints: BoxConstraints(minWidth: widget.parts.length > 9 ? 20 : 12), child: Text('${i + 1}', style: strong)),
                Expanded(child: Text(range, style: quiet, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ConstrainedBox(constraints: const BoxConstraints(minWidth: 40), child: Text(percent, style: quiet, textAlign: TextAlign.end)),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 64),
                  child: Text(right, style: strong.copyWith(color: p.speed > 0 && !done ? cs.onSurface : cs.onSurfaceVariant), textAlign: TextAlign.end),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final n = widget.parts.length;
    final shown = _all || n <= PartsList.few ? n : PartsList.few;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sectionHeader('Parts'),
        AnimatedSize(
          duration: TrawlMotion.of(context, TrawlMotion.reflow),
          curve: TrawlMotion.curveEffects,
          alignment: Alignment.topCenter,
          child: group([
            for (var i = 0; i < shown; i++) line(i),
            if (shown < n) TrawlListRow(minHeight: 48, title: 'Show all', onTap: () => setState(() => _all = true)),
          ]),
        ),
      ],
    );
  }
}

/// Blocks for a stream's pieces, squeezed to 48 by the engine.
class PiecesBlock extends StatelessWidget {
  const PiecesBlock({super.key, required this.track});
  final TrackInfo track;

  @override
  Widget build(BuildContext context) {
    final cells = track.cells;
    if (cells.isEmpty) return const SizedBox.shrink();
    final states = [
      for (final c in cells) c >= 100 ? PieceState.done : (c > 0 ? PieceState.active : PieceState.pending),
    ];
    final done = states.where((s) => s == PieceState.done).length;
    final per = (track.piecesTotal / cells.length).round().clamp(1, 1 << 30);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: TrawlSpace.sm,
      children: [
        PiecesMap(pieces: states, semanticLabel: '$done of ${states.length} shown pieces done'),
        Text(
          'Each block is about $per pieces',
          style: Theme.of(context).textTheme.bodySmall!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// Video, audio and subtitles with a check when all their pieces are in (board I7).
class MergeSteps extends StatelessWidget {
  const MergeSteps({super.key, required this.tracks});
  final List<TrackInfo> tracks;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final t = context.trawl;
    return Column(
      spacing: 14,
      children: [
        for (final k in tracks)
          Row(
            spacing: TrawlSpace.md,
            children: [
              Icon(
                switch (k.role) {
                  'audio' => Icons.graphic_eq_rounded,
                  'subtitle' => Icons.subtitles_rounded,
                  _ => Icons.movie_rounded,
                },
                size: 20,
                color: cs.onSurfaceVariant,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      switch (k.role) {
                        'audio' => 'Audio',
                        'subtitle' => 'Subtitles',
                        _ => 'Video',
                      },
                      style: tt.titleSmall,
                    ),
                    Text(
                      k.role == 'subtitle'
                          ? countWord(k.piecesTotal, 'file')
                          : '${formatBytes(k.bytes)}, ${k.piecesDone >= k.piecesTotal ? 'all ${k.piecesTotal}' : '${k.piecesDone} of ${k.piecesTotal}'} pieces',
                      style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (k.piecesDone >= k.piecesTotal) Icon(Icons.check_circle_rounded, size: 20, color: t.completed),
            ],
          ),
      ],
    );
  }
}

/// The state button row of the card: first filled, second tonal, 56 dp, 8 dp apart.
Widget cardButtons(List<(String, IconData?, VoidCallback?)> items, {double height = 56}) => Row(
  spacing: TrawlSpace.sm,
  children: [
    for (final (i, b) in items.indexed)
      Expanded(
        child: AppButton(
          label: b.$1,
          icon: b.$2,
          type: i == 0 ? AppButtonType.primary : AppButtonType.normal,
          height: height,
          onPressed: b.$3,
          fitLabel: true,
        ),
      ),
  ],
);

/// A label and a value on one line, value right-aligned (board sections).
class KV extends StatelessWidget {
  const KV(this.label, this.value, {super.key, this.mono = false, this.copy});
  final String label;
  final String value;
  final bool mono;

  /// A copy button at the end, with this label.
  final VoidCallback? copy;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    if (mono) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(
          spacing: TrawlSpace.xs,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
                  Text(value, style: monoFont(fontSize: 12, height: 18 / 12, color: cs.onSurface)),
                ],
              ),
            ),
            if (copy != null)
              AppIconButton(
                icon: Icons.content_copy_rounded,
                semanticLabel: 'Copy ${label.toLowerCase()}',
                size: 36,
                onPressed: copy,
              ),
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          spacing: 16,
          children: [
            Text(label, style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: tt.titleSmall!.copyWith(fontFeatures: const []),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bar for the failed card: error colour, the bytes so far.
class FailBar extends StatelessWidget {
  const FailBar({super.key, required this.row});
  final DlRow row;

  @override
  Widget build(BuildContext context) => DownloadBar(
    mode: DownloadBarMode.fail,
    value: row.percent < 0 ? null : row.percent / 1000,
    semanticLabel: 'Stopped',
  );
}

/// "7 min 48 s".
String formatDuration(int ms) {
  final s = (ms / 1000).round();
  if (s < 60) return '$s s';
  final m = s ~/ 60;
  if (m < 60) return s % 60 == 0 ? '$m min' : '$m min ${s % 60} s';
  return '${m ~/ 60} h ${m % 60} min';
}
