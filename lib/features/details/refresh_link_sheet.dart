import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/errors/error_table.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';

/// Replaces an expired link (boards I5 and I13). A finished file downloads again and
/// keeps the old copy until the new one is done.
Future<void> showRefreshLinkSheet(BuildContext context, int id) =>
    showSheet<void>(context, (_) => RefreshLinkSheet(id: id));

class RefreshLinkSheet extends ConsumerStatefulWidget {
  const RefreshLinkSheet({super.key, required this.id});
  final int id;

  @override
  ConsumerState<RefreshLinkSheet> createState() => _RefreshLinkSheetState();
}

class _RefreshLinkSheetState extends ConsumerState<RefreshLinkSheet> {
  final _link = TextEditingController();
  var _busy = false;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final t = await ref.read(systemApiProvider).readClipboard();
    if (t != null && mounted) setState(() => _link.text = t.trim());
  }

  Future<void> _go(bool finished) async {
    setState(() => _busy = true);
    final api = ref.read(downloadsApiProvider);
    final r = await api.refreshLink(widget.id, _link.text.trim());
    if (!mounted) return;
    if (r.ok) {
      if (finished) await api.redownload(widget.id);
      if (mounted) Navigator.of(context).pop();
      return;
    }
    setState(() => _busy = false);
    showTrawlSnackBar(context, errorFor(r.errorId).message, isError: true);
  }

  @override
  Widget build(BuildContext context) {
    final row = ref.watch(rowProvider(widget.id));
    final finished = row?.state == DlState.completed;
    final pct = row == null || row.percent < 0 ? null : (row.percent / 10).round();
    final ready = Uri.tryParse(_link.text.trim())?.hasScheme == true;
    return KitSheet(
      title: 'Refresh link',
      description: finished
          ? 'Get a working link, then download it again. The file you have stays until the new one is done.'
          : pct == null
          ? 'Trawl checks it is the same file, then carries on.'
          : 'Trawl checks it is the same file, then carries on from $pct%.',
      actions: sheetButtons(
        secondary: 'Cancel',
        onSecondary: () => Navigator.of(context).pop(),
        primary: finished ? 'Download again' : 'Refresh link',
        onPrimary: _busy || !ready ? null : () => _go(finished),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          KitField(
            label: 'New link',
            controller: _link,
            mono: true,
            hint: 'Paste the new link',
            onChanged: (_) => setState(() {}),
            trailing: IconButton(
              tooltip: 'Paste',
              onPressed: _paste,
              icon: const Icon(Icons.content_paste_rounded, size: 20),
            ),
          ),
          group([
            KitRow(
              leading: const TrawlIconTile(icon: Icons.open_in_new_rounded),
              title: 'Open the source page',
              subtitle: 'Sign in if it asks, then tap the file again',
              trailing: const TrawlChevron(),
              onTap: () async {
                final router = GoRouter.of(context);
                final d = await ref.read(downloadsApiProvider).details(widget.id);
                if (!context.mounted) return;
                Navigator.of(context).pop();
                router.push(Routes.browser, extra: d?.pageUrl ?? d?.url);
              },
            ),
          ]),
        ],
      ),
    );
  }
}
