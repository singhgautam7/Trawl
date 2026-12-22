// Page tools (board B8), the ad blocker panel (B13) and Clear browsing data (B16).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/events.dart';
import '../../core/format/format.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/app_button.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_list.dart';
import '../add/kit.dart';
import 'browser_state.dart';
import 'found_sheet.dart';

/// What the tools sheet leaves to the page below once it has closed.
enum _Tool { newTab, incognitoTab, bookmarks, history, found, adBlock, find, grabber, clear, settings, downloads }

Future<void> showPageTools(BuildContext context, WidgetRef ref, {required VoidCallback onFind}) async {
  final page = ref.read(pageStateProvider).valueOrNull;
  final incognito = page?.incognito ?? false;
  final router = GoRouter.of(context);
  final tool = await browserSheet<_Tool>(context, incognito, (_) => const PageToolsSheet());
  if (tool == null || !context.mounted) return;
  switch (tool) {
    case _Tool.newTab || _Tool.incognitoTab:
      final private = tool == _Tool.incognitoTab || ProviderScope.containerOf(context).read(settingProvider('br.incognitoDefault')) == true;
      await guard(context, () => ProviderScope.containerOf(context).read(browserApiProvider).openTab(null, private, false));
    case _Tool.bookmarks:
      router.push(Routes.bookmarks);
    case _Tool.history:
      router.push(Routes.history);
    case _Tool.found:
      await showFoundSheet(context, incognito);
    case _Tool.adBlock:
      await browserSheet<void>(context, incognito, (_) => const AdBlockSheet());
    case _Tool.find:
      onFind();
    case _Tool.grabber:
      router.push(Routes.grabber, extra: page?.url);
    case _Tool.clear:
      await showClearData(context, incognito);
    case _Tool.settings:
      router.push(Routes.settingsPage('Browser'));
    case _Tool.downloads:
      router.go(Routes.downloads);
  }
}

class PageToolsSheet extends ConsumerWidget {
  const PageToolsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(pageStateProvider).valueOrNull;
    final url = page?.url ?? '';
    final onPage = url.isNotEmpty;
    final cs = Theme.of(context).colorScheme;
    void go(_Tool t) => Navigator.of(context).pop(t);

    void close(Future<void> Function(BrowserApi api) call) {
      browse(context, ref, call);
      Navigator.of(context).pop();
    }

    Future<void> bookmark() async {
      final now = page!;
      await browse(context, ref, (api) async {
        if (now.bookmarked) {
          final found = await api.bookmarks(null, now.url);
          await api.deleteBookmarks([for (final b in found) if (b.url == now.url) b.id]);
        } else {
          await api.saveBookmark(
            Bookmark(id: 0, title: now.title.isEmpty ? hostOf(now.url) : now.title, isFolder: false, childCount: 0, url: now.url),
          );
        }
      });
      if (context.mounted) Navigator.of(context).pop();
    }

    Widget round(IconData icon, String label, VoidCallback? onPressed) =>
        AppIconButton(icon: icon, semanticLabel: label, onPressed: onPressed);
    Widget value(String text) =>
        Text(text, style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: cs.onSurfaceVariant));

    return KitSheet(
      title: 'Page tools',
      description: onPage ? hostOf(url) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.lg,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              round(Icons.arrow_back_rounded, 'Back', page?.canBack ?? false ? () => close((a) => a.back()) : null),
              round(Icons.arrow_forward_rounded, 'Forward', page?.canForward ?? false ? () => close((a) => a.forward()) : null),
              round(Icons.refresh_rounded, 'Reload', onPage ? () => close((a) => a.reload()) : null),
              round(
                page?.bookmarked ?? false ? Icons.star_rounded : Icons.star_border_rounded,
                page?.bookmarked ?? false ? 'Remove bookmark' : 'Bookmark',
                onPage ? bookmark : null,
              ),
            ],
          ),
          group([
            iconRow(context, Icons.add_rounded, 'New tab', () => go(_Tool.newTab)),
            iconRow(context, Icons.visibility_off_rounded, 'New incognito tab', () => go(_Tool.incognitoTab)),
          ]),
          group([
            if (onPage)
              iconRow(context, Icons.bookmark_add_outlined, page!.bookmarked ? 'Remove bookmark' : 'Bookmark this page', bookmark),
            iconRow(context, Icons.bookmarks_outlined, 'Bookmarks', () => go(_Tool.bookmarks)),
            iconRow(context, Icons.history_rounded, 'History', () => go(_Tool.history)),
            iconRow(context, Icons.download_rounded, 'Found on this page', () => go(_Tool.found), trailing: value('${page?.foundCount ?? 0}')),
            if (onPage)
              iconRow(
                context,
                Icons.shield_outlined,
                'Block ads on this site',
                () => go(_Tool.adBlock),
                subtitle: ref.watch(settingProvider('ad.showCount')) == true ? 'Blocked: ${page!.blockedCount}' : null,
                // The row opens the ad settings, so a screen reader needs the switch on its own.
                trailing: Semantics(
                  label: 'Block ads on this site',
                  child: Switch(value: page!.blocking, onChanged: (v) => browse(context, ref, (a) => a.setBlocking(v))),
                ),
              ),
            if (onPage)
              MergeSemantics(
                child: iconRow(
                  context,
                  Icons.desktop_windows_outlined,
                  'Desktop site',
                  () => browse(context, ref, (a) => a.setDesktop(!page.desktop)),
                  trailing: Switch(value: page!.desktop, onChanged: (v) => browse(context, ref, (a) => a.setDesktop(v))),
                ),
              ),
          ]),
          if (onPage)
            group([
              iconRow(context, Icons.search_rounded, 'Find in page', () => go(_Tool.find)),
              iconRow(context, Icons.copy_rounded, 'Copy link', () {
                copyText(url);
                showTrawlSnackBar(context, 'Link copied');
              }),
              iconRow(context, Icons.share_rounded, 'Share link', () => close((a) => a.shareLink())),
              iconRow(context, Icons.open_in_new_rounded, 'Open in app', () {
                guard(context, () => ref.read(systemApiProvider).openUrl(url));
                Navigator.of(context).pop();
              }),
              iconRow(context, Icons.add_to_home_screen_rounded, 'Add to home screen', () => close((a) => a.addToHomeScreen())),
            ]),
          group([
            iconRow(context, Icons.travel_explore_rounded, 'Site grabber', () => go(_Tool.grabber)),
            iconRow(context, Icons.delete_outline_rounded, 'Clear browsing data', () => go(_Tool.clear)),
            iconRow(context, Icons.settings_outlined, 'Browser settings', () => go(_Tool.settings)),
            iconRow(context, Icons.arrow_downward_rounded, 'Back to downloads', () => go(_Tool.downloads)),
          ]),
        ],
      ),
    );
  }
}

class AdBlockSheet extends ConsumerStatefulWidget {
  const AdBlockSheet({super.key});

  @override
  ConsumerState<AdBlockSheet> createState() => _AdBlockSheetState();
}

class _AdBlockSheetState extends ConsumerState<AdBlockSheet> {
  int? _month;
  List<BlockListInfo>? _lists;
  var _updating = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// A count or date that can't be read is left out.
  Future<void> _load() async {
    final api = ref.read(browserApiProvider);
    try {
      final month = await api.blockedThisMonth();
      final lists = await api.blockLists();
      if (mounted) {
        setState(() {
          _month = month;
          _lists = lists;
        });
      }
    } catch (_) {}
  }

  Future<void> _update() async {
    setState(() => _updating = true);
    final r = await browse(context, ref, (api) => api.updateBlockLists());
    if (!mounted) return;
    showResult(context, r, done: 'Block lists updated');
    setState(() => _updating = false);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(pageStateProvider).valueOrNull;
    final text = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final updated = [for (final l in _lists ?? const <BlockListInfo>[]) if (l.enabled && l.updatedAt != null) l.updatedAt!];
    Widget count(String n, String label) => Expanded(
      child: TrawlCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(n, style: text.headlineMedium!.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
            Text(label, style: text.bodySmall!.copyWith(color: cs.onSurfaceVariant)),
          ],
        ),
      ),
    );

    return KitSheet(
      title: 'Ad blocking',
      description: 'If a page looks broken, turn it off here.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TrawlSpace.md,
        children: [
          group([
            SwitchRow(
              title: 'Block ads on this site',
              subtitle: hostOf(page?.url ?? ''),
              value: page?.blocking ?? false,
              onChanged: (v) => browse(context, ref, (a) => a.setBlocking(v)),
            ),
          ]),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TrawlSpace.md,
              children: [
                count('${page?.blockedCount ?? 0}', 'Blocked on this page'),
                count(_month == null ? '-' : _grouped(_month!), 'Blocked this month'),
              ],
            ),
          ),
          group([
            KitRow(
              title: 'Block list',
              subtitle: updated.isEmpty ? 'Not downloaded' : 'Updated ${formatDate(updated.reduce((a, b) => a > b ? a : b))}',
              trailing: AppButton(label: 'Update now', height: 40, isLoading: _updating, onPressed: _update),
            ),
          ]),
        ],
      ),
    );
  }
}

/// 1846 as "1,846".
String _grouped(int n) => '$n'.replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => ',');

/// The things `clearData` takes, with the board's words.
const _clearable = [
  ('history', 'History', null),
  ('cookies', 'Cookies', 'You\u2019ll be signed out of sites'),
  ('cache', 'Cache', null),
  ('siteData', 'Site data', null),
];

Future<void> showClearData(BuildContext context, bool incognito) async {
  final what = await browserSheet<List<String>>(context, incognito, (_) => const ClearDataSheet());
  if (what == null || !context.mounted) return;
  final api = ProviderScope.containerOf(context).read(browserApiProvider);
  final ok = await guard(context, () async {
    await api.clearData(what);
    return true;
  });
  if (ok == true && context.mounted) showTrawlSnackBar(context, 'Browsing data cleared');
}

class ClearDataSheet extends StatefulWidget {
  const ClearDataSheet({super.key});

  @override
  State<ClearDataSheet> createState() => _ClearDataSheetState();
}

class _ClearDataSheetState extends State<ClearDataSheet> {
  final _on = {'history', 'cookies', 'cache'};

  @override
  Widget build(BuildContext context) => KitSheet(
    title: 'Clear browsing data',
    actions: Row(
      spacing: TrawlSpace.sm,
      children: [
        Expanded(
          child: AppButton(label: 'Cancel', type: AppButtonType.outline, onPressed: () => Navigator.of(context).pop()),
        ),
        Expanded(
          child: AppButton(
            label: 'Clear',
            type: AppButtonType.danger,
            onPressed: _on.isEmpty
                ? null
                : () => Navigator.of(context).pop([for (final (id, _, _) in _clearable) if (_on.contains(id)) id]),
          ),
        ),
      ],
    ),
    child: group([
      for (final (id, title, line) in _clearable)
        TrawlListRow(
          title: title,
          subtitle: line,
          subtitleLines: 2,
          leading: ExcludeSemantics(child: Checkbox(value: _on.contains(id), onChanged: (_) => _flip(id))),
          onTap: () => _flip(id),
          trailing: Semantics(label: _on.contains(id) ? 'Ticked' : 'Not ticked'),
        ),
    ]),
  );

  void _flip(String id) => setState(() => _on.remove(id) || _on.add(id));
}
