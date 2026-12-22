import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_icon_button.dart';
import '../../core/motion/motion.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_list.dart';
import '../../shared/widgets/trawl_segmented_control.dart';
import '../add/kit.dart' show kindName, toneKind;
import '../more/page_kit.dart';

/// Counted on the phone by Kotlin, over the last [days] days.
final statsProvider = FutureProvider.autoDispose.family<Stats, int>((ref, days) => ref.watch(systemApiProvider).stats(days));

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

class AnalyticsPage extends ConsumerStatefulWidget {
  const AnalyticsPage({super.key});

  @override
  ConsumerState<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends ConsumerState<AnalyticsPage> {
  var _month = true;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(pageNowProvider);
    final week = ref.watch(statsProvider(7));
    // The month is the calendar month so far.
    final month = ref.watch(statsProvider(now.day));
    final shown = _month ? month : week;
    void reload() => ref.invalidate(statsProvider);

    bool none(Stats? s) => s != null && s.files == 0 && s.failed == 0;
    final failed = week.hasError || month.hasError;
    final empty = none(week.valueOrNull) && none(month.valueOrNull);
    final stats = shown.valueOrNull;
    final weekStats = week.valueOrNull;

    return SubPage(
      title: 'Analytics',
      actions: [
        if (!empty && !failed)
          AppIconButton(icon: Icons.refresh_rounded, semanticLabel: 'Refresh', onPressed: reload),
      ],
      children: [
        if (failed)
          ProblemView(title: 'Couldn\u2019t count your downloads', line: errorFor(null).message, onRetry: reload)
        else if (empty)
          const TrawlEmptyState(
            icon: Icons.bar_chart_rounded,
            title: 'Nothing to count yet',
            description: 'Finish a download and your numbers appear here.',
          )
        else ...[
          TrawlSegmentedControl<bool>(
            values: const [false, true],
            labels: const ['Week', 'Month'],
            selected: _month,
            showCheck: false,
            onSelected: (v) => setState(() => _month = v),
          ),
          const SizedBox(height: TrawlSpace.xl),
          if (stats != null && weekStats != null)
            ..._content(context, stats, weekStats, now)
          else
            const Center(child: CircularProgressIndicator()),
        ],
      ],
    );
  }

  List<Widget> _content(BuildContext context, Stats s, Stats week, DateTime now) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final t = context.trawl;
    final quiet = tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant);
    final total = s.files + s.failed;
    final days = week.days;
    final weekTotal = days.fold(0, (a, b) => a + b);
    final period = _month ? 'in ${_months[now.month - 1]}' : 'in the last 7 days';

    Widget tile(String value, String label) => TrawlCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(child: Text(value, style: _figures(tt.titleLarge!))),
          Text(label, style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant)),
        ],
      ),
    );

    List<Widget> section(String title, Widget child) => [
      const SizedBox(height: TrawlSpace.sectionGap),
      TrawlSectionHeader(title: title),
      TrawlCard(child: child),
    ];

    final kinds = [...s.byKind]..sort((a, b) => b.bytes.compareTo(a.bytes));

    return [
      TrawlCard(
        hero: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(child: Text(formatBytes(s.bytes), style: _figures(tt.displaySmall!))),
            Text('Downloaded $period, ${countWord(s.files, 'file')}', style: quiet),
          ],
        ),
      ),
      const SizedBox(height: TrawlSpace.cardGap),
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TrawlSpace.cardGap,
          children: [
            Expanded(child: tile(formatSpeed(s.avgSpeed), 'Average speed')),
            Expanded(child: tile('${total == 0 ? 0 : (s.files * 100 / total).round()}%', 'Finished, ${s.failed} failed')),
          ],
        ),
      ),
      ...section(
        'This week, ${formatBytes(weekTotal)}',
        _DayBars([
          for (final (i, b) in days.indexed)
            ('MTWTFSS'[now.subtract(Duration(days: days.length - 1 - i)).weekday - 1], b),
        ]),
      ),
      if (kinds.isNotEmpty)
        ...section(
          'By type',
          _Shares([for (final k in kinds) (kindName(k.kind), k.bytes, t.tone(toneKind(k.kind)).viz)]),
        ),
      if (s.topHosts.isNotEmpty)
        ...section('Top sites', _Shares([for (final h in s.topHosts) (h.host, h.bytes, cs.primary)])),
      ...section(
        'Finished and failed',
        Column(
          spacing: TrawlSpace.lg,
          children: [
            ClipRRect(
              borderRadius: TrawlShape.fullR,
              child: SizedBox(
                height: TrawlSpace.lg,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TrawlSpace.xs,
                  children: [
                    if (s.files > 0) Expanded(flex: s.files, child: ColoredBox(color: t.completed)),
                    if (s.failed > 0) Expanded(flex: s.failed, child: ColoredBox(color: cs.error)),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text('${s.files} finished', style: tt.bodyMedium),
                  Text('${s.failed} failed', style: tt.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: TrawlSpace.xl),
      Text('Counted on this phone only. Nothing is sent.', style: quiet),
    ];
  }
}

TextStyle _figures(TextStyle s) => s.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

/// This week, a bar a day with its size on top (board M4). Today is last and full tone.
class _DayBars extends StatelessWidget {
  const _DayBars(this.days);
  final List<(String, int)> days;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final most = days.fold(1, (m, d) => d.$2 > m ? d.$2 : m);
    const gb = 1 << 30;
    // The heading names the unit for gigabytes; smaller weeks say it on each bar.
    String label(int b) => most >= gb ? (b / gb).toStringAsFixed(1) : formatBytes(b);
    const barsHeight = TrawlSpace.xxxl * 3;
    return ChartDrawIn(
      kind: ChartKind.bars,
      count: days.length,
      builder: (context, p) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: TrawlSpace.sm,
        children: [
          for (final (i, (day, bytes)) in days.indexed)
            Expanded(
              child: Semantics(
                label: '$day ${formatBytes(bytes)}',
                excludeSemantics: true,
                child: Column(
                  spacing: TrawlSpace.sm,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label(bytes), style: _figures(tt.labelSmall!)),
                    ),
                    Container(
                      height: barsHeight * p.item(i) * bytes / most,
                      decoration: BoxDecoration(
                        color: i == days.length - 1 ? cs.primary : cs.inversePrimary,
                        borderRadius: BorderRadius.circular(TrawlShape.small),
                      ),
                    ),
                    Text(day, style: tt.labelSmall!.copyWith(color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Name, size and a bar against the largest.
class _Shares extends StatelessWidget {
  const _Shares(this.rows);
  final List<(String, int, Color)> rows;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final most = rows.fold(1, (m, r) => r.$2 > m ? r.$2 : m);
    return Column(
      spacing: TrawlSpace.lg,
      children: [
        for (final (name, bytes, color) in rows)
          MergeSemantics(
            child: Column(
              spacing: TrawlSpace.sm,
              children: [
                Row(
                  spacing: TrawlSpace.md,
                  children: [
                    Expanded(child: Text(name, style: tt.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis)),
                    Text(formatBytes(bytes), style: _figures(tt.labelLarge!)),
                  ],
                ),
                ClipRRect(
                  borderRadius: TrawlShape.fullR,
                  child: LinearProgressIndicator(
                    value: bytes / most,
                    minHeight: TrawlSpace.sm,
                    color: color,
                    backgroundColor: cs.surfaceContainerHighest,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
