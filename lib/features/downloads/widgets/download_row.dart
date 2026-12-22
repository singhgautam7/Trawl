import 'dart:async';

import 'package:flutter/material.dart';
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
import '../../torrent/torrent_pill.dart';
import '../downloads_commands.dart';
import '../downloads_state.dart';
import 'item_sheet.dart';
import 'parts_tint.dart';
import 'row_motion.dart';
import 'row_text.dart';

export 'row_text.dart'
    show RowButton, RowText, RowTone, barMode, buttonFor, isSharing, isTorrent, rowDetail, rowName, rowSummary, rowText, toneKind, toneOfKind;

/// One download in a list (board R1): tile, name, bar, words, and one button.
/// Home and Downloads use it. It selects its own row by id, so a progress event
/// rebuilds only [RowBar] and [_RowWords], never this widget.
class DownloadRow extends ConsumerStatefulWidget {
  const DownloadRow({super.key, required this.id});

  final int id;

  /// Counts builds of the row itself, for the test that proves progress doesn't rebuild it.
  @visibleForTesting
  static int debugBuilds = 0;

  static const double minHeight = 96;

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

    void startSelecting() {
      ref.read(selectingProvider.notifier).state = true;
      ref.read(selectedIdsProvider.notifier).state = {id};
    }

    // Long press brings its own haptic from the ink well.
    void toggle() => toggleSelected(ref, id);

    return _Visible(
      id: id,
      child: Semantics(
        selected: selecting ? selected : null,
        child: TrawlInkWell.row(
          onTap: selecting
              ? () {
                  TrawlHaptics.tick();
                  toggle();
                }
              : () => context.push(Routes.details(id)),
          onLongPress: selecting ? toggle : startSelecting,
          child: _RowBody(
            row: r,
            lines: lines,
            compact: compact,
            selecting: selecting,
            selected: selected,
            stays: () => tabMatches(ref.read(listQueryProvider).tab, ref.read(rowProvider(id)) ?? r),
          ),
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
  const _RowBody({required this.row, required this.lines, required this.compact, required this.selecting, required this.selected, required this.stays});
  final DlRow row;
  final int lines;
  final bool compact;
  final bool selecting;
  final bool selected;

  /// Whether a finished row stays in this list.
  final bool Function() stays;

  @override
  Widget build(BuildContext context) => RowFinish(row: row, stays: stays, builder: _build);

  Widget _build(BuildContext context, bool check, bool closing) {
    final mode = closing ? DownloadBarMode.done : barMode(row);
    final top = compact ? TrawlSpace.sm : DownloadRow.top;
    final cs = Theme.of(context).colorScheme;
    final level = TrawlMotion.levelOf(context);
    final fill = level == MotionLevel.off ? Duration.zero : TrawlMotion.fxFast;
    final onFill = selected ? cs.onSecondaryContainer : null;
    final body = ConstrainedBox(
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
              child: AnimatedSwitcher(
                duration: fill,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: level == MotionLevel.expressive
                      ? ScaleTransition(
                          scale: Tween(begin: 0.7, end: 1.0).animate(CurvedAnimation(parent: animation, curve: TrawlMotion.fastCurve.clamped)),
                          child: child,
                        )
                      : child,
                ),
                child: selected
                    ? Container(
                        key: const ValueKey('check'),
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
                        child: Icon(Icons.check_rounded, color: cs.onPrimary, size: 22),
                      )
                    : RowTile(key: const ValueKey('tile'), row: row, check: check),
              ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: top, bottom: compact ? TrawlSpace.sm : TrawlSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(rowName(row), maxLines: lines, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall!.copyWith(color: onFill)),
                    BarSlot(
                      child: mode == null
                          ? null
                          : Padding(padding: const EdgeInsets.only(top: _gap), child: RowBar(row: row, mode: mode)),
                    ),
                    Padding(padding: const EdgeInsets.only(top: _gap), child: _RowWords(row: row, color: onFill)),
                    if (isTorrent(row)) const Padding(padding: EdgeInsets.only(top: _gap), child: TorrentPill()),
                  ],
                ),
              ),
            ),
            // While selecting the buttons go but keep their space, so nothing moves.
            IgnorePointer(
              ignoring: selecting,
              child: ExcludeSemantics(
                excluding: selecting,
                child: AnimatedOpacity(
                  opacity: selecting ? 0 : 1,
                  duration: fill,
                  curve: TrawlMotion.curveEffects,
                  child: SizedBox(
              width: 56,
              child: Padding(
                padding: const EdgeInsets.only(bottom: TrawlSpace.xs),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Consumer(
                      builder: (context, ref, _) => AppIconButton(
                        icon: Icons.more_vert_rounded,
                        semanticLabel: 'More actions',
                        size: 36,
                        onTint: ref.watch(tintedProvider(row.id)),
                        animateColor: true,
                        onPressed: () => showItemSheet(context, row.id),
                      ),
                    ),
                    _StateAction(row: row),
                  ],
                ),
              ),
            ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Stack(
      children: [
        // The tint would muddy the selected fill.
        Positioned.fill(child: selected ? const SizedBox.shrink() : PartsTint(row: row)),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(TrawlInkWell.rowInset),
            child: AnimatedContainer(
              duration: fill,
              curve: TrawlMotion.curveEffects,
              decoration: BoxDecoration(
                color: selected ? cs.secondaryContainer : cs.secondaryContainer.withValues(alpha: 0),
                borderRadius: TrawlShape.largeR,
              ),
            ),
          ),
        ),
        body,
      ],
    );
  }
}

const double _gap = 6;

/// A download that finishes on screen: one light haptic, the bar closes into the tile
/// ([closing]) and a check shows ([check]). The check stays while the row leaves, or
/// gives way to the type again where the row stays.
class RowFinish extends StatefulWidget {
  const RowFinish({super.key, required this.row, required this.stays, required this.builder});
  final DlRow row;
  final bool Function() stays;
  final Widget Function(BuildContext context, bool check, bool closing) builder;

  @override
  State<RowFinish> createState() => _RowFinishState();
}

class _RowFinishState extends State<RowFinish> {
  bool _check = false;
  bool _closing = false;
  Timer? _close;
  Timer? _hold;

  @override
  void didUpdateWidget(RowFinish old) {
    super.didUpdateWidget(old);
    if (old.row.state == widget.row.state) return;
    _stop();
    if (widget.row.state != DlState.completed || !rowOnScreen(context)) return;
    TrawlHaptics.confirm(); // at most one per 50 ms, so rows finishing together buzz once
    final level = TrawlMotion.levelOf(context);
    if (level == MotionLevel.off) return;
    _check = true;
    _closing = level == MotionLevel.expressive && barMode(old.row) != null;
    if (_closing) _close = Timer(TrawlMotion.defaultCurve.settle, () => setState(() => _closing = false));
    _hold = Timer(TrawlMotion.finishHold, () {
      if (widget.stays()) setState(() => _check = false);
    });
  }

  void _stop() {
    _close?.cancel();
    _hold?.cancel();
    _check = _closing = false;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _check, _closing);
}

/// The tile of a row, which turns into a check when [check] is set.
class RowTile extends StatelessWidget {
  const RowTile({super.key, required this.row, required this.check});
  final DlRow row;
  final bool check;

  @override
  Widget build(BuildContext context) {
    final level = TrawlMotion.levelOf(context);
    final expressive = level == MotionLevel.expressive;
    return RowSwap(
      tag: check,
      duration: switch (level) {
        MotionLevel.expressive => TrawlMotion.defaultCurve.settle,
        MotionLevel.subtle => TrawlMotion.fxFast,
        MotionLevel.off => null,
      },
      grow: expressive,
      // The check comes in round, as the bar's end, and squares off into the tile.
      child: check && expressive
          ? TweenAnimationBuilder<double>(
              tween: Tween(begin: TrawlShape.largeIncreased, end: TrawlShape.medium),
              duration: TrawlMotion.defaultCurve.settle,
              curve: TrawlMotion.curveEffects,
              builder: (context, radius, _) => FileTypeTile(kind: toneKind(row), done: true, radius: radius),
            )
          : FileTypeTile(kind: toneKind(row), done: check),
    );
  }
}

/// The bar of a row. It alone follows the byte counter, and it animates its own changes.
class RowBar extends ConsumerWidget {
  const RowBar({super.key, required this.row, required this.mode});
  final DlRow row;
  final DownloadBarMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(progressProvider(row.id));
    final pct = p?.percent ?? row.percent;
    // A sharing torrent fills toward its ratio limit; with no limit the bar is full.
    final live = p?.torrent ?? row.torrent;
    final value = mode == DownloadBarMode.seed && live != null
        ? (live.seedRatio > 0 ? live.ratio / live.seedRatio : 1.0)
        : (pct < 0 ? null : pct / 1000);
    return DownloadBar(
      mode: mode,
      value: value?.clamp(0.0, 1.0),
      semanticLabel: mode == DownloadBarMode.seed ? 'Sharing ${rowName(row)}' : 'Progress of ${rowName(row)}',
    );
  }
}

/// How long the words of a row take to cross-fade when its state changes.
Duration? wordsSwapTime(BuildContext context) =>
    TrawlMotion.levelOf(context) == MotionLevel.off ? null : TrawlMotion.fxFast;

/// The words under the bar. A retry countdown ticks once a second.
class _RowWords extends ConsumerStatefulWidget {
  const _RowWords({required this.row, this.color});
  final DlRow row;

  /// Over a selected row's fill, in place of the tone and the speed colour.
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
    final p = ref.watch(progressProvider(r.id)) ?? DlProgress(id: r.id, doneBytes: r.doneBytes, speed: r.speed, etaSec: r.etaSec, percent: r.percent, fill: r.fill);
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final progress = (ref.watch(settingProvider('ui.progressText')) as String?) ?? 'both';
    final t = rowText(r, p, bits: bits, progress: progress);
    final style = _small(context);
    final color = widget.color ?? _tone(context, t.tone);
    final quiet = (r.state == DlState.completed && !isSharing(r)) || r.state == DlState.queued || r.state == DlState.scheduled;
    final detail = quiet ? rowDetail(r, p) : null;
    return RowSwap(
      tag: (r.state, isSharing(r), isQuiet(r)),
      duration: wordsSwapTime(context),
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
              style: style.copyWith(
                // The tint takes contrast from the primary.
                color: widget.color ?? (isTinted(r, p.fill) ? Theme.of(context).colorScheme.secondary : Theme.of(context).colorScheme.primary),
                fontWeight: FontWeight.w600,
              ),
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
      RowButton.pause => Consumer(
        builder: (context, ref, _) => StateButton(
          kind: StateButtonKind.pause,
          onTint: ref.watch(tintedProvider(id)),
          onPressed: () => cmd.pause([id]),
        ),
      ),
      RowButton.resume => StateButton(kind: StateButtonKind.resume, onPressed: () => cmd.start([id])),
      RowButton.open => StateButton(kind: StateButtonKind.open, onPressed: () => cmd.open(id)),
      RowButton.stopSharing => tonal(Icons.stop_rounded, 'Stop sharing', () => cmd.stopSharing(id)),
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
