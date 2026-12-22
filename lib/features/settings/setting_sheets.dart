import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/settings/setting_def.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/password_focus.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/settings_choice_sheet.dart';
import '../../shared/widgets/trawl_bottom_sheet.dart';
import '../../shared/widgets/trawl_chips.dart';
import '../add/kit.dart' show showSheet;

/// What a level of motion does, for the motion sheet (Kuber's motion sheet).
const _motionLines = {
  'auto': 'Fits this phone',
  'expressive': 'Springs and shape changes',
  'subtle': 'Fades and short moves',
  'off': 'Nothing moves',
};

/// The logo of a search engine in its own colours. Null for one with none, such as Custom.
Widget? engineLogo(BuildContext context, Object engine) => switch (engine) {
  'google' || 'bing' || 'duckduckgo' || 'brave' || 'yandex' || 'baidu' => SvgPicture.asset(
    'assets/engines/$engine.svg',
    width: TrawlSpace.xl,
    height: TrawlSpace.xl,
    excludeFromSemantics: true,
  ),
  // No free copy of its logo is at hand, so its first letter stands in.
  'startpage' => SizedBox.square(
    dimension: TrawlSpace.xl,
    child: Center(
      child: Text('S', textScaler: TextScaler.noScaling, style: Theme.of(context).textTheme.titleMedium!.copyWith(
        fontWeight: FontWeight.w700,
        color: Theme.of(context).brightness == Brightness.dark ? Theme.of(context).colorScheme.onInverseSurface : null,
      )),
    ),
  ),
  _ => null,
};

Future<void> chooseOne(BuildContext context, SettingDef d, Object? now, void Function(Object) write) =>
    showSheet<void>(context, (context) {
      final motion = d.key == 'ui.reduceMotion';
      final systemOff = motion && MediaQuery.disableAnimationsOf(context);
      return SettingsChoiceSheet<Object>(
        title: d.label,
        subtitle: systemOff ? 'Off while Remove animations is on' : null,
        selectedValue: systemOff ? 'off' : now ?? d.defaultValue!,
        onSelected: write,
        choices: [
          for (final o in d.options)
            SettingsChoice(
              value: o.value,
              label: o.label,
              subtitle: motion ? _motionLines[o.value] : null,
              icon: motion ? Icons.animation_rounded : Icons.tune_rounded,
              glyph: d.key == 'br.searchEngine' ? engineLogo(context, o.value) : null,
            ),
        ],
      );
    });

Future<void> chooseMany(BuildContext context, SettingDef d, List<dynamic> now, void Function(Object) write) =>
    showSheet<void>(context, (_) => _ManySheet(def: d, now: now, write: write));

class _ManySheet extends StatefulWidget {
  const _ManySheet({required this.def, required this.now, required this.write});
  final SettingDef def;
  final List<dynamic> now;
  final void Function(Object) write;

  @override
  State<_ManySheet> createState() => _ManySheetState();
}

class _ManySheetState extends State<_ManySheet> {
  late final _on = {...widget.now.cast<Object>()};

  @override
  Widget build(BuildContext context) => TrawlBottomSheet(
    title: widget.def.label,
    description: widget.def.sub,
    actions: AppButton(
      label: 'Done',
      type: AppButtonType.primary,
      fullWidth: true,
      onPressed: () {
        // In the catalogue's order, whatever the order of the ticks.
        widget.write([
          for (final o in widget.def.options)
            if (_on.contains(o.value)) o.value,
        ]);
        Navigator.of(context).pop();
      },
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          for (final o in widget.def.options)
            CheckboxListTile(
              title: Text(o.label),
              value: _on.contains(o.value),
              onChanged: (v) => setState(() => v! ? _on.add(o.value) : _on.remove(o.value)),
            ),
        ],
      ),
    ),
  );
}

/// What one typed unit is worth in the stored unit, and its name.
(num, String) _typed(String unit) => switch (unit) {
  'bytes' => (1024 * 1024, 'MB'),
  'bytesPerSec' => (1024, 'KB/s'),
  'ms' => (1000, 'seconds'),
  'min' => (1, 'minutes'),
  'days' => (1, 'days'),
  '%' => (1, '%'),
  _ => (1, ''),
};

Future<void> editNumber(BuildContext context, SettingDef d, num now, void Function(Object) write) =>
    showSheet<void>(context, (_) {
      final (scale, unit) = _typed(d.unit);
      final whole = d.defaultValue is! double;
      String text(num v) {
        final t = v / scale;
        return t == t.roundToDouble() ? '${t.round()}' : '$t';
      }

      return _FieldSheet(
        def: d,
        initial: text(now),
        suffix: unit,
        keyboard: TextInputType.numberWithOptions(decimal: !whole || scale > 1),
        hint: 'From ${d.display(d.min)} to ${d.display(d.max)}',
        presets: d.presets,
        parse: (s) {
          final n = num.tryParse(s.trim().replaceAll(',', '.'));
          if (n == null) return null;
          final v = whole ? (n * scale).round() : (n * scale).toDouble();
          return d.isValid(v) ? v : null;
        },
        write: write,
      );
    });

Future<void> editText(BuildContext context, SettingDef d, String now, void Function(Object) write) =>
    showSheet<void>(
      context,
      (_) => _FieldSheet(
        def: d,
        initial: now,
        hint: 'Too long',
        obscure: d.secret,
        parse: (s) => d.isValid(s.trim()) ? s.trim() : null,
        write: write,
      ),
    );

/// A typed value with its presets. Pops once the value is allowed.
class _FieldSheet extends StatefulWidget {
  const _FieldSheet({
    required this.def,
    required this.initial,
    required this.parse,
    required this.write,
    required this.hint,
    this.suffix = '',
    this.keyboard,
    this.presets = const [],
    this.obscure = false,
  });

  final SettingDef def;
  final String initial;
  final Object? Function(String) parse;
  final void Function(Object) write;

  /// Said under the field when the value is not allowed.
  final String hint;
  final String suffix;
  final TextInputType? keyboard;
  final List<num> presets;
  final bool obscure;

  @override
  State<_FieldSheet> createState() => _FieldSheetState();
}

class _FieldSheetState extends State<_FieldSheet> {
  late final _text = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done(Object? v) {
    if (v == null) {
      setState(() => _error = widget.hint);
      return;
    }
    widget.write(v);
    Navigator.of(context).pop();
  }

  Widget _field(Widget field) => widget.obscure ? PasswordFocus(child: field) : field;

  @override
  Widget build(BuildContext context) => TrawlBottomSheet(
    title: widget.def.label,
    description: widget.def.sub,
    actions: AppButton(
      label: 'Save',
      type: AppButtonType.primary,
      fullWidth: true,
      onPressed: () => _done(widget.parse(_text.text)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(TextField(
          controller: _text,
          autofocus: true,
          obscureText: widget.obscure,
          keyboardType: widget.keyboard,
          maxLength: widget.def.maxLength,
          onSubmitted: (s) => _done(widget.parse(s)),
          decoration: InputDecoration(suffixText: widget.suffix, errorText: _error),
        )),
        if (widget.presets.isNotEmpty) ...[
          const SizedBox(height: TrawlSpace.md),
          Wrap(
            spacing: TrawlSpace.sm,
            runSpacing: TrawlSpace.sm,
            children: [
              for (final p in widget.presets) TrawlChip(label: widget.def.display(p), onTap: () => _done(p)),
            ],
          ),
        ],
      ],
    ),
  );
}
