// Found on this page (boards B3 to B6) and what Add does with a found file.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/errors/error_table.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/error_banner.dart';
import '../../shared/widgets/trawl_bottom_sheet.dart';
import '../../shared/widgets/trawl_empty_state.dart';
import '../../shared/widgets/trawl_ink_well.dart';
import '../../shared/widgets/trawl_menu.dart';
import '../../shared/widgets/trawl_shape_loader.dart';
import '../add/editor_sheet.dart';
import '../add/kit.dart';
import '../add/quality_sheet.dart';
import 'browser_state.dart';

/// What was picked, and by which tap: `br.skipEditorFor` is 'button' or 'item'.
typedef _Picked = (List<FoundItem>, String);

/// Shows the list, then adds what the person picked.
Future<void> showFoundSheet(BuildContext context, bool incognito) async {
  final picked = await browserSheet<_Picked>(context, incognito, (_) => const FoundSheet());
  if (picked == null || picked.$1.isEmpty || !context.mounted) return;
  await addFound(context, incognito, picked.$1, tap: picked.$2);
}

/// One file goes to the quality sheet (streams) or the editor; several are added as they are.
/// Protected items are never added.
Future<void> addFound(BuildContext context, bool incognito, List<FoundItem> items, {String tap = 'button'}) async {
  final refs = ProviderScope.containerOf(context);
  final browser = refs.read(browserApiProvider);
  final downloads = refs.read(downloadsApiProvider);
  final root = Navigator.of(context, rootNavigator: true);
  final skip = refs.read(settingProvider('br.skipEditorFor'));
  final wanted = [for (final i in items) if (!i.isProtected) i];
  if (wanted.isEmpty) return;

  if (wanted.length > 1) {
    // One that has gone from the page does not stop the others.
    final specs = <AddSpec>[];
    for (final i in wanted) {
      if (!context.mounted) return;
      final s = await guard(context, () => browser.specFor(i.id));
      if (s != null) specs.add(s);
    }
    if (specs.isEmpty || !context.mounted) return;
    final results = await guard(context, () => downloads.addMany(specs));
    if (results == null) return;
    final ids = [for (final r in results) if (r.ok && r.id != null) r.id!];
    showAddedSnack(root, downloads, ids, message: 'Added ${countWord(ids.length, 'file')}');
    if (context.mounted) showResult(context, results.where((r) => !r.ok).firstOrNull);
    return;
  }

  final item = wanted.single;
  final spec = await guard(context, () => browser.specFor(item.id));
  if (spec == null || !context.mounted) return;

  var ready = spec;
  if (item.streamType != null) {
    final choice = await browserSheet<StreamChoice>(
      context,
      incognito,
      (_) => QualitySheet(url: spec.url, headers: spec.headers, cookies: spec.cookies, userAgent: spec.userAgent, title: item.title),
    );
    if (choice == null || !context.mounted) return;
    ready = withStream(spec, choice);
  } else if (!(skip is List && skip.contains(tap))) {
    await browserSheet<void>(context, incognito, (_) => EditorSheet(base: spec));
    return;
  }
  final r = await guard(context, () => downloads.add(ready));
  if (r == null) return;
  if (r.ok) {
    showAddedSnack(root, downloads, [if (r.id != null) r.id!]);
  } else if (context.mounted) {
    showResult(context, r);
  }
}

AddSpec withStream(AddSpec s, StreamChoice choice) => AddSpec(
  url: s.url,
  headers: s.headers,
  startNow: s.startNow,
  scheduled: s.scheduled,
  name: s.name,
  folderUri: s.folderUri,
  kind: s.kind,
  pageUrl: s.pageUrl,
  cookies: s.cookies,
  userAgent: s.userAgent,
  username: s.username,
  password: s.password,
  parts: s.parts,
  speedLimit: s.speedLimit,
  wifiOnly: s.wifiOnly,
  maxAttempts: s.maxAttempts,
  checksumType: s.checksumType,
  checksum: s.checksum,
  allowBadCert: s.allowBadCert,
  allowWebPage: s.allowWebPage,
  onDuplicateFile: s.onDuplicateFile,
  stream: choice,
);

/// What a row calls the file: its quality, or what kind it is.
String foundLabel(FoundItem i) =>
    i.quality ?? (i.hasVideo == false && i.hasAudio == true ? 'Audio only' : _fileName(i.url) ?? kindName(i.kind));

/// The link's own file name, for a direct file with no quality to show.
String? _fileName(String url) {
  final name = Uri.tryParse(url)?.pathSegments.lastOrNull ?? '';
  return RegExp(r'\.\w{2,5}$').hasMatch(name) && !name.endsWith('.m3u8') && !name.endsWith('.mpd') ? name : null;
}

String _foundLine(FoundItem i) => [
  if (i.size > 0) formatBytes(i.size),
  if (i.hasVideo == true) i.hasAudio == false ? 'Video only' : 'Video + audio',
  if (i.likelyAd) 'Looks like an ad',
].join(' \u00b7 ');

class FoundSheet extends ConsumerStatefulWidget {
  const FoundSheet({super.key});

  @override
  ConsumerState<FoundSheet> createState() => _FoundSheetState();
}

class _FoundSheetState extends ConsumerState<FoundSheet> {
  List<FoundItem>? _items;
  var _failed = false;
  var _largest = false;
  FileKind? _only;
  String? _open;

  /// Ids picked. Null while not selecting.
  Set<String>? _picked;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await ref.read(browserApiProvider).found();
      if (mounted) {
        setState(() {
          _items = items;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  List<FoundItem> get _shown {
    final list = [for (final i in _items ?? const <FoundItem>[]) if (_only == null || i.kind == _only) i];
    if (_largest) list.sort((a, b) => b.size.compareTo(a.size));
    return list;
  }

  void _toggle(FoundItem i) {
    if (i.isProtected) return;
    setState(() {
      final p = _picked ??= {};
      if (!p.remove(i.id)) p.add(i.id);
    });
  }

  Future<void> _menu(BuildContext anchor) async {
    final kinds = {for (final i in _items!) i.kind};
    final v = await showTrawlMenu<Object>(
      context: anchor,
      entries: [
        TrawlMenuEntry(value: false, label: 'Order found', selected: !_largest),
        TrawlMenuEntry(value: true, label: 'Largest first', selected: _largest),
        if (kinds.length > 1) ...[
          TrawlMenuEntry(value: '', label: 'All types', selected: _only == null),
          for (final k in kinds) TrawlMenuEntry(value: k, label: kindName(k), selected: _only == k),
        ],
      ],
    );
    if (v == null || !mounted) return;
    setState(() {
      if (v is bool) _largest = v;
      if (v == '') _only = null;
      if (v is FileKind) _only = v;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pageStateProvider.select((a) => a.valueOrNull?.foundCount), (_, _) => _load());
    final items = _items;
    final shown = _shown;
    final picked = _picked;
    final addable = [for (final i in shown) if (!i.isProtected) i];
    final chosen = [for (final i in addable) if (picked?.contains(i.id) ?? false) i];
    final bytes = chosen.fold<int>(0, (s, i) => s + (i.size > 0 ? i.size : 0));
    final onlyProtected = shown.isNotEmpty && addable.isEmpty;

    return TrawlBottomSheet(
      title: picked == null ? 'Found on this page' : '${picked.length} selected',
      description: picked != null
          ? formatBytes(bytes)
          : items == null || items.isEmpty
          ? null
          : countWord(shown.length, addable.isEmpty ? 'item' : 'file'),
      headerAction: picked != null
          ? TextButton(
              onPressed: () => setState(() => _picked = {for (final i in addable) i.id}),
              child: const Text('Select all'),
            )
          : addable.length < 2 && _only == null
          ? null
          : Builder(
              builder: (c) => AppIconButton(icon: Icons.tune_rounded, semanticLabel: 'Sort and filter', onPressed: () => _menu(c)),
            ),
      actions: picked == null
          ? null
          : AppButton(
              label: 'Download ${countWord(chosen.length, 'file')}',
              type: AppButtonType.primary,
              fullWidth: true,
              onPressed: chosen.isEmpty ? null : () => Navigator.of(context).pop((chosen, 'button')),
            ),
      child: _failed
          ? ErrorBanner(message: internalError.message, actions: [ErrorBannerAction(FixButton.tryAgain.label, _load)])
          : items == null
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: TrawlSpace.xl),
              child: Center(child: TrawlShapeLoader(size: 40)),
            )
          : items.isEmpty
          ? const TrawlEmptyState(
              icon: Icons.download_rounded,
              title: 'Nothing found yet',
              description: 'Play the video or scroll the page; files appear here.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TrawlSpace.lg,
              children: [
                group([
                  for (final i in shown)
                    FoundRow(
                      key: ValueKey(i.id),
                      item: i,
                      open: _open == i.id,
                      selected: picked?.contains(i.id),
                      onTap: i.isProtected
                          ? null
                          : picked != null
                          ? () => _toggle(i)
                          : () {
                              // Adding by tap instead of showing details is the person's choice.
                              final skip = ref.read(settingProvider('br.skipEditorFor'));
                              if (skip is List && skip.contains('item')) {
                                Navigator.of(context).pop(([i], 'item'));
                              } else {
                                setState(() => _open = _open == i.id ? null : i.id);
                              }
                            },
                      onLongPress: i.isProtected ? null : () => _toggle(i),
                      onAdd: () => Navigator.of(context).pop(([i], 'button')),
                    ),
                ]),
                if (picked == null)
                  Text(
                    onlyProtected ? errorFor('E-11').message : 'Preview before downloading. Some entries can be ads or trackers.',
                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
    );
  }
}

/// File type, quality, size and Add.
class FoundRow extends StatelessWidget {
  const FoundRow({
    super.key,
    required this.item,
    required this.open,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onAdd,
  });
  final FoundItem item;
  final bool open;

  /// Null while not selecting.
  final bool? selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final small = theme.textTheme.bodySmall!;
    final label = foundLabel(item);
    final on = selected ?? false;
    final tone = context.trawl.tone(toneKind(item.kind));
    final line = item.isProtected ? 'Can\u2019t download' : _foundLine(item);
    final tile = Container(
      width: TrawlSpace.listItem3,
      height: TrawlSpace.listItem1,
      decoration: BoxDecoration(color: item.isProtected ? cs.surfaceContainerHighest : tone.bg, borderRadius: TrawlShape.mediumR),
      child: Icon(
        item.isProtected
            ? Icons.lock_rounded
            : switch (item.kind) {
                FileKind.video || FileKind.stream => Icons.play_circle_fill_rounded,
                FileKind.music => Icons.graphic_eq_rounded,
                FileKind.photo => Icons.image_rounded,
                _ => Icons.insert_drive_file_rounded,
              },
        color: item.isProtected ? cs.onSurfaceVariant : tone.fg,
      ),
    );

    return ColoredBox(
      color: on ? cs.secondaryContainer : Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TrawlInkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(TrawlSpace.md, TrawlSpace.md, TrawlSpace.xs, TrawlSpace.md),
              child: Row(
                spacing: TrawlSpace.md,
                children: [
                  ExcludeSemantics(child: tile),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.isProtected ? 'Protected video' : label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                        if (item.title != label) Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                        if (line.isNotEmpty)
                          Text(line, style: small.copyWith(color: on ? cs.onSecondaryContainer : cs.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  if (item.isProtected)
                    const SizedBox(width: TrawlSpace.sm)
                  else if (selected == null)
                    AppIconButton(
                      icon: Icons.download_rounded,
                      kind: AppIconButtonKind.tonal,
                      semanticLabel: 'Download $label',
                      onPressed: onAdd,
                    )
                  else
                    SizedBox.square(
                      dimension: TrawlSpace.tapTarget,
                      child: Icon(
                        on ? Icons.check_circle_rounded : Icons.circle_outlined,
                        color: on ? cs.primary : cs.outline,
                        semanticLabel: on ? 'Selected' : 'Not selected',
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (open && selected == null)
            Container(
              margin: const EdgeInsets.fromLTRB(TrawlSpace.md, 0, TrawlSpace.md, TrawlSpace.md),
              padding: const EdgeInsets.fromLTRB(TrawlSpace.md, TrawlSpace.xs, TrawlSpace.xs, TrawlSpace.xs),
              decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: TrawlShape.mediumR),
              child: Row(
                spacing: TrawlSpace.xs,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Details', style: small.copyWith(color: cs.onSurfaceVariant)),
                        Text(softPath(item.url), maxLines: 3, overflow: TextOverflow.ellipsis, style: small.copyWith(fontFamily: 'JetBrainsMono')),
                      ],
                    ),
                  ),
                  AppIconButton(icon: Icons.copy_rounded, size: 36, semanticLabel: 'Copy link', onPressed: () => copyText(item.url)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
