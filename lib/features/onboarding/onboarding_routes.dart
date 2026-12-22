import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/transitions.dart';
import 'onboarding_flow.dart';

final List<RouteBase> onboardingRoutes = [
  GoRoute(path: Routes.welcome, pageBuilder: (c, s) => trawlPage(state: s, child: const OnboardingFlow())),
];
