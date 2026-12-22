import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import 'bookmarks_page.dart';
import 'browser_page.dart';
import 'history_page.dart';
import 'sites_page.dart';

final List<RouteBase> browserRoutes = [
  GoRoute(path: Routes.browser, builder: (_, state) => BrowserPage(input: state.extra is String ? state.extra! as String : null)),
  GoRoute(path: Routes.bookmarks, builder: (_, _) => const BookmarksPage()),
  GoRoute(path: Routes.history, builder: (_, _) => const HistoryPage()),
  GoRoute(path: Routes.siteRules, builder: (_, _) => const SitesPage()),
];
