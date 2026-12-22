import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/settings/settings_store.dart';
import '../features/about/about_routes.dart';
import '../features/add/add_entry.dart';
import '../features/add/add_routes.dart';
import '../features/analytics/analytics_routes.dart';
import '../features/backup/backup_routes.dart';
import '../features/browser/browser_routes.dart';
import '../features/details/details_routes.dart';
import '../features/downloads/downloads_page.dart';
import '../features/downloads/downloads_routes.dart';
import '../features/grabber/grabber_routes.dart';
import '../features/home/home_page.dart';
import '../features/more/more_page.dart';
import '../features/onboarding/onboarding_routes.dart';
import '../features/permissions/permissions_routes.dart';
import '../features/queue/queue_routes.dart';
import '../features/settings/settings_routes.dart';
import '../features/speedtest/speedtest_routes.dart';
import 'nav_shell.dart';
import 'routes.dart';
import '../features/browser/open_browser.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Warm-up delays: each branch after the first builds while the app idles on
/// another one, so its first visit is only a repaint.
const _warmDelays = [
  null,
  Duration(milliseconds: 1500),
  Duration(milliseconds: 2000),
];

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.home,
    // First run comes before anything else. Onboarding goes home by itself when it is done.
    redirect: (_, state) {
      final firstRun = state.matchedLocation == Routes.welcome;
      return ref.read(onboardedProvider) || firstRun ? null : Routes.welcome;
    },
    routes: [
      StatefulShellRoute(
        navigatorContainerBuilder: (context, shell, children) => BranchStack(
          index: shell.currentIndex,
          onSelect: shell.goBranch,
          children: children,
        ),
        builder: (context, state, shell) => NavShell(
          index: shell.currentIndex,
          onSelect: (i) => onTabSelected(shell, i),
          onAdd: () => openAdd(rootNavigatorKey.currentContext ?? context),
          onBrowser: () => openBrowser(GoRouter.of(context)),
          closeIn: (i) async => await shell.route.branches[i].navigatorKey.currentState?.maybePop() ?? false,
          child: shell,
        ),
        branches: [
          for (final (i, (path, Widget page)) in [
            (Routes.home, const HomePage()),
            (Routes.downloads, const DownloadsPage()),
            (Routes.more, const MorePage()),
          ].indexed)
            StatefulShellBranch(
              preload: i > 0,
              routes: [
                GoRoute(
                  path: path,
                  builder: (context, state) {
                    final delay = _warmDelays[i];
                    return delay == null
                        ? page
                        : WarmTab(branch: i, delay: delay, child: page);
                  },
                ),
              ],
            ),
        ],
      ),
      ...aboutRoutes,
      ...addRoutes,
      ...analyticsRoutes,
      ...backupRoutes,
      ...browserRoutes,
      ...detailsRoutes,
      ...downloadsRoutes,
      ...grabberRoutes,
      ...onboardingRoutes,
      ...permissionsRoutes,
      ...queueRoutes,
      ...settingsRoutes,
      ...speedtestRoutes,
    ],
  );
});
