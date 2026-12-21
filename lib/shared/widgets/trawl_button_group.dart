import 'package:flutter/material.dart';

import '../../core/motion/animated_weight.dart';
import '../../core/motion/trawl_haptics.dart';
import '../../core/motion/motion_level.dart';
import '../../core/motion/spring_curve.dart';
import '../../core/theme/app_theme.dart';
import 'trawl_ink_well.dart';

/// One choice of a [TrawlButtonGroup].
class TrawlButtonOption<T> {
  const TrawlButtonOption({
    required this.value,
    required this.label,
    this.icon,
    this.selectedIcon,
    this.selectedFill,
    this.onSelectedFill,
  });
  final T value;
  final String label;
  final IconData? icon;

  /// Icon shown while selected (v7.1.0: filled; [icon] is the outlined one).
  /// The two cross-fade on fx.fast. Null: [icon] in both states.
  final IconData? selectedIcon;

  /// Selected colours for an option with its own intent (income / expense);
  /// default primary / onPrimary.
  final Color? selectedFill;
  final Color? onSelectedFill;
}

/// Single-choice selector with the v7.0.0 button-group motion; every
/// single-choice selector (type pickers, Week / Month / Year, theme mode)
/// uses it. Standard M3 Expressive group: pills with 8 dp gaps.
///
/// Expressive: the pressed item widens 15 % and its neighbours squeeze so the
/// total width holds (springFast down, springDefault up), corners go to 8 dp;
/// the selected item has 12 dp corners, secondaryContainer fill (fx.fast), a
/// check that grows 0 to 18 dp on springStandard and a label that goes
/// 600 to 700 (variable weight, fx.default). Subtle: no widening or corner
/// morph, fill and weight only. Off: no movement. Selecting plays the tick
/// haptic. [expand] false hugs the content.
class TrawlButtonGroup<T> extends StatefulWidget {
  const TrawlButtonGroup({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
    this.height = 40,
    this.showCheck = true,
    this.expand = true,
    this.iconSize = 18,
    this.collapseToIcons = false,
  }) : assert(options.length > 0);

  final List<TrawlButtonOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final double height;

  /// Draw the check on the selected item (skip it for 4+ options).
  final bool showCheck;
  final bool expand;
  final double iconSize;

  /// v7.1.0 fit rule (type selector). Measure: when any pill's icon + label
  /// + 12 dp each side does not fit its share of the row, the unselected
  /// pills become icon-only (height + 8 wide, label kept in semantics and a
  /// long-press tooltip) and the selected one keeps icon and full label. The
  /// width change plays on spring.default (subtle: spring.subtle; off: none).
  /// Needs [expand] and options with an [TrawlButtonOption.icon].
  final bool collapseToIcons;

  @override
  State<TrawlButtonGroup<T>> createState() => _TrawlButtonGroupState<T>();
}

class _TrawlButtonGroupState<T> extends State<TrawlButtonGroup<T>>
    with TickerProviderStateMixin { // two controllers: press (_c) + width (_wc)
  static const double _gap = 8;
  // Side padding: 12, or 6 for the type selector's icon pills (v71.A1 spec).
  double get _hPad => widget.collapseToIcons ? 6 : 12;
  final ValueNotifier<double> _v = ValueNotifier(0);
  AnimationController? _c;
  int _pressed = -1; // stays set during the release so widths ease back
  bool _down = false;
  Offset? _downAt;

  // Collapsed layout (collapseToIcons): per-pill "expanded" share, 1 for the
  // selected pill and 0 for the others, eased from _eFrom to _eTo by _wv.
  final ValueNotifier<double> _wv = ValueNotifier(1);
  AnimationController? _wc;
  late List<double> _eFrom = _oneHot(_selIndex);
  late List<double> _eTo = _eFrom;
  double? _fitW, _fitScale;
  bool _fitTight = false;

  int get _selIndex =>
      widget.options.indexWhere((o) => o.value == widget.selected);

  List<double> _oneHot(int k) =>
      [for (var i = 0; i < widget.options.length; i++) i == k ? 1.0 : 0.0];

  @override
  void didUpdateWidget(TrawlButtonGroup<T> old) {
    super.didUpdateWidget(old);
    if (!widget.collapseToIcons || old.selected == widget.selected) return;
    final p = _wv.value;
    _eFrom = [for (var i = 0; i < _eTo.length; i++) _eFrom[i] + (_eTo[i] - _eFrom[i]) * p];
    _eTo = _oneHot(_selIndex);
    final level = TrawlMotion.levelOf(context);
    final c = _wc ??= AnimationController.unbounded(vsync: this)
      ..addListener(() => _wv.value = _wc!.value);
    c.value = 0;
    if (level == MotionLevel.off) {
      c.value = 1;
    } else {
      c.springTo(1, TrawlMotion.spatial(level, TrawlMotion.springDefault));
    }
  }

  bool _measureTight(double maxWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(14);
    if (_fitW == maxWidth && _fitScale == scale) return _fitTight;
    final base = Theme.of(context).textTheme.labelLarge!;
    final n = widget.options.length;
    final share = (maxWidth - _gap * (n - 1)) / n;
    var tight = false;
    for (final o in widget.options) {
      final tp = TextPainter(
        text: TextSpan(text: o.label, style: TrawlMotion.weightStyle(base, 700)),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final need = tp.width + 2 * _hPad + (o.icon != null ? widget.iconSize + 6 : 0);
      tp.dispose();
      if (need > share) tight = true;
    }
    _fitW = maxWidth;
    _fitScale = scale;
    return _fitTight = tight;
  }

  AnimationController get _ctrl => _c ??= AnimationController.unbounded(vsync: this)
    ..addListener(() => _v.value = _c!.value);

  @override
  void dispose() {
    _c?.dispose();
    _wc?.dispose();
    _v.dispose();
    _wv.dispose();
    super.dispose();
  }

  void _press(int i, PointerDownEvent e) {
    if (!widget.enabled) return;
    setState(() {
      _pressed = i;
      _down = true;
    });
    _downAt = e.position;
    if (TrawlMotion.levelOf(context) == MotionLevel.expressive) {
      _ctrl.springTo(1, TrawlMotion.springFast);
    }
  }

  void _release([PointerEvent? e]) {
    if (!_down) return;
    setState(() => _down = false);
    _downAt = null;
    if (TrawlMotion.levelOf(context) == MotionLevel.expressive) {
      _ctrl.springTo(0, TrawlMotion.springDefault);
    }
  }

  void _select(T v) {
    if (!widget.enabled || v == widget.selected) return;
    TrawlHaptics.tick();
    widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final level = TrawlMotion.levelOf(context);
    final n = widget.options.length;
    final expressive = level == MotionLevel.expressive;
    final checkCurve = TrawlMotion.spatialCurve(level, TrawlMotion.standardCurve);

    Widget item(int i, double flex, {double? width, double e = 1}) {
      final o = widget.options[i];
      // Collapsed layout: this pill is a fixed width; the label stays only
      // while the pill is (or is still shrinking from being) the wide one.
      final collapsed = width != null;
      final showLabel = !collapsed || e > 0.02;
      final sel = o.value == widget.selected;
      final isPressed = _down && _pressed == i;
      // Selected is primary / onPrimary, not the design's secondaryContainer:
      // secondaryContainer sits about 1.1:1 against the unselected pills in
      // most themes (Pure black included), so only the check told them
      // apart. Disabled (a locked type on Edit) stays readable: no 38 % dim
      // of the whole group, the others just use the muted label colour.
      // Guarded by test/core/theme/v7_contrast_test.dart.
      final fill = sel ? (o.selectedFill ?? cs.primary) : cs.surfaceContainerHighest;
      final fg = sel
          ? (o.onSelectedFill ?? cs.onPrimary)
          : (widget.enabled ? cs.onSurface : cs.onSurfaceVariant);
      final restR = sel ? 12.0 : widget.height / 2;
      Widget content({bool flexLabel = true}) {
        final icon = o.icon;
        final label = AnimatedWeight(
          o.label,
          isActive: sel || isPressed,
          rest: 600,
          active: 700,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg),
        );
        return Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.showCheck)
              TweenAnimationBuilder<double>(
                tween: Tween(end: sel ? 1 : 0),
                duration: level == MotionLevel.off ? Duration.zero : checkCurve.settle,
                curve: checkCurve.clamped,
                builder: (context, k, child) => ClipRect(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: k,
                    child: Opacity(opacity: k, child: child),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(Icons.check_rounded, size: 18, color: fg),
                ),
              ),
            if (icon != null) ...[
              if (o.selectedIcon == null)
                Icon(icon, size: widget.iconSize, color: fg)
              else
                AnimatedSwitcher(
                  duration: level == MotionLevel.off ? Duration.zero : TrawlMotion.fxFast,
                  switchInCurve: TrawlMotion.curveEffects,
                  switchOutCurve: TrawlMotion.curveEffects,
                  child: Icon(sel ? o.selectedIcon : icon,
                      key: ValueKey(sel), size: widget.iconSize, color: fg),
                ),
              if (showLabel) const SizedBox(width: 6),
            ],
            if (showLabel) (flexLabel ? Flexible(child: label) : label),
          ],
        );
      }

      Widget pill = Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) => _press(i, e),
          onPointerMove: (e) {
            final d = _downAt;
            if (d != null && (e.position - d).distance > 18) _release();
          },
          onPointerUp: _release,
          onPointerCancel: _release,
          child: Semantics(
            button: true,
            selected: sel,
            inMutuallyExclusiveGroup: true,
            enabled: widget.enabled,
            label: o.label,
            excludeSemantics: true,
            onTap: () => _select(o.value),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: restR),
              duration: level == MotionLevel.off ? Duration.zero : TrawlMotion.fxFast,
              curve: TrawlMotion.curveEffects,
              builder: (context, rest, _) => AnimatedBuilder(
                animation: _v,
                builder: (context, _) {
                  final pr = (expressive && _pressed == i) ? _v.value : 0.0;
                  final r = (rest + (8 - rest) * pr).clamp(0.0, 999.0);
                  return TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: fill),
                    duration:
                        level == MotionLevel.off ? TrawlMotion.fxInstant : TrawlMotion.fxFast,
                    curve: TrawlMotion.curveEffects,
                    builder: (context, color, _) => Material(
                      color: color,
                      animationDuration: Duration.zero,
                      borderRadius: BorderRadius.circular(r),
                      clipBehavior: Clip.antiAlias,
                      child: TrawlInkWell(
                        onTap: widget.enabled ? () => _select(o.value) : null,
                        child: SizedBox(
                          height: widget.height,
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: _hPad),
                            child: collapsed
                                ? ClipRect(
                                    child: OverflowBox(
                                      minWidth: 0,
                                      maxWidth: double.infinity,
                                      child: content(flexLabel: false),
                                    ),
                                  )
                                : content(),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      );
      if (collapsed && !sel && e < 0.5) {
        pill = Tooltip(message: o.label, excludeFromSemantics: true, child: pill);
      }
      return collapsed
          ? SizedBox(width: width, child: pill)
          : Flexible(
              flex: (flex * 1000).round().clamp(1, 1 << 30),
              fit: widget.expand ? FlexFit.tight : FlexFit.loose,
              child: pill,
            );
    }

    Widget group = AnimatedBuilder(
      animation: _v,
      builder: (context, _) {
        // Pressed item: 1 + .15v of its share; the rest split what is left.
        final grow = expressive && _pressed >= 0 && n > 1
            ? 1 + TrawlMotion.buttonGroupWiden * _v.value
            : 1.0;
        final other = n > 1 ? (n - grow) / (n - 1) : 1.0;
        return Row(
          mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(width: _gap),
              item(i, i == _pressed ? grow : other),
            ],
          ],
        );
      },
    );
    if (widget.collapseToIcons && widget.expand) {
      final plain = group;
      group = LayoutBuilder(
        builder: (context, box) {
          if (!_measureTight(box.maxWidth)) return plain;
          final cw = widget.height + 8;
          final extra = (box.maxWidth - _gap * (n - 1) - cw * n).clamp(0.0, double.infinity);
          return AnimatedBuilder(
            animation: _wv,
            builder: (context, _) {
              final p = _wv.value;
              return Row(
                children: [
                  for (var i = 0; i < n; i++) ...[
                    if (i > 0) const SizedBox(width: _gap),
                    Builder(builder: (context) {
                      final e = _eFrom[i] + (_eTo[i] - _eFrom[i]) * p;
                      return item(i, 1, width: (cw + e * extra).clamp(0.0, double.infinity), e: e);
                    }),
                  ],
                ],
              );
            },
          );
        },
      );
    }
    return widget.expand ? group : IntrinsicWidth(child: group);
  }
}
