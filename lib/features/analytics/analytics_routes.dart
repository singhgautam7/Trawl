import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/transitions.dart';
import 'analytics_page.dart';

final List<RouteBase> analyticsRoutes = [
  GoRoute(path: Routes.analytics, pageBuilder: (c, s) => trawlPage(state: s, child: const AnalyticsPage())),
];
