import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/transitions.dart';
import 'about_page.dart';
import 'how_to_page.dart';
import 'licences_page.dart';

final List<RouteBase> aboutRoutes = [
  GoRoute(path: Routes.about, pageBuilder: (c, s) => trawlPage(state: s, child: const AboutPage())),
  GoRoute(path: Routes.licences, pageBuilder: (c, s) => trawlPage(state: s, child: const LicencesPage())),
  GoRoute(path: Routes.howTo, pageBuilder: (c, s) => trawlPage(state: s, child: const HowToPage())),
];
