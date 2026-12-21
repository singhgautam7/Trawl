import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/breakpoints.dart';
import '../shared/widgets/trawl_app_bar.dart';
import 'nav_shell.dart';

abstract final class Routes {
  static const home = '/';
  static const downloads = '/downloads';
  static const more = '/more';
}

/// What the round Add button does. Overridden by the Add feature; the shell
/// only calls it.
final addPressedProvider =
    Provider<void Function(BuildContext context)>((ref) => (_) {});

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Warm-up delays: each branch after the first builds while the app idles on
/// another one, so its first visit is only a repaint.
const _warmDelays = [
  null,
  Duration(milliseconds: 1500),
  Duration(milliseconds: 2000),
];

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.home,
    routes: [
      StatefulShellRoute(
        navigatorContainerBuilder: (context, shell, children) => BranchStack(
          index: shell.currentIndex,
          onSelect: shell.goBranch,
          children: children,
        ),
        builder: (context, state, shell) => NavShell(
          index: shell.currentIndex,
          onSelect: (i) => onTabSelected(shell, i),
          onAdd: () => ref.read(addPressedProvider)(context),
          child: shell,
        ),
        branches: [
          for (final (i, (path, title)) in [
            (Routes.home, 'Home'),
            (Routes.downloads, 'Downloads'),
            (Routes.more, 'More'),
          ].indexed)
            StatefulShellBranch(
              preload: i > 0,
              routes: [
                GoRoute(
                  path: path,
                  builder: (context, state) {
                    final page = PlaceholderPage(title: title);
                    final delay = _warmDelays[i];
                    return delay == null
                        ? page
                        : WarmTab(branch: i, delay: delay, child: page);
                  },
                ),
              ],
            ),
        ],
      ),
    ],
  );
});

/// A branch page until its feature lands: the common header over a list that
/// ends with [navBarBottomPadding].
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return TrawlHeaderPage(
      header: TrawlAppBar(title: title),
      body: ListView(
        padding: EdgeInsets.fromLTRB(TrawlSpace.screenMargin, 0,
            TrawlSpace.screenMargin, navBarBottomPadding(context)),
        children: [
          TrawlHeaderPage.gap(),
          Text(title, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}
