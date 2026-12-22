import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/channel/api.g.dart' hide FileKind;
import '../../../core/data/apis.dart';
import '../../../core/data/downloads.dart';
import '../../../core/format/format.dart';
import '../../../core/motion/motion.dart';
import '../../../core/settings/settings_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/trawl_bottom_sheet.dart';
import '../../../shared/widgets/trawl_chips.dart';
import '../../../shared/widgets/trawl_ink_well.dart';
import '../../../shared/widgets/trawl_list.dart';
import '../downloads_commands.dart';

Future<T?> _sheet<T>(BuildContext context, Widget Function(BuildContext) builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useRootNavigator: true, // over the nav pill
  useSafeArea: true,
  sheetAnimationStyle: trawlSheetStyle(context),
  builder: (_) => UncontrolledProviderScope(
    container: ProviderScope.containerOf(context, listen: false),
    child: Builder(builder: builder),
  ),
);

/// Two buttons side by side, as the boards have them.
class _Buttons extends StatelessWidget {
  const _Buttons({required this.cancel, required this.action});
  final Widget action;
  final VoidCallback cancel;

  @override
  Widget build(BuildContext context) => Row(
    spacing: TrawlSpace.sm,
    children: [
      Expanded(child: AppButton(label: 'Cancel', type: AppButtonType.outline, onPressed: cancel)),
      Expanded(child: action),
    ],
  );
}

// ── Remove (D18) ────────────────────────────────────────────────────────

/// Asks, unless `fs.deleteFile` is Never or Always, then removes with Undo.
Future<void> confirmRemove(BuildContext context, List<int> ids, {VoidCallback? done}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final cmd = DownloadCommands(context);
  final rows = [for (final id in ids) ?container.read(rowProvider(id))];
  final policy = container.read(settingProvider('fs.deleteFile'));
  if (policy != 'ask') {
    await cmd.removeWithUndo(ids, deleteFile: policy == 'always');
    done?.call();
    return;
  }
  final result = await _sheet<bool>(context, (c) => _RemoveSheet(rows: rows));
  if (result == null) return;
  await cmd.removeWithUndo(ids, deleteFile: result);
  done?.call();
}

class _RemoveSheet extends StatefulWidget {
  const _RemoveSheet({required this.rows});
  final List<DlRow> rows;

  @override
  State<_RemoveSheet> createState() => _RemoveSheetState();
}

class _RemoveSheetState extends State<_RemoveSheet> {
  late bool _delete = widget.rows.every((r) => r.state == DlState.completed);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final rows = widget.rows;
    final one = rows.length == 1 ? rows.first : null;
    final what = one == null
        ? countWord(rows.length, 'download')
        : '${one.name}, ${formatBytes(one.totalBytes < 0 ? one.doneBytes : one.totalBytes)}';
    return TrawlBottomSheet(
      title: one == null ? 'Remove ${countWord(rows.length, 'download')}?' : 'Remove this download?',
      description: 'You can undo this for a few seconds.',
      showClose: false,
      actions: Padding(
        padding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, TrawlSpace.xl),
        child: _Buttons(
          cancel: () => Navigator.of(context).pop(),
          action: AppButton(
            label: 'Remove',
            icon: Icons.delete_outline_rounded,
            type: AppButtonType.danger,
            onPressed: () => Navigator.of(context).pop(_delete),
          ),
        ),
      ),
      bodyPadding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, TrawlSpace.xs, TrawlSpace.screenMargin, TrawlSpace.lg),
      child: TrawlGroup(
        children: [
          TrawlInkWell.row(
            onTap: () => setState(() => _delete = !_delete),
            child: Semantics(
              checked: _delete,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg, vertical: TrawlSpace.sm),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: TrawlSpace.listItem2 - 2 * TrawlSpace.sm),
                  child: Row(
                    spacing: TrawlSpace.lg,
                    children: [
                      ExcludeSemantics(child: Checkbox(value: _delete, onChanged: (v) => setState(() => _delete = v ?? false))),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Also delete the file', style: text.titleMedium),
                            Text(what, style: text.bodyMedium!.copyWith(color: cs.onSurfaceVariant), maxLines: 2, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Rename (D16) ────────────────────────────────────────────────────────

Future<void> showRenameSheet(BuildContext context, DlRow r) {
  final cmd = DownloadCommands(context);
  return _sheet<void>(context, (c) => _RenameSheet(row: r, cmd: cmd));
}

class _RenameSheet extends StatefulWidget {
  const _RenameSheet({required this.row, required this.cmd});
  final DlRow row;
  final DownloadCommands cmd;

  @override
  State<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends State<_RenameSheet> {
  late final TextEditingController _name;
  late final TextEditingController _ext;

  @override
  void initState() {
    super.initState();
    final n = widget.row.name;
    final dot = n.lastIndexOf('.');
    final hasExt = dot > 0 && dot < n.length - 1;
    _name = TextEditingController(text: hasExt ? n.substring(0, dot) : n);
    _ext = TextEditingController(text: hasExt ? n.substring(dot + 1) : '');
  }

  @override
  void dispose() {
    _name.dispose();
    _ext.dispose();
    super.dispose();
  }

  String get _full {
    final n = _name.text.trim();
    final e = _ext.text.trim();
    return e.isEmpty ? n : '$n.$e';
  }

  @override
  Widget build(BuildContext context) {
    return TrawlBottomSheet(
      title: 'Rename',
      showClose: true,
      actions: Padding(
        padding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, TrawlSpace.xl),
        child: _Buttons(
          cancel: () => Navigator.of(context).pop(),
          action: ListenableBuilder(
            listenable: Listenable.merge([_name, _ext]),
            builder: (context, _) => AppButton(
              label: 'Rename',
              type: AppButtonType.primary,
              onPressed: _name.text.trim().isEmpty
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.cmd.rename(widget.row.id, _full);
                    },
            ),
          ),
        ),
      ),
      child: Column(
        spacing: TrawlSpace.lg,
        children: [
          TextField(controller: _name, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
          TextField(controller: _ext, decoration: const InputDecoration(labelText: 'Extension')),
        ],
      ),
    );
  }
}

// ── Move (D17) ──────────────────────────────────────────────────────────

Future<void> showMoveSheet(BuildContext context, DlRow r) {
  final cmd = DownloadCommands(context);
  return _sheet<void>(context, (c) => _MoveSheet(row: r, cmd: cmd));
}

class _MoveSheet extends ConsumerStatefulWidget {
  const _MoveSheet({required this.row, required this.cmd});
  final DlRow row;
  final DownloadCommands cmd;

  @override
  ConsumerState<_MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends ConsumerState<_MoveSheet> {
  FolderPick? _picked;

  Future<void> _choose() async {
    final p = await ref.read(systemApiProvider).pickFolder();
    if (p != null && mounted) setState(() => _picked = p);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = _picked;
    return TrawlBottomSheet(
      title: 'Move to',
      actions: Padding(
        padding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, TrawlSpace.xl),
        child: _Buttons(
          cancel: () => Navigator.of(context).pop(),
          action: AppButton(
            label: 'Move file',
            type: AppButtonType.primary,
            onPressed: p == null
                ? null
                : () {
                    Navigator.of(context).pop();
                    widget.cmd.move(widget.row.id, p.uri);
                  },
          ),
        ),
      ),
      child: Column(
        spacing: TrawlSpace.lg,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (p != null)
            TrawlGroup(
              children: [
                TrawlListRow(
                  leading: Icon(Icons.folder_rounded, color: cs.onSecondaryContainer),
                  title: p.label,
                  subtitle: '${formatBytes(p.freeBytes)} free',
                  trailing: Icon(Icons.check_circle_rounded, color: cs.primary),
                  onTap: _choose,
                ),
              ],
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton(
              label: p == null ? 'Choose a folder' : 'Choose another folder',
              icon: Icons.folder_open_rounded,
              type: AppButtonType.outline,
              height: 40,
              onPressed: _choose,
            ),
          ),
          if (p == null) Text('The file moves to the folder you pick.', style: text.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}

// ── Speed limit (D15) ───────────────────────────────────────────────────

Future<void> showLimitSheet(BuildContext context, DlRow r) {
  final cmd = DownloadCommands(context);
  return _sheet<void>(context, (c) => _LimitSheet(row: r, cmd: cmd));
}

class _LimitSheet extends ConsumerStatefulWidget {
  const _LimitSheet({required this.row, required this.cmd});
  final DlRow row;
  final DownloadCommands cmd;

  @override
  ConsumerState<_LimitSheet> createState() => _LimitSheetState();
}

class _LimitSheetState extends ConsumerState<_LimitSheet> {
  late final List<int> _presets = [
    for (final n in ref.read(catalogProvider)['dl.speedLimit'].presets)
      if (n != 262144) n.toInt(),
  ];
  int _index = 0;

  @override
  void initState() {
    super.initState();
    ref.read(downloadsApiProvider).details(widget.row.id).then((d) {
      final l = d?.speedLimit ?? 0;
      final i = _presets.indexOf(l);
      if (mounted && i >= 0) setState(() => _index = i);
    });
  }

  String _label(int v) => v == 0 ? 'Off' : formatSpeed(v);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final bits = ref.watch(settingProvider('ui.speedUnit')) == 'bits';
    final v = _presets[_index];
    return TrawlBottomSheet(
      title: 'Speed limit',
      description: '${widget.row.name} only',
      actions: Padding(
        padding: const EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, TrawlSpace.xl),
        child: AppButton(
          label: 'Set limit',
          type: AppButtonType.primary,
          fullWidth: true,
          onPressed: () {
            Navigator.of(context).pop();
            widget.cmd.setSpeedLimit(widget.row.id, v == 0 ? null : v);
          },
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TrawlSpace.lg,
        children: [
          Text(
            v == 0 ? 'Off' : formatSpeed(v, bits: bits),
            style: text.displaySmall!.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          Slider(
            value: _index.toDouble(),
            max: (_presets.length - 1).toDouble(),
            divisions: _presets.length - 1,
            semanticFormatterCallback: (_) => _label(v),
            onChanged: (x) => setState(() => _index = x.round()),
          ),
          Wrap(
            spacing: TrawlSpace.sm,
            runSpacing: TrawlSpace.sm,
            children: [
              for (final (i, p) in _presets.indexed)
                TrawlChip(label: _label(p), selected: i == _index, onTap: () => setState(() => _index = i)),
            ],
          ),
        ],
      ),
    );
  }
}
