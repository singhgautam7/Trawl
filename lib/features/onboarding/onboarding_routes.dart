import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/transitions.dart';
import 'setup_page.dart';
import 'welcome_page.dart';

final List<RouteBase> onboardingRoutes = [
  GoRoute(path: Routes.welcome, pageBuilder: (c, s) => trawlPage(state: s, child: const WelcomePage())),
  GoRoute(path: Routes.setup, pageBuilder: (c, s) => trawlPage(state: s, child: const SetupPage())),
];
