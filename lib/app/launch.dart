import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/channel/api.g.dart';
import '../core/data/apis.dart';
import '../core/data/events.dart';
import '../core/errors/error_table.dart';
import '../core/settings/settings_store.dart';
import '../features/add/add_entry.dart';
import '../features/details/fix_pages.dart';
import '../features/details/fix_sheet.dart';
import '../features/torrent/torrent_entry.dart';
import '../shared/widgets/timed_snackbar.dart';
import 'router.dart';
import 'routes.dart';

/// Acts on what arrives from outside the app: shared links, shortcuts, notification taps and
/// engine messages. Watched once by the app root. Until first run is done, actions wait.
final launchHandlerProvider = Provider<void>((ref) {
  LaunchAction? waiting;

  void handle(LaunchAction? a) {
    if (a == null) return;
    if (!ref.read(onboardedProvider)) {
      waiting = a;
      return;
    }
    // The navigator exists after the first frame, also when the app was started by the action.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = rootNavigatorKey.currentContext;
      if (context != null && context.mounted) runLaunchAction(context, ref.read(systemApiProvider), a);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  ref.listen(initialLaunchProvider, (_, v) => handle(v.valueOrNull), fireImmediately: true);
  ref.listen(launchEventProvider, (_, v) => handle(v.valueOrNull?.action));
  ref.listen(onboardedProvider, (_, done) {
    if (!done || waiting == null) return;
    final a = waiting;
    waiting = null;
    handle(a);
  });
  ref.listen(messageProvider, (_, v) {
    final m = v.valueOrNull;
    final context = rootNavigatorKey.currentContext;
    if (m == null || context == null || !context.mounted) return;
    if (m.id == 'listReset' || m.id == 'E-61') {
      showListReset(context);
      return;
    }
    final id = m.downloadId;
    showTrawlSnackBar(
      context,
      fillMessage(m.args.containsKey('scheme') ? errorFor(m.id).variants['scheme'] ?? errorFor(m.id).template : errorFor(m.id).template, m.args),
      isError: true,
      actionLabel: id == null ? null : 'Fix',
      onAction: id == null ? null : () => showFixSheet(context, id),
    );
  });
});

Future<void> runLaunchAction(BuildContext context, SystemApi system, LaunchAction a) async {
  switch (a.kind) {
    case 'add':
      // Without text it is a widget or shortcut asking for the add sheet, not a share.
      openAdd(context, text: a.text, shared: a.text != null);
    case 'addMany':
      final links = (a.text ?? '').split('\n').where((l) => l.trim().isNotEmpty).toList();
      context.push(Routes.addMany, extra: links);
    case 'pasteLink':
      final text = await system.readClipboard();
      if (context.mounted) openAdd(context, text: text);
    case 'browser' || 'newTab' || 'incognito':
      context.push(Routes.browser, extra: a.kind == 'browser' ? a.text : a.kind);
    case 'download' when a.id != null:
      context.push(Routes.details(a.id!));
    case 'fix' when a.id != null:
      showFixSheet(context, a.id!);
    case 'torrent' when a.text != null:
      openTorrent(context, source: a.text!);
    case 'torrent':
      pickTorrent(context);
    case 'queue':
      context.push(Routes.queue);
    default:
      context.go(Routes.downloads);
  }
}
