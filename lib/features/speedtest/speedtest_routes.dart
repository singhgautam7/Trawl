import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/transitions.dart';
import 'speedtest_page.dart';

final List<RouteBase> speedtestRoutes = [
  GoRoute(path: Routes.speedTest, pageBuilder: (c, s) => trawlPage(state: s, child: const SpeedTestPage())),
];
