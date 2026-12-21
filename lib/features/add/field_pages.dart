// Plain field pages: the editors that have no board of their own (headers, cookies, referer,
// user agent, sign-in). One page, one or more fields, one Save button.
import 'package:flutter/material.dart';

import '../../core/errors/error_table.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_form_widgets.dart';
import 'kit.dart';

class FieldSpec {
  const FieldSpec(
    this.label, {
    this.initial = '',
    this.hint,
    this.mono = false,
    this.lines = 1,
    this.obscure = false,
    this.validator,
  });
  final String label;
  final String initial;
  final String? hint;
  final bool mono;
  final int lines;
  final bool obscure;

  /// Returns an error id from the error table, or null when the value is fine.
  final String? Function(String value)? validator;
}

/// Opens the page and returns the values in field order, or null when the person goes back.
Future<List<String>?> showFieldPage(
  BuildContext context, {
  required String title,
  required List<FieldSpec> fields,
  String action = 'Save',
  String? note,
}) => Navigator.of(context, rootNavigator: true).push<List<String>>(
  MaterialPageRoute(builder: (_) => FieldPage(title: title, fields: fields, action: action, note: note)),
);

class FieldPage extends StatefulWidget {
  const FieldPage({super.key, required this.title, required this.fields, this.action = 'Save', this.note});
  final String title;
  final List<FieldSpec> fields;
  final String action;
  final String? note;

  @override
  State<FieldPage> createState() => _FieldPageState();
}

class _FieldPageState extends State<FieldPage> {
  late final _c = [for (final f in widget.fields) TextEditingController(text: f.initial)];
  late final List<String?> _errors = List.filled(widget.fields.length, null);

  @override
  void dispose() {
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    var ok = true;
    for (final (i, f) in widget.fields.indexed) {
      _errors[i] = f.validator?.call(_c[i].text.trim());
      if (_errors[i] != null) ok = false;
    }
    if (!ok) return setState(() {});
    Navigator.of(context).pop([for (final c in _c) c.text.trim()]);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return TrawlFormScaffold(
      appBar: TrawlAppBar(title: widget.title, showBack: true),
      bottomAction: AppButton(label: widget.action, type: AppButtonType.primary, fullWidth: true, onPressed: _save),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          if (widget.note != null)
            Text(widget.note!, style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
          for (final (i, f) in widget.fields.indexed)
            KitField(
              label: f.label,
              controller: _c[i],
              hint: f.hint,
              mono: f.mono,
              lines: f.lines,
              obscure: f.obscure,
              autofocus: i == 0,
              errorText: _errors[i] == null ? null : errorFor(_errors[i]).message,
              onChanged: (_) {
                if (_errors[i] != null) setState(() => _errors[i] = null);
              },
            ),
        ],
      ),
    );
  }
}

/// E-59 when a line is not "Name: value".
String? headerLinesError(String text) {
  for (final line in text.split('\n')) {
    final t = line.trim();
    if (t.isEmpty) continue;
    final i = t.indexOf(':');
    if (i <= 0 || !RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$").hasMatch(t.substring(0, i).trim())) return 'E-59';
  }
  return null;
}

/// E-54 when the value is not the right length of hex for [type] (md5, sha1, sha256).
String? checksumError(String type, String value) {
  if (value.isEmpty) return null;
  final n = switch (type) {
    'md5' => 32,
    'sha1' => 40,
    _ => 64,
  };
  return value.length == n && RegExp(r'^[0-9a-fA-F]+$').hasMatch(value) ? null : 'E-54';
}
