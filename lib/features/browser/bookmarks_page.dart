// Bookmarks (board B11), with a folder's own page, edit, new folder, import and export.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/select_field.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_list.dart';
import '../../shared/widgets/trawl_menu.dart';
import '../add/kit.dart';
import 'browser_state.dart';
import 'list_page.dart';
import 'start_page.dart';

class BookmarksPage extends ConsumerStatefulWidget {
  const BookmarksPage({super.key, this.folder});

  /// Null for the top level.
  final Bookmark? folder;

  @override
  ConsumerState<BookmarksPage> createState() => _BookmarksPageState();
}

class _BookmarksPageState extends ConsumerState<BookmarksPage> {
  final _search = TextEditingController();
  List<Bookmark>? _items;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final asked = _search.text;
    try {
      final items = await ref.read(browserApiProvider).bookmarks(widget.folder?.id, asked.isEmpty ? null : asked);
      if (mounted && asked == _search.text) {
        setState(() {
          _items = items;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Runs a change, then reads the list again.
  Future<void> _change(Future<void> Function(BrowserApi api) call) async {
    await browse(context, ref, call);
    if (!mounted) return;
    ref.invalidate(topBookmarksProvider);
    await _load();
  }

  Future<void> _open(Bookmark b) async {
    if (b.isFolder) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BookmarksPage(folder: b)));
      return _load();
    }
    final router = GoRouter.of(context);
    await browse(context, ref, (api) => api.load(b.url ?? b.title));
    // Back to the page: the folders first, then this route.
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.settings is Page);
    if (router.canPop()) router.pop();
  }

  Future<void> _menu(BuildContext anchor, Bookmark b) async {
    final v = await showTrawlMenu<String>(
      context: anchor,
      entries: [
        if (!b.isFolder) const TrawlMenuEntry(value: 'tab', label: 'Open in new tab', icon: Icons.add_rounded),
        const TrawlMenuEntry(value: 'edit', label: 'Edit', icon: Icons.edit_outlined),
        const TrawlMenuEntry(value: 'delete', label: 'Delete', icon: Icons.delete_outline_rounded, destructive: true),
      ],
    );
    if (!mounted) return;
    switch (v) {
      case 'tab':
        await browse(context, ref, (api) => api.openTab(b.url, false, true));
      case 'edit':
        await _edit(b, isFolder: b.isFolder);
      case 'delete':
        await _change((api) => api.deleteBookmarks([b.id]));
    }
  }

  /// The edit and new folder sheet.
  Future<void> _edit(Bookmark? b, {required bool isFolder}) async {
    final folders = isFolder
        ? const <Bookmark>[]
        : (await browse(context, ref, (api) => api.bookmarks(null, null)))?.where((f) => f.isFolder).toList() ?? const [];
    if (!mounted) return;
    final saved = await browserSheet<Bookmark>(
      context,
      ref.read(pageIncognitoProvider),
      (_) => _BookmarkSheet(mark: b, isFolder: isFolder, folders: folders, parent: b?.parentId ?? widget.folder?.id),
    );
    if (saved != null) await _change((api) => api.saveBookmark(saved));
  }

  Future<void> _export() async {
    final system = ref.read(systemApiProvider);
    final html = await browse(context, ref, (api) => _bookmarksHtml(api, null));
    if (html == null || !mounted) return;
    final ok = await guard(context, () => system.saveTextFile('bookmarks.html', '$_htmlHead<DL><p>\n$html</DL><p>\n'));
    if (ok == true && mounted) showTrawlSnackBar(context, 'Bookmarks saved');
  }

  Future<void> _import() async {
    final text = await guard(context, () => ref.read(systemApiProvider).pickTextFile());
    if (text == null || !mounted) return;
    final links = parseBookmarksHtml(text);
    await _change((api) async {
      for (final (title, url) in links) {
        await api.saveBookmark(
          Bookmark(id: 0, title: title, isFolder: false, childCount: 0, url: url, parentId: widget.folder?.id),
        );
      }
    });
    if (mounted) showTrawlSnackBar(context, 'Added ${countWord(links.length, 'bookmark')}');
  }

  Widget _row(BuildContext context, Bookmark b) {
    final cs = Theme.of(context).colorScheme;
    return TrawlListRow(
      leading: TrawlIconTile(
        icon: b.isFolder ? Icons.folder_rounded : Icons.public_rounded,
        color: b.isFolder ? null : cs.surfaceContainerHigh,
        iconColor: b.isFolder ? null : cs.onSurface,
      ),
      title: b.title,
      subtitle: b.isFolder ? countWord(b.childCount, 'bookmark') : hostOf(b.url ?? ''),
      onTap: () => _open(b),
      onLongPress: b.isFolder ? () => _menu(context, b) : null,
      trailing: b.isFolder
          ? const TrawlChevron()
          : Builder(
              builder: (c) => AppIconButton(
                icon: Icons.more_vert_rounded,
                size: 36,
                semanticLabel: 'Options',
                onPressed: () => _menu(c, b),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items ?? const <Bookmark>[];
    // Folders first is a setting; otherwise everything keeps the order it came in.
    final groups = ref.watch(settingProvider('br.bm.foldersFirst')) == true
        ? [
            [for (final b in items) if (b.isFolder) b],
            [for (final b in items) if (!b.isFolder) b],
          ]
        : [items];
    return BrowserListPage(
      title: widget.folder?.title ?? 'Bookmarks',
      search: TrawlHeaderSearch(controller: _search, onChanged: (_) => _load(), hint: 'Search bookmarks'),
      actions: [
        Builder(
          builder: (c) => AppIconButton(
            icon: Icons.more_vert_rounded,
            semanticLabel: 'More options',
            onPressed: () async {
              final v = await showTrawlMenu<String>(
                context: c,
                entries: const [
                  TrawlMenuEntry(value: 'folder', label: 'New folder', icon: Icons.create_new_folder_outlined),
                  TrawlMenuEntry(value: 'import', label: 'Import bookmarks', icon: Icons.file_download_outlined),
                  TrawlMenuEntry(value: 'export', label: 'Export bookmarks', icon: Icons.file_upload_outlined),
                ],
              );
              if (!mounted) return;
              if (v == 'folder') await _edit(null, isFolder: true);
              if (v == 'import') await _import();
              if (v == 'export') await _export();
            },
          ),
        ),
      ],
      slivers: [
        if (_items == null || _failed || items.isEmpty)
          stateSliver(
            loading: _items == null,
            failed: _failed,
            retry: _load,
            empty: TrawlEmptyState(
              icon: Icons.bookmarks_outlined,
              title: _search.text.isEmpty ? 'No bookmarks yet' : 'Nothing matches',
              description: _search.text.isEmpty ? 'Save a page from page tools.' : 'Try other words.',
            ),
          )
        else
          for (final group in groups.where((g) => g.isNotEmpty))
            SliverPadding(
              padding: const EdgeInsets.only(bottom: TrawlSpace.xl - TrawlSpace.xs),
              sliver: SliverList.builder(
                itemCount: group.length,
                itemBuilder: (context, i) => CardSlice(
                  key: ValueKey(group[i].id),
                  first: i == 0,
                  last: i == group.length - 1,
                  child: _row(context, group[i]),
                ),
              ),
            ),
      ],
    );
  }
}

class _BookmarkSheet extends StatefulWidget {
  const _BookmarkSheet({required this.mark, required this.isFolder, required this.folders, required this.parent});
  final Bookmark? mark;
  final bool isFolder;
  final List<Bookmark> folders;
  final int? parent;

  @override
  State<_BookmarkSheet> createState() => _BookmarkSheetState();
}

class _BookmarkSheetState extends State<_BookmarkSheet> {
  late final _name = TextEditingController(text: widget.mark?.title);
  late final _url = TextEditingController(text: widget.mark?.url);
  late int _parent = widget.parent ?? 0;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final url = _url.text.trim();
    if (name.isEmpty || (!widget.isFolder && url.isEmpty)) return;
    Navigator.of(context).pop(
      Bookmark(
        id: widget.mark?.id ?? 0,
        title: name,
        isFolder: widget.isFolder,
        childCount: widget.mark?.childCount ?? 0,
        url: widget.isFolder ? null : url,
        parentId: _parent == 0 ? null : _parent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => KitSheet(
    title: widget.mark != null ? (widget.isFolder ? 'Edit folder' : 'Edit bookmark') : 'New folder',
    actions: sheetButtons(secondary: 'Cancel', onSecondary: () => Navigator.of(context).pop(), primary: 'Save', onPrimary: _save),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TrawlSpace.lg,
      children: [
        KitField(label: 'Name', controller: _name),
        if (!widget.isFolder) KitField(label: 'Address', controller: _url, mono: true),
        if (widget.folders.isNotEmpty)
          SelectField<int>(
            label: 'Folder',
            value: _parent,
            onChanged: (v) => setState(() => _parent = v),
            options: [
              const SelectOption(0, 'No folder', 'Top of the list'),
              for (final f in widget.folders) SelectOption(f.id, f.title, countWord(f.childCount, 'bookmark')),
            ],
          ),
      ],
    ),
  );
}

// ── Netscape bookmarks file ──────────────────────────────────────────────

const _htmlHead = '<!DOCTYPE NETSCAPE-Bookmark-file-1>\n'
    '<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">\n'
    '<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n';

Future<String> _bookmarksHtml(BrowserApi api, int? folder) async {
  const esc = HtmlEscape();
  final out = StringBuffer();
  for (final b in await api.bookmarks(folder, null)) {
    if (b.isFolder) {
      out.write('<DT><H3>${esc.convert(b.title)}</H3>\n<DL><p>\n${await _bookmarksHtml(api, b.id)}</DL><p>\n');
    } else {
      out.write('<DT><A HREF="${esc.convert(b.url ?? '')}">${esc.convert(b.title)}</A>\n');
    }
  }
  return out.toString();
}

/// Title and address of every web link in a bookmarks file.
// ponytail: folders in the file are flattened; keep them when someone asks.
List<(String, String)> parseBookmarksHtml(String text) {
  String plain(String s) => s
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#47;', '/')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&')
      .trim();
  final link = RegExp(r'<a\s[^>]*href="(https?:[^"]*)"[^>]*>(.*?)</a>', caseSensitive: false, dotAll: true);
  return [
    for (final m in link.allMatches(text)) (plain(m[2]!).isEmpty ? plain(m[1]!) : plain(m[2]!), plain(m[1]!)),
  ];
}
