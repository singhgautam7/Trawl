import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import 'extra_pages.dart';
import 'search_page.dart';
import 'settings_model.dart';
import 'settings_pages.dart';
import 'theme_page.dart';

export 'extra_pages.dart' show showSeedLimitsSheet;

final List<RouteBase> settingsRoutes = [
  GoRoute(path: Routes.settings, builder: (_, _) => const SettingsIndexPage()),
  GoRoute(path: Routes.settingsSearch, builder: (_, _) => const SettingsSearchPage()),
  GoRoute(
    path: Routes.settingsPagePattern,
    builder: (_, state) {
      final page = state.pathParameters['page']!;
      final key = state.uri.queryParameters['key'];
      return page == SpecialPages.theme ? ThemePage(highlight: key) : settingsPageNamed(page, key);
    },
  ),
];
