import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/transitions.dart';
import 'details_page.dart';

final List<RouteBase> detailsRoutes = [
  GoRoute(
    path: Routes.detailsPattern,
    pageBuilder: (context, state) =>
        trawlPage(state: state, child: DetailsPage(id: int.tryParse(state.pathParameters['id'] ?? '') ?? -1)),
  ),
];
