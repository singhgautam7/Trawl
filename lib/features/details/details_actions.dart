import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_chips.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/field_pages.dart';
import '../add/kit.dart';

/// Shows an error in a snack bar when a command failed. True when it went through.
bool reportResult(BuildContext context, CommandResult r) {
  if (!r.ok && context.mounted) showTrawlSnackBar(context, errorFor(r.errorId).message, isError: true);
  return r.ok;
}

/// A speed limit for one download: Off, or one of the presets from Settings.
Future<void> showSpeedLimit(BuildContext context, int id, int? current) =>
    showSheet<void>(context, (_) => _SpeedLimitSheet(id: id, current: current));

class _SpeedLimitSheet extends ConsumerStatefulWidget {
  const _SpeedLimitSheet({required this.id, required this.current});
  final int id;
  final int? current;

  @override
  ConsumerState<_SpeedLimitSheet> createState() => _SpeedLimitSheetState();
}

class _SpeedLimitSheetState extends ConsumerState<_SpeedLimitSheet> {
  late int _v = widget.current ?? 0;

  @override
  Widget build(BuildContext context) {
    final presets = ref.read(catalogProvider)['dl.speedLimit'].presets;
    return KitSheet(
      title: 'Speed limit',
      description: 'For this download only',
      actions: sheetButtons(
        secondary: 'Cancel',
        onSecondary: () => Navigator.of(context).pop(),
        primary: 'Done',
        onPrimary: () async {
          final r = await ref.read(downloadsApiProvider).setSpeedLimit(widget.id, _v == 0 ? null : _v);
          if (!context.mounted) return;
          if (reportResult(context, r)) Navigator.of(context).pop();
        },
      ),
      child: Wrap(
        spacing: TrawlSpace.sm,
        runSpacing: TrawlSpace.sm,
        children: [
          for (final p in presets)
            TrawlChip(
              label: p == 0 ? 'Off' : formatSpeed(p.round()),
              selected: _v == p.round(),
              onTap: () => setState(() => _v = p.round()),
            ),
        ],
      ),
    );
  }
}

/// Rename or move one download (details menu "Move or rename").
Future<void> showMoveOrRename(BuildContext context, WidgetRef ref, DlDetails d) async {
  final api = ref.read(downloadsApiProvider);
  final root = Navigator.of(context, rootNavigator: true);
  final pick = await showSheet<int>(
    context,
    (c) => KitSheet(
      title: 'Move or rename',
      child: group([
        KitRow(
          leading: const TrawlIconTile(icon: Icons.drive_file_rename_outline_rounded),
          title: 'Rename',
          subtitle: d.row.name,
          onTap: () => Navigator.of(c).pop(0),
        ),
        KitRow(
          leading: const TrawlIconTile(icon: Icons.drive_file_move_rounded),
          title: 'Move',
          subtitle: d.folderLabel,
          onTap: () => Navigator.of(c).pop(1),
        ),
      ]),
    ),
  );
  if (pick == null || !context.mounted) return;
  if (pick == 0) {
    final v = await showFieldPage(
      context,
      title: 'Rename',
      action: 'Rename',
      fields: [FieldSpec('Name', initial: d.row.name)],
    );
    if (v == null) return;
    final r = await api.rename(d.row.id, v.first);
    if (!r.ok && root.mounted) showTrawlSnackBar(root.context, errorFor(r.errorId).message, isError: true, overlay: root.overlay);
  } else {
    final p = await ref.read(systemApiProvider).pickFolder();
    if (p == null) return;
    final r = await api.move(d.row.id, p.uri);
    if (!r.ok && root.mounted) showTrawlSnackBar(root.context, errorFor(r.errorId).message, isError: true, overlay: root.overlay);
  }
}

/// Verify against a checksum: the one on file, or one the person types.
Future<void> verifyChecksum(BuildContext context, WidgetRef ref, DlDetails d) async {
  final api = ref.read(downloadsApiProvider);
  var type = d.checksumType;
  var value = d.expectedChecksum;
  if (type == null || value == null) {
    final v = await showFieldPage(
      context,
      title: 'Verify checksum',
      action: 'Verify',
      note: 'Paste the SHA-256 the site gives for this file.',
      fields: [FieldSpec('Expected SHA-256', mono: true, lines: 2, validator: (s) => checksumError('sha256', s))],
    );
    if (v == null) return;
    type = 'sha256';
    value = v.first;
  }
  final r = await api.verify(d.row.id, type, value);
  if (context.mounted) reportResult(context, r);
}
