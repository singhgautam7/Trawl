import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/breakpoints.dart';
import '../../shared/widgets/app_icon_button.dart';
import '../../shared/widgets/trawl_app_bar.dart';
import '../../shared/widgets/trawl_list.dart';

const _sections = {
  'Tools': [
    (Icons.language_rounded, 'Browser', 'Find files on any page', Routes.browser),
    (Icons.schedule_rounded, 'Queue and scheduler', 'Order and night runs', Routes.queue),
    (Icons.travel_explore_rounded, 'Site grabber', 'Collect a page\u2019s files', Routes.grabber),
    (Icons.speed_rounded, 'Speed test', 'How fast this connection is', Routes.speedTest),
    (Icons.bar_chart_rounded, 'Analytics', 'Data, speed, top sites', Routes.analytics),
    (Icons.cloud_download_rounded, 'Backup and restore', 'Save your setup', Routes.backup),
  ],
  'App': [
    (Icons.settings_rounded, 'Settings', 'Every option, searchable', Routes.settings),
    (Icons.shield_rounded, 'Permissions', 'What Trawl can use', Routes.permissions),
    (Icons.lightbulb_rounded, 'How to use', 'Short guides', Routes.howTo),
    (Icons.info_rounded, 'About', 'The name, version, licences', Routes.about),
  ],
};

class MorePage extends StatelessWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context) {
    return TrawlHeaderPage(
      header: TrawlAppBar(
        title: 'More',
        actions: [
          AppIconButton(
            icon: Icons.search_rounded,
            semanticLabel: 'Search settings',
            onPressed: () => context.push(Routes.settingsSearch),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0, TrawlSpace.screenMargin, navBarBottomPadding(context)),
        children: [
          TrawlHeaderPage.gap(),
          for (final MapEntry(key: title, value: rows) in _sections.entries) ...[
            TrawlSectionHeader(title: title),
            TrawlGroup(
              children: [
                for (final (icon, name, line, path) in rows)
                  TrawlGroupRow(icon: icon, title: name, subtitle: line, onTap: () => context.push(path)),
              ],
            ),
            const SizedBox(height: TrawlSpace.sectionGap),
          ],
        ],
      ),
    );
  }
}
