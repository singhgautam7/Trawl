import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/channel/api.g.dart' hide FileKind;
import '../../../core/data/downloads.dart';
import '../../../core/data/visibility.dart';
import '../../../core/motion/motion.dart';
import '../../../core/settings/settings_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/animated_amount.dart';
import '../../../shared/widgets/app_icon_button.dart';
import '../../../shared/widgets/download_bar.dart';
import '../../../shared/widgets/file_type_tile.dart';
import '../../../shared/widgets/state_button.dart';
import '../../../shared/widgets/trawl_ink_well.dart';
import '../../details/fix_sheet.dart';
import '../downloads_commands.dart';
import '../downloads_state.dart';
import 'item_sheet.dart';
import 'row_motion.dart';
import 'row_text.dart';

export 'row_text.dart' show RowButton, RowText, RowTone, barMode, buttonFor, rowDetail, rowSummary, rowText, toneKind, toneOfKind;

/// One download in a list (board R1): tile, name, bar, words, and one button.
/// Home and Downloads use it. It selects its own row by id, so a progress event
/// rebuilds only [_RowBar] and [_RowWords], never this widget.
class DownloadRow extends ConsumerStatefulWidget {
  const DownloadRow({super.key, required this.id});

  final int id;

  /// Counts builds of the row itself, for the test that proves progress doesn't rebuild it.
  @visibleForTesting
  static int debugBuilds = 0;

  static const double minHeight = 96;
  static const double selectMinHeight = 72;

  /// Space above the tile and the title, the same in every state.
  static const double top = 14;

  @override
  ConsumerState<DownloadRow> createState() => _DownloadRowState();
}

class _DownloadRowState extends ConsumerState<DownloadRow> {
  /// Keeps drawing a removed row while it leaves the list.
  DlRow? _last;

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    assert(() {
      DownloadRow.debugBuilds++;
      return true;
    }());
    final r = ref.watch(rowProvider(id)) ?? _last;
    if (r == null) return const SizedBox.shrink();
    _last = r;
    final selecting = ref.watch(selectingProvider);
    final selected = selecting && ref.watch(selectedIdsProvider.select((s) => s.contains(id)));
    final lines = (ref.watch(settingProvider('ui.nameLines')) as int?) ?? 2;
    final compact = ref.watch(settingProvider('ui.density')) == 'compact';

    void toggle() {
      final s = ref.read(selectedIdsProvider);
      ref.read(selectedIdsProvider.notifier).state = s.contains(id) ? ({...s}..remove(id)) : {...s, id};
    }

    void startSelecting() {
      HapticFeedback.selectionClick();
      ref.read(selectingProvider.notifier).state = true;
      ref.read(selectedIdsProvider.notifier).state = {id};
    }

    return _Visible(
      id: id,
      child: TrawlInkWell.row(
        onTap: selecting ? toggle : () => context.push(Routes.details(id)),
        onLongPress: selecting ? null : startSelecting,
        child: selecting
            ? _SelectBody(row: r, selected: selected, lines: lines)
            : _RowBody(
                row: r,
                lines: lines,
                compact: compact,
                stays: () => tabMatches(ref.read(listQueryProvider).tab, ref.read(rowProvider(id)) ?? r),
              ),
      ),
    );
  }
}

/// Tells Kotlin which rows are on screen.
class _Visible extends ConsumerStatefulWidget {
  const _Visible({required this.id, required this.child});
  final int id;
  final Widget child;

  @override
  ConsumerState<_Visible> createState() => _VisibleState();
}

class _VisibleState extends ConsumerState<_Visible> {
  late final VisibilityReporter _reporter = ref.read(visibilityProvider);

  @override
  void initState() {
    super.initState();
    _reporter.show(widget.id);
  }

  @override
  void dispose() {
    _reporter.hide(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

TextStyle _small(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall!.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

Color _tone(BuildContext context, RowTone t) {
  final cs = Theme.of(context).colorScheme;
  return switch (t) {
    RowTone.neutral => cs.onSurfaceVariant,
    RowTone.warning => context.trawlWarning.color,
    RowTone.merging => context.trawl.merging,
    RowTone.completed => context.trawl.completed,
    RowTone.error => cs.error,
  };
}

class _RowBody extends StatelessWidget {
  const _RowBody({required this.row, required this.lines, required this.compact, required this.stays});
  final DlRow row;
  final int lines;
  final bool compact;

  /// Whether a finished row stays in this list.
  final bool Function() stays;

  @override
  Widget build(BuildContext context) {
    final mode = barMode(row);
    final top = compact ? TrawlSpace.sm : DownloadRow.top;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DownloadRow.minHeight),
      child: Padding(
        padding: const EdgeInsets.only(left: TrawlSpace.lg, right: TrawlSpace.xs),
        // Everything hangs from the top, so nothing moves when the state changes.
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: TrawlSpace.md,
          children: [
            Padding(
              padding: EdgeInsets.only(top: top, bottom: top),
              child: _Tile(row: row, stays: stays),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: top, bottom: compact ? TrawlSpace.sm : TrawlSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.name, maxLines: lines, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                    BarSlot(
                      child: mode == null
                          ? null
                          : Padding(padding: const EdgeInsets.only(top: _gap), child: _RowBar(row: row, mode: mode)),
                    ),
                    Padding(padding: const EdgeInsets.only(top: _gap), child: _RowWords(row: row)),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 56,
              child: Padding(
                padding: const EdgeInsets.only(bottom: TrawlSpace.xs),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIconButton(
                      icon: Icons.more_vert_rounded,
                      semanticLabel: 'More actions',
                      size: 36,
                      onPressed: () => showItemSheet(context, row.id),
                    ),
                    _StateAction(row: row),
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

const double _gap = 6;

/// The tile. A download that finishes here gets one light haptic and a check, which
/// stays while the row leaves, or gives way to the type again where the row stays.
class _Tile extends StatefulWidget {
  const _Tile({required this.row, required this.stays});
  final DlRow row;
  final bool Function() stays;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _check = false;
  Timer? _hold;

  @override
  void didUpdateWidget(_Tile old) {
    super.didUpdateWidget(old);
    if (old.row.state == widget.row.state) return;
    _hold?.cancel();
    _check = false;
    if (widget.row.state != DlState.completed || !rowOnScreen(context)) return;
    TrawlHaptics.confirm(); // at most one per 50 ms, so rows finishing together buzz once
    if (TrawlMotion.levelOf(context) == MotionLevel.off) return;
    _check = true;
    _hold = Timer(finishHold, () {
      if (widget.stays()) setState(() => _check = false);
    });
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final level = TrawlMotion.levelOf(context);
    final expressive = level == MotionLevel.expressive;
    return RowSwap(
      tag: _check,
      duration: switch (level) {
        MotionLevel.expressive => TrawlMotion.defaultCurve.settle,
        MotionLevel.subtle => TrawlMotion.fxFast,
        MotionLevel.off => null,
      },
      grow: expressive,
      child: FileTypeTile(kind: toneKind(widget.row), icon: _check ? Icons.check_rounded : null),
    );
  }
}

class _SelectBody extends StatelessWidget {
  const _SelectBody({required this.row, required this.selected, required this.lines});
  final DlRow row;
  final bool selected;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: selected ? cs.secondaryContainer : Colors.transparent),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DownloadRow.selectMinHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg, vertical: TrawlSpace.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: TrawlSpace.md,
            children: [
              if (selected)
                Semantics(
                  selected: true,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: cs.primary, borderRadius: TrawlShape.mediumR),
                    child: Icon(Icons.check_rounded, color: cs.onPrimary, size: 20),
                  ),
                )
              else
                FileTypeTile(kind: toneKind(row)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.name, maxLines: lines, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                    _RowWords(row: row, short: true, color: selected ? cs.onSecondaryContainer : null),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar. It alone follows the byte counter.
class _RowBar extends ConsumerWidget {
  const _RowBar({required this.row, required this.mode});
  final DlRow row;
  final DownloadBarMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(progressProvider(row.id));
    final pct = p?.percent ?? row.percent;
    final level = TrawlMotion.levelOf(context);
    // A new mode fades over the old one: the colour changes, a paused wave settles, and a
    // merge starts its own bar from zero.
    return RowSwap(
      tag: mode,
      duration: switch (level) {
        MotionLevel.expressive => TrawlMotion.fxDefault,
        MotionLevel.subtle => mode == DownloadBarMode.fail || mode == DownloadBarMode.merge ? TrawlMotion.fxDefault : TrawlMotion.fxFast,
        MotionLevel.off => mode == DownloadBarMode.wait || mode == DownloadBarMode.down ? TrawlMotion.fxInstant : null,
      },
      child: DownloadBar(
        mode: mode,
        value: pct < 0 ? null : (pct / 1000).clamp(0.0, 1.0),
        semanticLabel: 'Progress of ${row.name}',
      ),
    );
  }
}

/// The words under the bar. A retry countdown ticks once a second.
class _RowWords extends ConsumerStatefulWidget {
  const _RowWords({required this.row, this.short = false, this.color});
  final DlRow row;

  /// Selection mode: the first line only, without the speed.
  final bool short;
  final Color? color;

  @override
  ConsumerState<_RowWords> createState() => _RowWordsState();
}

class _RowWordsState extends ConsumerState<_RowWords> {
  Timer? _tick;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final counting = widget.row.state == DlState.retrying && widget.row.retryAt != null;
    if (counting && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    } else if (!counting) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final p = ref.watch(progressProvider(r.id)) ?? DlProgress(id: r.id, doneBytes: r.doneBytes, speed: r.speed, etaSec: r.etaSec, percent: r.percent);
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final progress = (ref.watch(settingProvider('ui.progressText')) as String?) ?? 'both';
    final t = rowText(r, p, bits: bits, progress: progress);
    final style = _small(context);
    final color = widget.color ?? _tone(context, t.tone);
    if (widget.short) {
      return Text(t.text.replaceAll('\n', ' · '), style: style.copyWith(color: color), maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    final quiet = r.state == DlState.completed || r.state == DlState.queued || r.state == DlState.scheduled;
    final detail = quiet ? rowDetail(r, p) : null;
    final level = TrawlMotion.levelOf(context);
    return RowSwap(
      tag: r.state,
      duration: level == MotionLevel.off ? null : TrawlMotion.fxFast,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (detail != null) ...[
            for (final (i, line) in detail.indexed)
              // The site is cut short rather than wrapped.
              (r.state == DlState.completed ? i == 0 : i == 1)
                  ? Text(line, style: style.copyWith(color: color), maxLines: 1, overflow: TextOverflow.ellipsis)
                  : Text(line, style: style.copyWith(color: color)),
          ] else
            Text(t.text, style: style.copyWith(color: color)),
          if (t.speed != null)
            AnimatedValueText(
              value: p.speed.toDouble(),
              text: t.speed!,
              style: style.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600),
            ),
        ],
      ),
    );
  }
}

/// The state button. Pause, Resume, Fix and Open are the shared [StateButton].
class _StateAction extends StatefulWidget {
  const _StateAction({required this.row});
  final DlRow row;

  @override
  State<_StateAction> createState() => _StateActionState();
}

class _StateActionState extends State<_StateAction> {
  /// The row has just come to need Fix.
  bool _slide = false;

  @override
  void didUpdateWidget(_StateAction old) {
    super.didUpdateWidget(old);
    final fix = buttonFor(widget.row) == RowButton.fix;
    if (!fix) {
      _slide = false;
    } else if (buttonFor(old.row) != RowButton.fix) {
      _slide = TrawlMotion.levelOf(context) != MotionLevel.off && rowOnScreen(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final id = row.id;
    final cmd = DownloadCommands(context);
    Widget tonal(IconData icon, String label, VoidCallback onTap) => AppIconButton(
      icon: icon,
      semanticLabel: label,
      kind: AppIconButtonKind.tonal,
      animateColor: true,
      onPressed: onTap,
    );
    final button = switch (buttonFor(row)) {
      RowButton.none => const SizedBox(height: TrawlSpace.tapTarget),
      RowButton.cancel => AppIconButton(
        icon: Icons.close_rounded,
        semanticLabel: 'Cancel',
        onPressed: () => cmd.removeWithUndo([id], deleteFile: false),
      ),
      RowButton.pause => StateButton(kind: StateButtonKind.pause, onPressed: () => cmd.pause([id])),
      RowButton.resume => StateButton(kind: StateButtonKind.resume, onPressed: () => cmd.start([id])),
      RowButton.open => StateButton(kind: StateButtonKind.open, onPressed: () => cmd.open(id)),
      RowButton.fix => StateButton(kind: StateButtonKind.fix, onPressed: () => showFixSheet(context, id)),
      RowButton.startNow => tonal(Icons.play_arrow_rounded, 'Start now', () => cmd.start([id])),
      RowButton.retryNow => tonal(Icons.refresh_rounded, 'Retry now', () => cmd.start([id])),
      RowButton.retry => tonal(Icons.refresh_rounded, 'Retry', () => cmd.fix(id, FixAction.retry)),
    };
    if (!_slide) return button;
    // Fix slides in from 16 dp away; at Subtle it only fades.
    final subtle = TrawlMotion.levelOf(context) == MotionLevel.subtle;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: subtle ? TrawlMotion.fxFast : TrawlMotion.defaultCurve.settle,
      curve: subtle ? TrawlMotion.curveEffects : TrawlMotion.defaultCurve,
      child: button,
      builder: (context, away, child) => Opacity(
        opacity: (1 - away).clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(subtle ? 0 : away * TrawlSpace.lg, 0), child: child),
      ),
    );
  }
}
