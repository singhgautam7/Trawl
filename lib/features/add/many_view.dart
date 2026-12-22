import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_list.dart';
import 'kit.dart';

class _Item {
  _Item(this.url) : valid = _isLink(url);
  final String url;
  final bool valid;
  ProbeInfo? info;
  bool selected = false;

  bool get duplicate => info?.duplicateOf != null;
  String get name => info?.name ?? nameFromUrl(url);
}

bool _isLink(String s) {
  final u = Uri.tryParse(s);
  return u != null && (u.scheme == 'http' || u.scheme == 'https' || u.scheme == 'ftp') && u.host.isNotEmpty;
}

/// Several links at once (board A7): pick what to add, one folder for all of them.
class ManyView extends ConsumerStatefulWidget {
  const ManyView({super.key, required this.links, required this.onClose});
  final List<String> links;
  final VoidCallback onClose;

  @override
  ConsumerState<ManyView> createState() => _ManyViewState();
}

class _ManyViewState extends ConsumerState<ManyView> {
  late final List<_Item> _items = [
    for (final l in widget.links) _Item(l)..selected = _isLink(l),
  ];
  FolderPick? _folder;
  String? _firstFolderLabel;
  var _disposed = false;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _probeAll();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  // ponytail: one link at a time keeps the phone's network free for downloads; parallel if it feels slow.
  Future<void> _probeAll() async {
    final api = ref.read(downloadsApiProvider);
    for (final it in _items) {
      if (!it.valid) continue;
      final r = await api.probe(it.url, const [], null, null);
      if (_disposed) return;
      setState(() {
        it.info = r;
        _firstFolderLabel ??= r.folderLabel;
        final again = ref.read(settingProvider('dl.duplicateUrl')) == 'add';
        if (it.duplicate && !again || r.errorId != null) it.selected = false;
      });
    }
  }

  int get _selected => _items.where((i) => i.selected).length;

  Future<void> _add() async {
    final api = ref.read(downloadsApiProvider);
    final root = Navigator.of(context, rootNavigator: true);
    final start = ref.read(settingProvider('dl.autoStart')) == true;
    setState(() => _busy = true);
    final results = await api.addMany([
      for (final i in _items)
        if (i.selected)
          AddSpec(url: i.url, headers: const [], startNow: start, scheduled: false, folderUri: _folder?.uri),
    ]);
    if (!mounted) return;
    final ids = [for (final r in results) ?(r.ok ? r.id : null)];
    final failed = results.where((r) => !r.ok).firstOrNull;
    if (failed != null && ids.isEmpty) {
      setState(() => _busy = false);
      return showTrawlSnackBar(context, errorFor(failed.errorId).message, isError: true);
    }
    widget.onClose();
    showAddedSnack(root, api, ids, message: ids.length == 1 ? 'Added' : 'Added ${ids.length} downloads');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final invalid = _items.where((i) => !i.valid).length;
    final dup = _items.where((i) => i.duplicate).length;
    final note = [if (invalid > 0) '$invalid not valid', if (dup > 0) countWord(dup, 'duplicate')].join(', ');
    final folder = _folder?.label ?? _firstFolderLabel ?? ref.watch(systemStateProvider).valueOrNull?.folderLabel ?? '';
    final n = _selected;
    final allOn = n > 0;
    return KitSheet(
      title: countWord(_items.length, 'link'),
      description: note.isEmpty ? null : note,
      headerAction: TextButton(
        onPressed: () => setState(() {
          for (final i in _items) {
            i.selected = i.valid && !allOn;
          }
        }),
        child: Text(allOn ? 'Select none' : 'Select all'),
      ),
      actions: AppButton(
        label: 'Add ${countWord(n, 'download')}',
        type: AppButtonType.primary,
        fullWidth: true,
        onPressed: n == 0 || _busy ? null : _add,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          group([
            for (final (i, it) in _items.indexed)
              TrawlListRow(
                minHeight: 56,
                dense: true,
                onTap: it.valid ? () => setState(() => _items[i].selected = !it.selected) : null,
                leading: SizedBox(
                  width: 24,
                  child: it.valid
                      ? ExcludeSemantics(child: Checkbox(value: it.selected, onChanged: (v) => setState(() => it.selected = v ?? false)))
                      : Icon(Icons.link_off_rounded, size: 18, color: cs.onSurfaceVariant),
                ),
                title: it.valid ? it.name : it.url,
                subtitle: !it.valid
                    ? errorFor('E-35').message
                    : it.duplicate
                    ? 'Already in your list'
                    : it.info == null
                    ? hostOf(it.url)
                    : it.info!.errorId != null
                    ? errorFor(it.info!.errorId).title
                    : formatBytes(it.info!.size),
              ),
          ]),
          group([
            KitRow(
              leading: const TrawlIconTile(icon: Icons.folder_rounded),
              title: softPath(folder),
              titleLines: 2,
              subtitle: 'For all $n downloads',
              trailing: AppButton(
                label: 'Change',
                type: AppButtonType.normal,
                height: 40,
                onPressed: () async {
                  final p = await ref.read(systemApiProvider).pickFolder();
                  if (p != null && mounted) setState(() => _folder = p);
                },
              ),
            ),
          ]),
          if (invalid + dup > 0 && n == 0)
            Text('Nothing to add.', style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}
