import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_settings.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/settings_anchor.dart';
import '../../shared/widgets/settings_section.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_ink_well.dart';
import 'setting_rows.dart';
import 'settings_model.dart';

/// The shared header over a scrolling column. A column, not a lazy list: pages
/// are short, and a search hit has to be built to be scrolled to.
class SettingsFrame extends StatelessWidget {
  const SettingsFrame({
    super.key,
    required this.title,
    this.parent,
    this.highlight,
    this.bottom,
    required this.children,
  });

  final String title;

  /// The page this one is inside, said under the title.
  final String? parent;
  final String? highlight;

  /// A button pinned under the list.
  final Widget? bottom;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SettingsHighlight(
      rowId: highlight,
      child: TrawlHeaderPage(
        header: TrawlAppBar(showBack: true, title: title, subtitle: parent),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  TrawlSpace.screenMargin,
                  0,
                  TrawlSpace.screenMargin,
                  bottom == null ? navBarBottomPadding(context) : TrawlSpace.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [TrawlHeaderPage.gap(), const SizedBox(height: TrawlSpace.xs), ...children],
                ),
              ),
            ),
            if (bottom case final b?)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  TrawlSpace.screenMargin,
                  TrawlSpace.sm,
                  TrawlSpace.screenMargin,
                  TrawlSpace.lg + systemNavBarInset(context),
                ),
                child: b,
              ),
          ],
        ),
      ),
    ),
  );
}

/// The line under a link: fixed words, or what is chosen there now.
class _LinkTile extends ConsumerWidget {
  const _LinkTile({required this.page, required this.name, required this.info, required this.route});
  final String page;
  final String name;
  final PageInfo info;
  final String route;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Object? get(String key) => ref.watch(settingProvider(key));
    String chosen(String key) => ref.read(catalogProvider)[key].display(get(key));
    final line = switch (page) {
      'Network › Proxy' => chosen('net.proxy.enabled'),
      'Network › DNS' => chosen('net.dns.mode'),
      'Notifications › Floating window' => chosen('ov.enabled'),
      'Queue and schedule › Schedule' => get('q.schedule.enabled') == true ? _window(ref, get, chosen) : 'Off',
      'Appearance › Theme' =>
        '${chosen('ui.theme')}, ${themeFamilyName(ref.watch(themeSettingsProvider.select((s) => s.variant)))}',
      'Appearance › Header' =>
        get('ui.floatingHeader') == true ? 'Floating, ${chosen('ui.showPill').toLowerCase()}' : 'Scrolls away',
      _ => info.line,
    };
    return SettingsTile(
      icon: info.icon,
      label: name,
      subtitle: line,
      trailing: Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
      onTap: () => context.push(route),
    );
  }

  String _window(WidgetRef ref, Object? Function(String) get, String Function(String) chosen) =>
      '${chosen('q.schedule.days')}, ${chosen('q.schedule.start')} to ${chosen('q.schedule.stop')}';
}

/// Board `Settings`.
class SettingsIndexPage extends StatelessWidget {
  const SettingsIndexPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return SettingsFrame(
      title: 'Settings',
      children: [
        // Looks like the search pill and opens the search page.
        Semantics(
          button: true,
          child: Material(
            color: cs.surfaceContainerHigh,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: TrawlInkWell(
              onTap: () => context.push(Routes.settingsSearch),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: TrawlSpace.tapTarget),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: TrawlSpace.lg, vertical: TrawlSpace.md),
                  child: Row(
                    spacing: TrawlSpace.md,
                    children: [
                      Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
                      Expanded(
                        child: Text('Search settings', style: tt.bodyLarge!.copyWith(color: cs.onSurfaceVariant)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: TrawlSpace.xl),
        for (final MapEntry(key: title, value: pages) in settingsIndex.entries)
          SettingsBlock(
            title: title,
            children: [
              for (final MapEntry(key: name, value: info) in pages.entries)
                _LinkTile(
                  page: name,
                  name: name,
                  info: info,
                  route: switch (name) {
                    'Backup' => Routes.backup,
                    'About' => Routes.about,
                    _ => Routes.settingsPage(name),
                  },
                ),
            ],
          ),
      ],
    );
  }
}

/// Any page of the catalogue: its groups of rows, and links to its inner pages.
class SettingsGenericPage extends ConsumerWidget {
  const SettingsGenericPage(this.page, {super.key, this.highlight});
  final String page;
  final String? highlight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = page.split(' › ');
    final groups = groupsOn(ref.watch(catalogProvider), page);
    final inner = subPages[page] ?? const {};
    // Appearance leads with its links (board SetAppearance); the rest end with them.
    final linksFirst = page == 'Appearance';
    final links = inner.isEmpty
        ? null
        : SettingsBlock(
            title: linksFirst || groups.isEmpty ? null : 'More',
            children: [
              for (final MapEntry(key: name, value: info) in inner.entries)
                _LinkTile(
                  page: '$page › $name',
                  name: name,
                  info: info,
                  route: Routes.settingsPage('$page › $name'),
                ),
            ],
          );
    return SettingsFrame(
      title: path.last,
      parent: path.length > 1 ? path.first : null,
      highlight: highlight,
      children: [
        if (path.first == 'Torrents') const ComingSoonNote(),
        if (linksFirst) ?links,
        for (final MapEntry(key: group, value: rows) in groups.entries)
          SettingsBlock(
            title: group,
            children: [for (final d in rows) SettingsAnchor(d.key, child: SettingRow(d))],
          ),
        if (!linksFirst) ?links,
      ],
    );
  }
}

/// Above every torrent page: the rows are listed, and off (D7).
class ComingSoonNote extends StatelessWidget {
  const ComingSoonNote({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: TrawlSpace.sectionGap),
      padding: const EdgeInsets.all(TrawlSpace.cardPadding),
      decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: TrawlShape.cardR),
      child: Row(
        spacing: TrawlSpace.md,
        children: [
          Icon(Icons.schedule_rounded, color: cs.onSecondaryContainer),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Coming soon', style: tt.titleMedium!.copyWith(color: cs.onSecondaryContainer)),
                Text(
                  'Torrents are not in this version of Trawl.',
                  style: tt.bodyMedium!.copyWith(color: cs.onSecondaryContainer),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
