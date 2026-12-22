import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/data/events.dart';
import '../../core/motion/motion.dart';
import '../../core/settings/setting_def.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/trawl_ink_well.dart';
import '../../shared/widgets/trawl_segmented_control.dart';
import 'setting_actions.dart';
import 'setting_sheets.dart';
import 'settings_model.dart';

/// How faded a row is while another setting turns it off (HANDOFF section 6, rule 9).
const disabledOpacity = 0.45;

/// One setting, whatever its type. Watches its own key and the one it depends on.
///
/// [match] and [onOpen] are the search form: the matched words are marked, the
/// line says which page, and a tap opens it. Switches still switch.
class SettingRow extends ConsumerWidget {
  const SettingRow(this.def, {super.key, this.match = '', this.line, this.onOpen, this.apply});

  final SettingDef def;
  final String match;
  final String? line;
  final VoidCallback? onOpen;

  /// Replaces the plain write (the theme page reveals the change).
  final void Function(Object value)? apply;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = def.key;
    final value = def.hasValue ? ref.watch(settingProvider(key)) : null;
    var enabled = !def.soon;
    if (dependsOn[key] case (final other, final ok)) {
      enabled = ok(ref.watch(settingProvider(other))) && enabled;
    }
    final search = onOpen != null;
    void write(Object v) {
      if (apply case final a?) {
        a(v);
      } else {
        writeSetting(context, ref, key, v);
      }
    }

    String shown() {
      switch (key) {
        case 'fs.defaultFolder' when value == '':
          return ref.watch(systemStateProvider.select((s) => s.valueOrNull?.folderLabel)) ?? def.display(value);
        case 'ab.version':
          return ref.watch(systemStateProvider.select((s) => s.valueOrNull?.version)) ?? '';
        case 'ad.lists':
          return value is List && value.isNotEmpty ? '${value.length} on' : 'None';
        case 'fs.typeMap':
          return def.sub ?? '';
        case 'tr.port' when value == 0:
          return 'Random';
        case 'ad.custom':
          final n = value is String ? value.split('\n').where((l) => l.trim().isNotEmpty).length : 0;
          return n == 0 ? 'None' : '$n ${n == 1 ? 'rule' : 'rules'}';
      }
      if (def.isWildcard) return '';
      if (def.type == SettingType.multi && value is List && value.length == 1 && def.options.isNotEmpty) {
        return def.display(value) == 'All' ? 'All' : def.options.firstWhere((o) => o.value == value.first).label;
      }
      return def.display(value);
    }

    final slider = def.type == SettingType.slider && !search;
    final segmented = key == 'ui.showPill' && !search;
    final toggle = def.type == SettingType.toggle;

    VoidCallback? tap = onOpen;
    if (!search && enabled) {
      tap = slider || segmented
          ? null
          : toggle
          ? () {
              TrawlHaptics.tick();
              write(value != true);
            }
          : () => _open(context, ref, value, write);
    }

    final Widget? trailing = toggle
        ? Switch(
            value: value == true,
            onChanged: enabled
                ? (v) {
                    TrawlHaptics.tick();
                    write(v);
                  }
                : null,
          )
        : segmented
        ? null
        : slider || (search && def.type == SettingType.slider)
        ? _Value(shown(), strong: true)
        : _Value(shown(), chevron: true);

    return RowShell(
      label: def.label,
      line: line ?? def.sub ?? boardLines[key],
      match: match,
      enabled: enabled,
      onTap: tap,
      trailing: trailing,
      below: slider
          ? _SliderBody(def: def, value: value as num, enabled: enabled, onDone: write)
          : segmented
          ? TrawlSegmentedControl<Object>(
              values: [for (final o in def.options) o.value],
              labels: [for (final o in def.options) o.label],
              selected: value ?? def.defaultValue!,
              enabled: enabled,
              height: TrawlSpace.tapTarget,
              onSelected: write,
            )
          : null,
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref, Object? value, void Function(Object) write) async {
    if (def.isWildcard) {
      context.push(Routes.settingsPage(SpecialPages.typeFolders));
      return;
    }
    switch (def.key) {
      case 'ad.lists':
        context.push(Routes.settingsPage(SpecialPages.blockLists));
        return;
      case 'fs.typeMap':
        context.push(Routes.settingsPage(SpecialPages.fileTypes));
        return;
      case 'ad.custom':
        context.push(Routes.settingsPage(SpecialPages.myRules));
        return;
    }
    switch (def.type) {
      case SettingType.choice:
        await chooseOne(context, def, value, write);
      case SettingType.multi:
        await chooseMany(context, def, value as List? ?? const [], write);
      case SettingType.number:
        await editNumber(context, def, value as num? ?? 0, write);
      case SettingType.text:
        await editText(context, def, def.secret ? '' : value as String? ?? '', write);
      case SettingType.time:
        final m = value as int? ?? 0;
        final t = await showTimePicker(
          context: context,
          initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
        );
        if (t != null) write(t.hour * 60 + t.minute);
      case SettingType.folder:
        final uri = await pickFolder(context, ref);
        if (uri != null) write(uri);
      case SettingType.action || SettingType.screen:
        await runAction(context, ref, def.key);
      case SettingType.toggle || SettingType.slider:
        break;
    }
  }
}

/// Label, line, then a control at the end or below. Grows with the text.
class RowShell extends StatelessWidget {
  const RowShell({
    super.key,
    required this.label,
    this.line,
    this.match = '',
    this.enabled = true,
    this.onTap,
    this.leading,
    this.trailing,
    this.below,
  });

  final String label;
  final String? line;
  final String match;
  final bool enabled;
  final VoidCallback? onTap;
  final Widget? leading;
  final Widget? trailing;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(_marked(context, label, match), style: tt.titleMedium!.copyWith(color: cs.onSurface)),
        if (line case final l?) Text(l, style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
      ],
    );
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg, vertical: TrawlSpace.md),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (leading case final l?) Padding(padding: const EdgeInsets.only(right: TrawlSpace.md), child: l),
                Expanded(child: words),
                if (trailing case final t?) ...[
                  const SizedBox(width: TrawlSpace.md),
                  // A long value never squeezes the label.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.4),
                    child: t,
                  ),
                ],
              ],
            ),
            if (below case final b?) ...[const SizedBox(height: TrawlSpace.xs), b],
          ],
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        enabled: enabled,
        child: Opacity(
          opacity: enabled ? 1 : disabledOpacity,
          child: onTap == null ? body : TrawlInkWell.row(onTap: onTap, child: body),
        ),
      ),
    );
  }
}

/// [text] with every word of [match] marked, in any case.
TextSpan _marked(BuildContext context, String text, String match) {
  final words = match.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return TextSpan(text: text);
  final cs = Theme.of(context).colorScheme;
  final found = RegExp(words.map(RegExp.escape).join('|'), caseSensitive: false);
  final spans = <TextSpan>[];
  var at = 0;
  for (final m in found.allMatches(text)) {
    spans.add(TextSpan(text: text.substring(at, m.start)));
    spans.add(
      TextSpan(
        text: m[0],
        style: TextStyle(backgroundColor: cs.primaryContainer, color: cs.onPrimaryContainer),
      ),
    );
    at = m.end;
  }
  spans.add(TextSpan(text: text.substring(at)));
  return TextSpan(children: spans);
}

class _Value extends StatelessWidget {
  const _Value(this.text, {this.chevron = false, this.strong = false});
  final String text;
  final bool chevron;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final style = strong
        ? tt.titleMedium!.copyWith(color: cs.primary, fontFeatures: const [FontFeature.tabularFigures()])
        : tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: TrawlSpace.xs,
      children: [
        if (text.isNotEmpty)
          Flexible(
            child: Text(text, style: style, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end),
          ),
        if (chevron) Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
      ],
    );
  }
}

/// The bar of a slider row. Writes once, when the finger lifts.
class _SliderBody extends StatefulWidget {
  const _SliderBody({required this.def, required this.value, required this.enabled, required this.onDone});
  final SettingDef def;
  final num value;
  final bool enabled;
  final void Function(Object) onDone;

  @override
  State<_SliderBody> createState() => _SliderBodyState();
}

class _SliderBodyState extends State<_SliderBody> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final d = widget.def;
    final min = d.min!.toDouble(), max = d.max!.toDouble();
    final v = _drag ?? widget.value.toDouble().clamp(min, max);
    return Semantics(
      label: d.label,
      // The board's bar has no step dots.
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(tickMarkShape: SliderTickMarkShape.noTickMark),
        child: Slider(
          // ignore: deprecated_member_use
          year2023: false,
          padding: EdgeInsets.zero,
          value: v,
          min: min,
          max: max,
          divisions: ((max - min) / (d.step ?? 1)).round(),
          label: d.display(v.round()),
          semanticFormatterCallback: (x) => d.display(x.round()),
          onChanged: widget.enabled ? (x) => setState(() => _drag = x) : null,
          onChangeEnd: (x) {
            widget.onDone(x.round());
            setState(() => _drag = null);
          },
        ),
      ),
    );
  }
}
