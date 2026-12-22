import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/transitions.dart';
import 'backup_page.dart';

final List<RouteBase> backupRoutes = [
  GoRoute(path: Routes.backup, pageBuilder: (c, s) => trawlPage(state: s, child: const BackupPage())),
];
