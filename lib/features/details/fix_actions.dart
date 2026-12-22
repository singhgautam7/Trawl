// What each fix button does. Words come from the error table; this file only wires them.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/data/downloads.dart';
import '../../core/errors/error_table.dart';
import '../../core/settings/settings_store.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../torrent/torrent_entry.dart';
import '../torrent/torrent_sheets.dart';
import '../add/field_pages.dart';
import '../add/kit.dart';
import 'refresh_link_sheet.dart';
import 'sign_in_sheet.dart';
import '../browser/open_browser.dart';

/// Runs one fix button for download [id]. Returns true when the sheet that holds the
/// button should close (the action went through, or there is nothing more to ask).
Future<bool> runFix(BuildContext context, WidgetRef ref, int id, FixButton b, {VoidCallback? closeSheet}) async {
  final api = ref.read(downloadsApiProvider);
  final system = ref.read(systemApiProvider);
  final root = Navigator.of(context, rootNavigator: true);
  final router = GoRouter.of(context);
  Future<String?> url() async => (await api.details(id))?.url;

  Future<bool> report(CommandResult r) async {
    if (!r.ok && root.mounted && root.overlay != null) {
      showTrawlSnackBar(root.context, errorFor(r.errorId).message, isError: true, overlay: root.overlay);
    }
    return r.ok;
  }

  final action = b.fix;
  if (action != null) return report(await api.fix(id, action));
  switch (b) {
    case FixButton.openNetworkSettings:
      system.openSettings('network');
      return false;
    case FixButton.freeUpSpace:
      system.openSettings('storage');
      return false;
    case FixButton.settings || FixButton.proxySettings || FixButton.changeLimit:
      closeSheet?.call();
      router.push(Routes.settings);
      return false;
    case FixButton.pause:
      return report(await api.pause([id]));
    case FixButton.proceed || FixButton.resume || FixButton.resumeAnyway:
      return report(await api.start([id]));
    case FixButton.resumeAll:
      return report(await api.start(const []));
    case FixButton.remove:
      final r = await api.remove([id], false);
      if (r.ok && root.mounted) {
        showTrawlSnackBar(
          root.context,
          'Removed',
          overlay: root.overlay,
          actionLabel: 'Undo',
          onAction: () => api.undoRemove([id]),
        );
      }
      return report(r);
    case FixButton.openLinkInBrowser || FixButton.openInBrowser || FixButton.signInInBrowser:
      final u = await url();
      if (u != null) {
        closeSheet?.call();
        openBrowser(router, input: u);
      }
      return false;
    case FixButton.copyLink:
      final u = await url();
      if (u != null) await copyText(u);
      return false;
    case FixButton.copyDetails:
      final row = ref.read(rowProvider(id));
      await copyText('${row?.errorId ?? ''} ${row?.host ?? ''}'.trim());
      return false;
    case FixButton.editLink || FixButton.refreshLink:
      if (context.mounted) await showRefreshLinkSheet(context, id);
      return false;
    case FixButton.signIn:
      if (context.mounted) await showSignInSheet(context, id);
      return false;
    case FixButton.addCookie:
      final u = await url();
      if (u == null || !context.mounted) return false;
      final v = await showFieldPage(context, title: 'Cookies', fields: [FieldSpec('Cookies', mono: true, lines: 4)]);
      if (v == null) return false;
      return report(
        await api.editSpec(id, AddSpec(url: u, headers: const [], startNow: true, scheduled: false, cookies: v.first)),
      );
    case FixButton.alwaysAllow:
      await ref.read(settingsProvider.notifier).setSetting('net.redirectDowngrade', 'allow');
      return report(await api.start([id]));
    case FixButton.waitForWifi:
      return report(await api.fix(id, FixAction.keepWaiting));
    case FixButton.rename:
      if (!context.mounted) return false;
      final row = ref.read(rowProvider(id));
      final v = await showFieldPage(
        context,
        title: 'Rename',
        fields: [FieldSpec('Name', initial: row?.name ?? '')],
        action: 'Rename',
      );
      if (v == null) return false;
      return report(await api.rename(id, v.first));
    case FixButton.openAs:
      return report(await api.open(id));
    case FixButton.changeFolder || FixButton.chooseFolder || FixButton.chooseAnotherFolder:
      final pick = await system.pickFolder();
      if (pick == null) return false;
      return report(await api.move(id, pick.uri));
    case FixButton.useDefaultFolder:
      // ponytail: an empty uri means "the default folder"; Kotlin resolves it.
      return report(await api.move(id, ''));
    case FixButton.turnOnNotifications:
      await system.requestNotifications();
      return true;
    case FixButton.fixBackground:
      closeSheet?.call();
      router.push(Routes.batteryHelp);
      return false;
    case FixButton.restoreBackup:
      closeSheet?.call();
      router.push(Routes.backup);
      return false;
    case FixButton.stop:
      return report(await api.pause([id]));
    case FixButton.addTrackers:
      if (!context.mounted) return false;
      return addTrackers(context, ref, id);
    case FixButton.chooseAnotherFile:
      closeSheet?.call();
      if (root.mounted) await pickTorrent(root.context);
      return false;
    case FixButton.cancel ||
        FixButton.notNow ||
        FixButton.okGotIt ||
        FixButton.openTrawl ||
        FixButton.fixField ||
        FixButton.edit ||
        FixButton.pasteAgain:
      return true;
    default:
      // Editor-only buttons have nothing to do here.
      return false;
  }
}
