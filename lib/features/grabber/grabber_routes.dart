import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import 'grabber_page.dart';

/// `extra` is the address of the page to start from.
final List<RouteBase> grabberRoutes = [
  GoRoute(path: Routes.grabber, builder: (_, state) => GrabberPage(url: state.extra is String ? state.extra! as String : null)),
];
