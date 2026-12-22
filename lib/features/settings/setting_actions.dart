import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/errors/error_table.dart';
import '../../core/settings/settings_store.dart';
import '../../shared/widgets/settings_choice_sheet.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../../shared/widgets/trawl_bottom_sheet.dart';
import '../add/kit.dart' show showSheet, sheetButtons;
import 'settings_model.dart';

const _notYet = 'Not available yet';

void _say(BuildContext context, String message, {bool error = false}) {
  if (context.mounted) showTrawlSnackBar(context, message, isError: error);
}

/// Runs a call into Kotlin, saying so when it fails or the Kotlin side is not there.
Future<T?> guard<T>(BuildContext context, Future<T> Function() call) async {
  try {
    return await call();
  } catch (_) {
    _say(context, errorFor(null).message, error: true);
    return null;
  }
}

/// Says a command's result: [done], or why not.
void sayResult(BuildContext context, CommandResult? r, String done) {
  if (r != null) _say(context, r.ok ? done : errorFor(r.errorId).message, error: !r.ok);
}

Future<void> writeSetting(BuildContext context, WidgetRef ref, String key, Object value) async {
  final ok = await guard(context, () => ref.read(settingsProvider.notifier).setSetting(key, value));
  if (ok == false && context.mounted) _say(context, 'That value was not accepted', error: true);
}

Future<String?> pickFolder(BuildContext context, WidgetRef ref) async =>
    (await guard(context, () => ref.read(systemApiProvider).pickFolder()))?.uri;

Future<bool> _confirm(BuildContext context, String title, String line, String yes) async =>
    await showSheet<bool>(
      context,
      (c) => TrawlBottomSheet(
        title: title,
        description: line,
        showClose: false,
        actions: sheetButtons(
          primary: yes,
          onPrimary: () => Navigator.of(c).pop(true),
          secondary: 'Cancel',
          onSecondary: () => Navigator.of(c).pop(false),
        ),
        child: const SizedBox.shrink(),
      ),
    ) ??
    false;

/// A short list of things to do, picked one at a time.
Future<String?> _pick(BuildContext context, String title, List<(String, String, IconData)> choices) async {
  String? picked;
  await showSheet<void>(
    context,
    (_) => SettingsChoiceSheet<String>(
      title: title,
      selectedValue: '',
      onSelected: (v) => picked = v,
      choices: [for (final (v, label, icon) in choices) SettingsChoice(value: v, label: label, icon: icon)],
    ),
  );
  return picked;
}

/// What an action or screen row does when tapped.
Future<void> runAction(BuildContext context, WidgetRef ref, String key) async {
  final system = ref.read(systemApiProvider);
  final browser = ref.read(browserApiProvider);
  switch (key) {
    case 'fs.typeMap':
      context.push(Routes.settingsPage(SpecialPages.fileTypes));
    case 'fs.storageInfo':
      context.push(Routes.settingsPage(SpecialPages.storage));
    case 'br.siteSettings':
      context.push(Routes.siteRules);
    case 'bg.batteryHelp':
      context.push(Routes.batteryHelp);
    case 'br.bm.importExport':
      context.push(Routes.bookmarks);
    case 'ab.licenses':
      context.push(Routes.licences);
    case 'ab.help':
      context.push(Routes.howTo);
    case 'ab.version' || 'ab.privacy' || 'ab.feedback':
      context.push(Routes.about);
    case 'bk.export' || 'bk.import' || 'bk.import1dm':
      context.push(Routes.backup);
    case 'nt.channelSettings':
      await guard(context, () => system.openSettings('notificationSounds'));
    case 'ad.updateNow':
      final r = await guard(context, browser.updateBlockLists);
      if (context.mounted) sayResult(context, r, 'Lists updated');
    case 'br.clearNow':
      final what = await _pick(context, 'Clear browsing data', const [
        ('history', 'History', Icons.history_rounded),
        ('cookies', 'Cookies', Icons.cookie_outlined),
        ('cache', 'Cache', Icons.cached_rounded),
        ('siteData', 'Site data', Icons.public_rounded),
      ]);
      if (what == null || !context.mounted) return;
      await guard(context, () async {
        await browser.clearData([what]);
        if (context.mounted) _say(context, 'Cleared');
      });
    case 'br.bm.deleteAll':
      if (!await _confirm(context, 'Delete all bookmarks?', 'This cannot be undone.', 'Delete') || !context.mounted) {
        return;
      }
      await guard(context, () async {
        final top = await browser.bookmarks(null, null);
        await browser.deleteBookmarks([for (final b in top) b.id]);
        if (context.mounted) _say(context, 'Bookmarks deleted');
      });
    case 'au.tiles':
      final tile = await _pick(context, 'Add a tile', const [
        ('downloads', 'Downloads', Icons.download_rounded),
        ('newDownload', 'New download', Icons.add_rounded),
      ]);
      if (tile != null && context.mounted) await guard(context, () => system.addTile(tile));
    case 'au.shortcuts':
      final s = await _pick(context, 'Add a shortcut', const [
        ('newDownload', 'New download', Icons.add_rounded),
        ('browser', 'Browser', Icons.language_rounded),
        ('privateTab', 'Private tab', Icons.visibility_off_rounded),
      ]);
      if (s != null && context.mounted) await guard(context, () => system.pinShortcut(s));
    case 'fs.importExportLinks':
      await _links(context, ref);
    case 'pv.diagShare':
      final r = await guard(context, system.shareLog);
      if (context.mounted) sayResult(context, r, 'Log shared');
    case 'pv.resetSettings':
      if (await _confirm(context, 'Reset all settings?', 'Your downloads stay.', 'Reset') && context.mounted) {
        await guard(context, () async {
          await ref.read(settingsProvider.notifier).resetAll();
          if (context.mounted) _say(context, 'Settings reset');
        });
      }
    // No call for these in the channel yet.
    default:
      _say(context, _notYet);
  }
}

Future<void> _links(BuildContext context, WidgetRef ref) async {
  final what = await _pick(context, 'Links', const [
    ('import', 'Import from a file', Icons.file_open_rounded),
    ('export', 'Export to a file', Icons.save_alt_rounded),
  ]);
  if (what == null || !context.mounted) return;
  final system = ref.read(systemApiProvider);
  final api = ref.read(downloadsApiProvider);
  await guard(context, () async {
    if (what == 'import') {
      final text = await system.pickTextFile();
      if (text == null || !context.mounted) return;
      final links = [
        for (final l in text.split('\n'))
          if (Uri.tryParse(l.trim())?.hasScheme ?? false) l.trim(),
      ];
      if (links.isEmpty) {
        _say(context, 'No links in that file', error: true);
      } else {
        context.push(Routes.addMany, extra: links);
      }
    } else {
      final rows = await api.list(DlQuery(tab: ListTab.all, sort: SortBy.newest, kinds: [], onlyErrors: false));
      // ponytail: one details() call per row, a bulk export call if lists get long.
      final urls = [for (final r in rows) ?(await api.details(r.id))?.url];
      if (await system.saveTextFile('trawl-links.txt', urls.join('\n')) && context.mounted) {
        _say(context, '${urls.length} links saved');
      }
    }
  });
}
