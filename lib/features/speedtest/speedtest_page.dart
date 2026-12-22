// Speed test (boards M10 to M14). The server is Kotlin's business (decision D16).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/downloads.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/animated_amount.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_bottom_sheet.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart' show copyText, showSheet, sheetButtons;
import '../more/page_kit.dart';
import '../settings/setting_rows.dart' show RowShell;
import 'speed_line.dart';
import 'speedtest_state.dart';

String _netName(String network) => switch (network) {
  'wifi' => 'Wi-Fi',
  'mobile' => 'Mobile data',
  'none' => 'No connection',
  _ => 'Connected',
};

class SpeedTestPage extends ConsumerStatefulWidget {
  const SpeedTestPage({super.key});

  @override
  ConsumerState<SpeedTestPage> createState() => _SpeedTestPageState();
}

class _SpeedTestPageState extends ConsumerState<SpeedTestPage> {
  var _pause = true;

  String? get _network => ref.read(systemStateProvider).valueOrNull?.network;

  Future<void> _start() async {
    final test = ref.read(speedProvider.notifier);
    if (_network == 'none') return test.reset();
    if (_network == 'mobile') {
      final yes = await showSheet<bool>(
        context,
        (c) => TrawlBottomSheet(
          title: 'Test on mobile data?',
          description: 'This can use up to 200\u00a0MB of your data.',
          actions: sheetButtons(
            secondary: 'Cancel',
            onSecondary: () => Navigator.of(c).pop(false),
            primary: 'Start test',
            onPrimary: () => Navigator.of(c).pop(true),
          ),
          child: const SizedBox.shrink(),
        ),
      );
      if (yes != true || !mounted) return;
    }
    await test.start(paused: _pause ? ref.read(tabCountProvider(ListTab.downloading)) : 0);
  }

  @override
  Widget build(BuildContext context) {
    final stage = ref.watch(speedProvider.select((s) => s.stage));
    final network = ref.watch(systemStateProvider.select((s) => s.valueOrNull?.network));
    final offline = network == 'none' && (stage == SpeedStage.ready || stage == SpeedStage.failed);
    final failed = offline || stage == SpeedStage.failed;

    final button = switch (stage) {
      _ when failed => null,
      SpeedStage.running => AppButton(
        label: 'Stop',
        type: AppButtonType.outline,
        fullWidth: true,
        onPressed: () => ref.read(speedProvider.notifier).stop(),
      ),
      SpeedStage.done => AppButton(
        label: 'Test again',
        icon: Icons.refresh_rounded,
        type: AppButtonType.primary,
        fullWidth: true,
        onPressed: _start,
      ),
      _ => AppButton(
        label: 'Start test',
        icon: Icons.play_arrow_rounded,
        type: AppButtonType.primary,
        fullWidth: true,
        onPressed: _start,
      ),
    };

    return SubPage(
      title: 'Speed test',
      actions: [
        if (stage == SpeedStage.done)
          AppIconButton(icon: Icons.copy_rounded, semanticLabel: 'Copy result', onPressed: _copy),
      ],
      bottom: button,
      children: failed
          ? [
              ProblemView(
                icon: offline ? Icons.cloud_off_rounded : Icons.error_outline_rounded,
                title: 'Can\u2019t test right now',
                line: offline ? 'There is no internet connection.' : errorFor(null).message,
                onRetry: _start,
              ),
            ]
          : switch (stage) {
              SpeedStage.running => const [_Reading(), SizedBox(height: TrawlSpace.sectionGap), _Steps(), _PausedNote()],
              SpeedStage.done => const [_Reading(), SizedBox(height: TrawlSpace.cardGap), _Result(), _History()],
              _ => [_ready(context, network ?? ''), const _History()],
            },
    );
  }

  Widget _ready(BuildContext context, String network) {
    final running = ref.watch(tabCountProvider(ListTab.downloading));
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TrawlSpace.sectionGap,
      children: [
        TrawlCard(
          hero: true,
          child: Row(
            spacing: TrawlSpace.lg,
            children: [
              const TrawlIconTile(icon: Icons.speed_rounded, size: TrawlSpace.listItem1),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_netName(network), style: tt.titleMedium),
                    Text(
                      'Takes about 20 seconds and uses up to 200\u00a0MB',
                      style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (running > 0)
          TrawlGroup(
            children: [
              RowShell(
                label: 'Pause downloads during the test',
                line: running == 1 ? '1 is running and would slow it down' : '$running are running and would slow it down',
                onTap: () => setState(() => _pause = !_pause),
                trailing: Switch(value: _pause, onChanged: (v) => setState(() => _pause = v)),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _copy() async {
    final r = ref.read(speedProvider).result!;
    final bits = ref.read(settingProvider('ui.speedUnit')) == 'bits';
    await copyText(
      'Download ${formatSpeed(r.downBps, bits: bits)}, upload ${formatSpeed(r.upBps, bits: bits)}, ping ${r.pingMs} ms',
    );
    if (mounted) showTrawlSnackBar(context, 'Result copied');
  }
}

/// The big number and its line. Rebuilds with every reading, on its own.
class _Reading extends ConsumerWidget {
  const _Reading();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (done, upload, bps, line) = ref.watch(
      speedProvider.select((s) {
        final done = s.stage == SpeedStage.done;
        final upload = !done && s.phase == 'upload';
        return (done, upload, done ? s.downBps : s.bps, s.line);
      }),
    );
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final quiet = tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant);
    final shown = formatSpeed(bps, bits: bits);
    final space = shown.indexOf(' ');
    final label = upload ? 'Upload' : 'Download';
    return TrawlCard(
      hero: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: quiet),
          Semantics(
            label: '$label $shown',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: TrawlSpace.sm,
                children: [
                  AnimatedValueText(
                    value: bps.toDouble(),
                    text: shown.substring(0, space),
                    style: tt.displayMedium!.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(shown.substring(space + 1), style: tt.titleMedium!.copyWith(color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ),
          if (done && !bits) Text('Internet plans call this ${formatSpeed(bps, bits: true)}', style: quiet),
          const SizedBox(height: TrawlSpace.lg),
          SpeedLine(line),
        ],
      ),
    );
  }
}

/// The tick of a finished step and the box of its dots (board SpeedTestRun).
const double _markSize = 20;

class _Steps extends ConsumerWidget {
  const _Steps();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (phase, percent, ping, left) = ref.watch(
      speedProvider.select((s) => (s.phase, (s.fraction.clamp(0, 1) * 100).round(), s.pingMs, s.secondsLeft)),
    );
    final now = speedPhases.indexOf(phase);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return TrawlGroup(
      children: [
        for (final (i, name) in const ['Ping', 'Download', 'Upload'].indexed)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg, vertical: TrawlSpace.md),
              child: Row(
                spacing: TrawlSpace.md,
                children: [
                  // One width for the tick and the dots, so the names line up.
                  SizedBox.square(
                    dimension: _markSize,
                    child: Icon(
                      i < now ? Icons.check_circle_rounded : Icons.circle,
                      size: i < now ? _markSize : TrawlSpace.md,
                      color: i < now ? context.trawl.completed : (i == now ? cs.primary : cs.outline),
                    ),
                  ),
                  Expanded(
                    child: Text(name, style: tt.titleMedium!.copyWith(color: i > now ? cs.onSurfaceVariant : cs.onSurface)),
                  ),
                  Text(
                    i < now
                        ? (i == 0 && ping != null ? '$ping ms' : 'Done')
                        : (i > now ? 'Next' : (left != null ? '${left < 1 ? 1 : left} s left' : '$percent%')),
                    style: tt.bodyMedium!.copyWith(
                      color: cs.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PausedNote extends ConsumerWidget {
  const _PausedNote();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(speedProvider.select((s) => s.paused));
    if (n == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: TrawlSpace.xl),
      child: Text(
        n == 1
            ? '1 download is paused. It carries on after the test.'
            : '$n downloads are paused. They carry on after the test.',
        style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// Upload, ping and how the result compares with real downloads.
class _Result extends ConsumerWidget {
  const _Result();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(speedProvider.select((s) => s.result));
    if (r == null) return const SizedBox.shrink();
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final average = ref.watch(averageSpeedProvider).valueOrNull ?? 0;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    Widget tile(String label, String value) => Expanded(
      child: TrawlCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
            FittedBox(
              child: Text(value, style: tt.titleLarge!.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ],
        ),
      ),
    );
    return Column(
      spacing: TrawlSpace.sectionGap,
      children: [
        Row(
          spacing: TrawlSpace.cardGap,
          children: [tile('Upload', formatSpeed(r.upBps, bits: bits)), tile('Ping', '${r.pingMs} ms')],
        ),
        if (average > 0)
          TrawlCard(
            child: Row(
              spacing: TrawlSpace.lg,
              children: [
                const TrawlIconTile(icon: Icons.download_rounded),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // The number and its unit stay on one line.
                      Text(
                        'Your downloads average ${formatSpeed(average, bits: bits).replaceAll(' ', '\u00a0')}',
                        style: tt.titleMedium,
                      ),
                      Text(
                        r.downBps > average * 1.2
                            ? 'This connection can go faster'
                            : 'Close to what this connection can do',
                        style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _History extends ConsumerWidget {
  const _History();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(speedHistoryProvider);
    final now = ref.watch(pageNowProvider);
    final current = ref.watch(speedProvider.select((s) => s.result?.at));
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    if (history.hasError) {
      return Padding(
        padding: const EdgeInsets.only(top: TrawlSpace.sectionGap),
        child: TrawlInfoLine(text: 'Couldn\u2019t read earlier tests. ${errorFor(null).message}'),
      );
    }
    final List<SpeedResult> rows = [
      for (final r in history.valueOrNull ?? const <SpeedResult>[])
        if (r.at != current) r,
    ]..sort((a, b) => b.at.compareTo(a.at));
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: TrawlSpace.sectionGap),
        const TrawlSectionHeader(title: 'Earlier tests'),
        TrawlGroup(
          children: [
            for (final r in rows.take(10))
              TrawlListRow(
                title: dateTimeLine(r.at, now: now, weekday: true),
                titleLines: 2,
                subtitle: _netName(r.network),
                trailing: Text(
                  formatSpeed(r.downBps, bits: bits),
                  style: Theme.of(context).textTheme.labelLarge!.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
