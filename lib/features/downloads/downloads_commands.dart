import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channel/api.g.dart' hide FileKind;
import '../../core/data/apis.dart';
import '../../core/errors/error_table.dart';
import '../../shared/widgets/timed_snackbar.dart';

/// What a tap on a download does. An answer that isn't ok shows its words from the
/// error table. The snack bar uses the root overlay, so it outlives a row that goes.
class DownloadCommands {
  DownloadCommands(BuildContext context)
    : _container = ProviderScope.containerOf(context, listen: false),
      _overlay = Overlay.maybeOf(context, rootOverlay: true),
      _context = context;

  // The container and overlay are taken now, so Undo still works after the row or sheet is gone.
  final ProviderContainer _container;
  final BuildContext _context;
  final OverlayState? _overlay;

  DownloadsApi get _api => _container.read(downloadsApiProvider);

  void say(String message, {bool isError = false, String? action, VoidCallback? onAction}) {
    if (!_context.mounted && _overlay == null) return;
    showTrawlSnackBar(_context, message, isError: isError, actionLabel: action, onAction: onAction, overlay: _overlay);
  }

  Future<bool> _run(Future<CommandResult> call) async {
    final r = await call;
    if (!r.ok) say(fillMessage(errorFor(r.errorId).template, r.errorArgs), isError: true);
    return r.ok;
  }

  Future<void> pause(List<int> ids) => _run(_api.pause(ids));
  Future<void> start(List<int> ids) => _run(_api.start(ids));
  Future<void> fix(int id, FixAction a) => _run(_api.fix(id, a));
  Future<void> open(int id) => _run(_api.open(id));
  Future<void> stopSharing(int id) => _run(_container.read(torrentsApiProvider).stopSharing(id));
  Future<void> recheck(int id) => _run(_container.read(torrentsApiProvider).recheck(id));
  Future<void> reannounce(int id) => _run(_container.read(torrentsApiProvider).reannounce(id));
  Future<void> share(List<int> ids) => _run(_api.share(ids));
  Future<void> shareLinks(List<int> ids) => _run(_api.shareLinks(ids));
  Future<void> openFolder(int id) => _run(_api.openFolder(id));
  Future<bool> edit(int id, AddSpec spec) => _run(_api.editSpec(id, spec));
  Future<void> redownload(int id) => _run(_api.redownload(id));
  Future<void> saveTorrentFile(int id) async {
    if (await _run(_container.read(torrentsApiProvider).saveTorrentFile(id))) say('Torrent file saved');
  }

  Future<void> setScheduled(List<int> ids, bool on) => _run(_api.setScheduled(ids, on));

  Future<void> verify(int id) async {
    if (await _run(_api.verify(id, null, null))) say('Checking the file');
  }

  Future<bool> rename(int id, String name) => _run(_api.rename(id, name));
  Future<bool> move(int id, String folderUri) => _run(_api.move(id, folderUri));
  Future<bool> setSpeedLimit(int id, int? bytesPerSec) => _run(_api.setSpeedLimit(id, bytesPerSec));

  /// Before the first waiting download that isn't one of [ids], keeping their order.
  Future<void> toTop(List<int> ids) async {
    final queue = await _api.list(DlQuery(tab: ListTab.queued, sort: SortBy.custom, kinds: const [], onlyErrors: false));
    int? first = queue.map((r) => r.id).where((id) => !ids.contains(id)).firstOrNull;
    for (final id in ids.reversed) {
      if (!await _run(_api.reorder(id, first))) return;
      first = id;
    }
  }

  Future<void> startAll() => _run(_api.start(const []));
  Future<void> pauseAll() => _run(_api.pause(const []));

  /// Removes at once and offers Undo for a few seconds.
  Future<void> removeWithUndo(List<int> ids, {required bool deleteFile}) async {
    if (!await _run(_api.remove(ids, deleteFile))) return;
    say(deleteFile ? 'Removed. File deleted.' : 'Removed.', action: 'Undo', onAction: () => _run(_api.undoRemove(ids)));
  }

  Future<void> removeFinished() async {
    if (await _run(_api.removeFinished())) say('Removed finished downloads.');
  }

  Future<String?> link(int id) async => (await _api.details(id))?.url;

  /// One link per line. A torrent's link is its magnet.
  Future<void> copyLinks(List<int> ids, {required String said}) async {
    final urls = [for (final id in ids) ?await link(id)];
    if (urls.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: urls.join('\n')));
    say(said);
  }
}
