import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/transitions.dart';
import 'queue_page.dart';

final List<RouteBase> queueRoutes = [
  GoRoute(path: Routes.queue, pageBuilder: (context, state) => trawlPage(state: state, child: const QueuePage())),
];
