// The "Add torrent" sheet: getting the details (board T2), then the files (board T1).
// It is one widget, so the second takes the first one's place.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/download_bar.dart';
import '../../shared/widgets/error_banner.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';
import 'file_tree.dart';

/// Search appears above this many files.
const _searchFrom = 20;

class TorrentAddView extends ConsumerStatefulWidget {
  /// Give [source] to read it, or [meta] when it has been read already.
  const TorrentAddView({super.key, this.source, this.meta}) : assert(source != null || meta != null);
  final String? source;
  final TorrentMeta? meta;

  @override
  ConsumerState<TorrentAddView> createState() => _TorrentAddViewState();
}

class _TorrentAddViewState extends ConsumerState<TorrentAddView> {
  TorrentMeta? _meta;
  var _seq = 0;
  var _waiting = false;
  var _busy = false;

  final _search = TextEditingController();
  var _selected = <int>{};
  var _nodes = <FileNode>[];
  var _shown = <FileNode>[];
  var _bytes = 0;
  bool? _sequential;
  FolderPick? _folder;

  late final TorrentsApi _api = ref.read(torrentsApiProvider);

  @override
  void initState() {
    super.initState();
    final m = widget.meta;
    m == null ? _open() : _take(m);
  }

  @override
  void dispose() {
    // Closed by any way while still waiting: tell the engine to stop.
    if (_waiting) _api.cancelOpen(widget.source!);
    _search.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final seq = ++_seq;
    _waiting = true;
    _meta = null;
    final m = await _api.open(widget.source!);
    if (!mounted || seq != _seq) return;
    _waiting = false;
    setState(() => _take(m));
  }

  void _take(TorrentMeta m) {
    _meta = m;
    _selected = {for (final f in m.files) if (f.priority > 0) f.index};
    _nodes = _shown = fileNodes(m.files);
    _count();
  }

  void _count() {
    _bytes = 0;
    for (final f in _meta!.files) {
      if (_selected.contains(f.index)) _bytes += f.size;
    }
  }

  void _toggle(FileNode n) => setState(() {
    checkState(n, _selected) == true ? _selected.removeAll(n.indexes) : _selected.addAll(n.indexes);
    _count();
  });

  void _selectAll(bool all) => setState(() {
    _selected = all ? {for (final f in _meta!.files) f.index} : {};
    _count();
  });

  Future<void> _start() async {
    if (_busy) return;
    _busy = true;
    final m = _meta!;
    final root = Navigator.of(context, rootNavigator: true);
    final downloads = ref.read(downloadsApiProvider);
    final r = await _api.add(
      TorrentSpec(
        source: m.source,
        startNow: true,
        scheduled: false,
        folderUri: _folder?.uri,
        fileIndexes: _selected.length == m.files.length ? null : (_selected.toList()..sort()),
        sequential: _sequential,
      ),
    );
    _busy = false;
    if (!mounted) return;
    if (!r.ok) {
      showTrawlSnackBar(context, fillMessage(errorFor(r.errorId).template, r.errorArgs), isError: true);
      return;
    }
    Navigator.of(context).pop();
    showAddedSnack(root, downloads, [?r.id]);
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final m = _meta;
    if (m == null) return _loading(context);
    if (m.errorId != null) return _failed(context, m);
    if (m.duplicateOf != null) return _duplicate(context, m);
    return _files(context, m);
  }

  Widget _loading(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final source = widget.source!;
    return KitSheet(
      title: 'Add torrent',
      description: source.length > 32 ? '${source.substring(0, 32)}\u2026' : source,
      actions: AppButton(label: 'Cancel', type: AppButtonType.outline, fullWidth: true, onPressed: _close),
      child: group([
        TrawlListRow(
          leading: const TrawlIconTile(icon: Icons.hub_rounded),
          title: 'Getting torrent info',
          below: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(vertical: TrawlSpace.sm),
                child: DownloadBar(mode: DownloadBarMode.probe, semanticLabel: 'Getting torrent info'),
              ),
              Text(
                'Asking peers for the file list, up to 2 min',
                style: Theme.of(context).textTheme.bodySmall!.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _failed(BuildContext context, TorrentMeta m) {
    final timedOut = m.errorId == 'E-55' && widget.source != null;
    return KitSheet(
      title: errorFor(m.errorId).title,
      actions: timedOut
          ? sheetButtons(
              secondary: 'Cancel',
              onSecondary: _close,
              primary: 'Keep trying',
              onPrimary: () => setState(() {
                _open();
              }),
            )
          : AppButton(label: 'Close', fullWidth: true, onPressed: _close),
      child: ErrorBanner(message: fillMessage(errorFor(m.errorId).template, m.errorArgs), tone: ErrorBannerTone.warning),
    );
  }

  Widget _duplicate(BuildContext context, TorrentMeta m) {
    final id = m.duplicateOf!;
    final row = ref.watch(rowProvider(id));
    return KitSheet(
      title: 'Already in your list',
      actions: sheetButtons(
        secondary: 'Cancel',
        onSecondary: _close,
        primary: 'Open it',
        onPrimary: () {
          final router = GoRouter.of(context);
          _close();
          router.push(Routes.details(id));
        },
      ),
      child: group([
        KitRow(
          leading: kindTile(FileKind.torrent),
          title: row?.name ?? m.name,
          subtitle: m.totalBytes > 0 ? formatBytes(m.totalBytes) : null,
        ),
      ]),
    );
  }

  Widget _files(BuildContext context, TorrentMeta m) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final all = _selected.length == m.files.length;
    final free = _folder?.freeBytes ?? m.freeBytes;
    final sequential = _sequential ?? ref.watch(settingProvider('tr.sequential')) == true;
    return KitSheet(
      title: 'Add torrent',
      description: '${formatBytes(_bytes)} selected',
      headerAction: TextButton(
        onPressed: () => _selectAll(!all),
        child: Text(all ? 'Select none' : 'Select all'),
      ),
      actions: sheetButtons(secondary: 'Cancel', onSecondary: _close, primary: 'Start', onPrimary: _selected.isEmpty ? null : _start),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          if (m.files.length > _searchFrom)
            KitField(
              label: 'Search files',
              controller: _search,
              onChanged: (t) => setState(() => _shown = t.isEmpty ? _nodes : matchingFiles(m.files, t)),
            ),
          _list(context, cs),
          DecoratedBox(
            decoration: cardDecoration(cs),
            child: Column(
              children: [
                TrawlListRow(
                  leading: const TrawlIconTile(icon: Icons.folder_rounded),
                  title: softPath(_folder?.label ?? m.folderLabel),
                  titleLines: 3,
                  subtitle: '${formatBytes(free)} free',
                  trailing: const TrawlChevron(),
                  onTap: () async {
                    final p = await ref.read(systemApiProvider).pickFolder();
                    if (p != null && mounted) setState(() => _folder = p);
                  },
                ),
                Divider(height: 1, color: cs.outlineVariant),
                SwitchRow(
                  title: 'Download in order',
                  subtitle: 'For previewing media',
                  value: sequential,
                  onChanged: (v) => setState(() => _sequential = v),
                ),
              ],
            ),
          ),
          if (_bytes > free) Text(errorFor('E-03').title, style: tt.bodyMedium!.copyWith(color: cs.error)),
        ],
      ),
    );
  }

  /// A short list is laid out whole. A long one scrolls in its own box, so only the
  /// rows on screen are built.
  Widget _list(BuildContext context, ColorScheme cs) {
    if (_shown.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(TrawlSpace.lg),
        child: Text('No files match.', style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: cs.onSurfaceVariant)),
      );
    }
    Widget row(int i) {
      final n = _shown[i];
      return FileRow(
        key: ValueKey((n.name, n.depth, n.indexes.first)),
        node: n,
        value: checkState(n, _selected),
        detail: n.isFolder ? '${countWord(n.indexes.length, 'file')}, ${formatBytes(n.size)}' : formatBytes(n.size),
        onToggle: () => _toggle(n),
      );
    }

    final divider = Divider(height: 1, color: cs.outlineVariant);
    final long = _meta!.files.length > _searchFrom;
    return DecoratedBox(
      decoration: cardDecoration(cs),
      child: ClipRRect(
        borderRadius: TrawlShape.cardR,
        child: long
            ? SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.4,
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  itemCount: _shown.length,
                  itemBuilder: (_, i) => row(i),
                  separatorBuilder: (_, _) => divider,
                ),
              )
            : Column(
                children: [
                  for (var i = 0; i < _shown.length; i++) ...[if (i > 0) divider, row(i)],
                ],
              ),
      ),
    );
  }
}
