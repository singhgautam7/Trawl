// The password and restore sheets (boards M7, M15).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/select_field.dart';
import '../../shared/widgets/trawl_bottom_sheet.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart' show KitField, sheetButtons;
import '../more/page_kit.dart';
import '../settings/setting_rows.dart' show disabledOpacity;

/// A row with a checkbox; a null [onChanged] dims it (rule 9).
class CheckRow extends StatelessWidget {
  const CheckRow({super.key, required this.title, this.subtitle, required this.value, required this.onChanged});
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return MergeSemantics(
      child: Opacity(
        opacity: change == null ? disabledOpacity : 1,
        child: TrawlListRow(
          title: title,
          subtitle: subtitle,
          titleLines: 2,
          subtitleLines: 3,
          onTap: change == null ? null : () => change(!value),
          leading: Checkbox(value: value, onChanged: change == null ? null : (v) => change(v ?? false)),
        ),
      ),
    );
  }
}

/// Pops with the password. [confirm] asks twice, for a new backup.
class PasswordSheet extends StatefulWidget {
  const PasswordSheet({super.key, this.confirm = false, this.error});
  final bool confirm;

  /// Why the last password didn't work. Gone once the person types.
  final String? error;

  @override
  State<PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<PasswordSheet> {
  final _first = TextEditingController();
  final _again = TextEditingController();
  late var _error = widget.error;

  @override
  void dispose() {
    _first.dispose();
    _again.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _first.text.isNotEmpty && (!widget.confirm || _first.text == _again.text);
    final mismatch = widget.confirm && _again.text.isNotEmpty && _first.text != _again.text;
    return TrawlBottomSheet(
      title: widget.confirm ? 'Set a password' : 'Enter the password',
      description: widget.confirm ? 'There is no way to recover it' : 'This backup is protected',
      showClose: false,
      actions: sheetButtons(
        secondary: 'Cancel',
        onSecondary: () => Navigator.of(context).pop(),
        primary: 'Continue',
        onPrimary: ok ? () => Navigator.of(context).pop(_first.text) : null,
      ),
      child: Column(
        spacing: TrawlSpace.lg,
        children: [
          KitField(
            label: 'Password',
            controller: _first,
            obscure: true,
            autofocus: true,
            errorText: _error,
            onChanged: (_) => setState(() => _error = null),
          ),
          if (widget.confirm)
            KitField(
              label: 'Type it again',
              controller: _again,
              obscure: true,
              errorText: mismatch ? 'The passwords differ' : null,
              onChanged: (_) => setState(() {}),
            ),
        ],
      ),
    );
  }
}

/// What is in the picked file. Pops with the sections to restore and whether to replace.
class RestoreSheet extends ConsumerStatefulWidget {
  const RestoreSheet(this.info, {super.key});
  final BackupInfo info;

  @override
  ConsumerState<RestoreSheet> createState() => _RestoreSheetState();
}

class _RestoreSheetState extends ConsumerState<RestoreSheet> {
  late final _chosen = {...widget.info.counts.keys};
  var _replace = false;

  String _line(String section, int n) => switch (section) {
    'settings' => 'Changed on ${countWord(n, 'row')}',
    'downloads' => '${countWord(n, 'entry', plural: 'entries')}, checked when resumed',
    _ => '$n',
  };

  @override
  Widget build(BuildContext context) {
    final counts = widget.info.counts;
    // In the catalogue's order.
    final options = [
      for (final o in ref.watch(catalogProvider)['bk.include'].options)
        if (counts.containsKey(o.value)) o,
    ];
    return TrawlBottomSheet(
      title: 'Restore this backup?',
      description: dateTimeLine(widget.info.createdAt, year: true),
      actions: sheetButtons(
        secondary: 'Cancel',
        onSecondary: () => Navigator.of(context).pop(),
        primary: 'Restore',
        onPrimary: _chosen.isEmpty
            ? null
            : () => Navigator.of(context).pop((
                [for (final o in options) if (_chosen.contains(o.value)) o.value as String],
                _replace,
              )),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          TrawlGroup(
            children: [
              for (final o in options)
                CheckRow(
                  title: o.label,
                  subtitle: _line(o.value as String, counts[o.value]!),
                  value: _chosen.contains(o.value),
                  onChanged: (v) => setState(() => v ? _chosen.add(o.value as String) : _chosen.remove(o.value)),
                ),
            ],
          ),
          SelectField<bool>(
            label: 'Restore strategy',
            value: _replace,
            options: const [
              SelectOption(false, 'Merge', 'Adds the backup to what is here'),
              SelectOption(true, 'Replace', 'Removes what is here first'),
            ],
            onChanged: (v) => setState(() => _replace = v),
          ),
        ],
      ),
    );
  }
}
