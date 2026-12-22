import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';

/// Something for the browser that is already open to do; see `BrowserPage.input`.
final browserInputProvider = StateProvider<String?>((ref) => null);

/// Opens the browser, or goes back to the one that is open: there is a single web view, so a
/// second screen would take it from the first and leave that one empty.
void openBrowser(GoRouter router, {String? input}) {
  final navigator = router.routerDelegate.navigatorKey.currentState;
  final open = router.routerDelegate.currentConfiguration.matches.any((m) => m.matchedLocation == Routes.browser);
  if (navigator == null || !open) {
    router.push(Routes.browser, extra: input);
    return;
  }
  navigator.popUntil((r) => r.settings.name == Routes.browser || r.isFirst);
  if (input != null) ProviderScope.containerOf(navigator.context, listen: false).read(browserInputProvider.notifier).state = input;
}
