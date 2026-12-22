// The ways into a torrent: a magnet link or hash, a torrent file, a link to one.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/channel/api.g.dart';
import '../../core/data/apis.dart';
import '../../core/errors/error_table.dart';
import '../../core/settings/settings_store.dart';
import '../../shared/widgets/timed_snackbar.dart';
import '../add/kit.dart';
import 'torrent_add.dart';

final _hash = RegExp(r'^(?:[0-9a-fA-F]{40}|[A-Z2-7a-z]{32})$');
final _magnet = RegExp(r'magnet:\?(?=\S*xt=urn:bt(?:ih|mh):[0-9A-Za-z]{32})\S+', caseSensitive: false);

/// The magnet link in [text], when [text] is one, holds one and no other link, or is a
/// bare info hash (which becomes a magnet link). Null for anything else.
String? torrentSource(String text) {
  final t = text.trim();
  if (_hash.hasMatch(t)) return 'magnet:?xt=urn:btih:$t';
  final found = _magnet.allMatches(t).toList();
  if (found.length != 1 || t.replaceFirst(_magnet, '').contains('://')) return null;
  return found.single[0];
}

/// Whether a magnet link is added at once, without showing its files first.
bool addsAtOnce(ProviderContainer c, String source) =>
    source.startsWith('magnet:') && c.read(settingProvider('tr.metadataFirst')) == false;

/// False, with a snack bar offering the setting, while torrent support is off.
bool torrentsOn(BuildContext context) {
  if (ProviderScope.containerOf(context, listen: false).read(settingProvider('tr.enabled')) != false) return true;
  final router = GoRouter.of(context);
  showTrawlSnackBar(
    context,
    'Torrent support is off.',
    actionLabel: 'Settings',
    onAction: () => router.push(Routes.settingsPage('Torrents')),
  );
  return false;
}

/// Adds a magnet link without asking. [root] outlives a sheet that closes meanwhile.
Future<void> addMagnet(ProviderContainer c, NavigatorState root, String source) async {
  final r = await c.read(torrentsApiProvider).add(
    TorrentSpec(source: source, startNow: c.read(settingProvider('dl.autoStart')) == true, scheduled: false),
  );
  if (!root.mounted) return;
  if (!r.ok) {
    showTrawlSnackBar(root.context, errorFor(r.errorId).message, isError: true, overlay: root.overlay);
    return;
  }
  showAddedSnack(root, c.read(downloadsApiProvider), [?r.id]);
}

/// Opens the torrent sheet (boards T2 then T1) for [source], or adds it at once when the
/// person turned the file list off.
Future<void> openTorrent(BuildContext context, {String? source, TorrentMeta? meta}) async {
  if (!torrentsOn(context)) return;
  final c = ProviderScope.containerOf(context, listen: false);
  final normal = source == null ? null : torrentSource(source) ?? source.trim();
  if (normal != null && addsAtOnce(c, normal)) {
    return addMagnet(c, Navigator.of(context, rootNavigator: true), normal);
  }
  await showSheet<void>(context, (_) => TorrentAddView(source: normal, meta: meta));
}

/// Android's file picker, then the sheet with what the file holds.
Future<void> pickTorrent(BuildContext context) async {
  if (!torrentsOn(context)) return;
  final api = ProviderScope.containerOf(context, listen: false).read(torrentsApiProvider);
  final meta = await api.pickFile();
  if (meta == null || !context.mounted) return;
  await openTorrent(context, meta: meta);
}
