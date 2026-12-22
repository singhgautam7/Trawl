import 'package:flutter/material.dart';
import '../torrent/torrent_sheets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/downloads.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';
import 'fix_actions.dart';
import 'fix_pages.dart';

/// Shows what went wrong with a download and the buttons that fix it. Storage full, folder
/// lost and list reset concern several downloads, so they open a page instead of a sheet.
Future<void> showFixSheet(BuildContext context, int id) async {
  final c = ProviderScope.containerOf(context);
  final e = c.read(rowProvider(id))?.errorId;
  if (e == 'E-14' || e == 'E-39') return showFolderLost(context);
  if (e == 'E-03' && affectedBy(c.read(rowsStoreProvider).values, 'E-03').length > 1) {
    return showStorageFull(context);
  }
  final row = c.read(rowProvider(id));
  if (row != null && row.errorId == null && (row.torrent?.quiet ?? false)) return showNobodySharing(context, id);
  return showSheet<void>(context, (_) => FixSheet(id: id));
}

/// Rows that stopped for the same reason, in list order.
List<DlRow> affectedBy(Iterable<DlRow> rows, String errorId) => [
  for (final r in rows)
    if (r.errorId == errorId) r,
]..sort((a, b) => b.addedAt.compareTo(a.addedAt));

/// The line under the file name in the sheet's file card.
String fixDetail(DlRow r) {
  if (r.errorId == 'E-09') return 'Nothing was saved';
  if (r.doneBytes > 0 && r.totalBytes > 0) return formatPair(r.doneBytes, r.totalBytes);
  return r.host;
}

class FixSheet extends ConsumerWidget {
  const FixSheet({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = ref.watch(rowProvider(id));
    ref.listen(rowProvider(id), (_, next) {
      if (next == null || next.errorId == null) Navigator.of(context).maybePop();
    });
    if (row == null) return const SizedBox.shrink();
    final def = errorFor(row.errorId);
    final variant = row.errorArgs?['variant'];
    final message = fillMessage(def.variants[variant] ?? def.template, row.errorArgs);
    final cs = Theme.of(context).colorScheme;
    return KitSheet(
      title: def.title,
      leading: const TrawlIconTile(icon: Icons.error_outline_rounded, tone: TrawlTone.error),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          Text(message, style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: cs.onSurfaceVariant)),
          group([KitRow(leading: kindTile(row.kind), title: row.name, subtitle: fixDetail(row))]),
          stackedButtons([
            for (final b in def.buttons)
              (
                b.label,
                () async {
                  final close = await runFix(context, ref, id, b, closeSheet: () => Navigator.of(context).pop());
                  if (close && context.mounted) Navigator.of(context).pop();
                },
              ),
          ]),
        ],
      ),
    );
  }
}
