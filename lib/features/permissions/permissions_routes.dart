import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/transitions.dart';
import '../add/kit.dart';
import 'permissions_page.dart';

final List<RouteBase> permissionsRoutes = [
  GoRoute(path: Routes.permissions, pageBuilder: (c, s) => trawlPage(state: s, child: const PermissionsPage())),
  GoRoute(path: Routes.batteryHelp, pageBuilder: (c, s) => sheetPage(c, s, const BatteryHelpSheet())),
];
