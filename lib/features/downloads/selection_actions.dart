import '../../core/channel/api.g.dart' hide FileKind;
import 'widgets/row_text.dart';

/// What can be done with downloads, most useful first. The selection bar takes the first
/// five that apply and can be on it; the rest go to its overflow. The row menu asks with one row.
enum DlAction {
  pause,
  resume,
  toTop,
  schedule,
  unschedule,
  open,
  share,
  stopSharing,
  redownload,
  copyLinks,
  // Overflow only from here.
  shareLinks,
  move,
  speedLimit,
  recheck,
  reannounce,
  refreshLink,
  rename,
  edit,
  details;

  bool get onBar => index <= copyLinks.index;
}

const _barSlots = 5;

bool _running(DlState s) =>
    const {DlState.probing, DlState.downloading, DlState.verifying, DlState.merging}.contains(s);
bool _failed(DlState s) => s == DlState.failed || s == DlState.needsAction;
bool _waiting(DlState s) =>
    const {DlState.queued, DlState.scheduled, DlState.retrying, DlState.waitingForSlot}.contains(s);

/// Every action the engine takes for at least one of [rows], with the ids it takes it for.
/// An action for one download is offered only when one is given.
Map<DlAction, List<int>> selectionActions(List<DlRow> rows) {
  final one = rows.length == 1;
  List<int> ids(bool Function(DlRow) test) => [for (final r in rows) if (test(r)) r.id];
  bool unfinished(DlRow r) => r.state != DlState.completed;

  // Paused and failed rows are resumed. With none of those, waiting rows are started now.
  var resume = ids((r) => r.state == DlState.paused || _failed(r.state));
  if (resume.isEmpty) resume = ids((r) => _waiting(r.state));

  final all = {
    DlAction.pause: ids((r) => _running(r.state) || _waiting(r.state) || r.state == DlState.waitingForNetwork),
    DlAction.resume: resume,
    DlAction.toTop: ids((r) => const {DlState.queued, DlState.scheduled, DlState.waitingForNetwork, DlState.waitingForSlot}.contains(r.state)),
    // Checking and joining need no window, and a failed row waits for a retry, not for one.
    DlAction.schedule: ids((r) => !r.scheduled && unfinished(r) && !_failed(r.state) && r.state != DlState.verifying && r.state != DlState.merging),
    DlAction.unschedule: ids((r) => r.scheduled && unfinished(r)),
    DlAction.open: ids((r) => one && !unfinished(r)),
    DlAction.share: ids((r) => !unfinished(r)),
    DlAction.stopSharing: ids(isSharing),
    // Starting over is refused while a row runs or waits. A torrent has no start over.
    DlAction.redownload: ids((r) => !isTorrent(r) && (r.state == DlState.paused || r.state == DlState.completed || _failed(r.state))),
    DlAction.copyLinks: ids((_) => true),
    DlAction.shareLinks: ids((_) => true),
    // A half-written file stays where it is. A row can't say whether it has one, so bytes stand in.
    DlAction.move: ids((r) => !unfinished(r) || (!_running(r.state) && r.doneBytes == 0)),
    DlAction.speedLimit: ids(unfinished),
    // Without a running session a finished torrent has nothing to check or announce to.
    DlAction.recheck: ids((r) => isTorrent(r) && r.state != DlState.verifying && (unfinished(r) || isSharing(r))),
    DlAction.reannounce: ids((r) => isTorrent(r) && (r.state == DlState.downloading || isSharing(r))),
    DlAction.refreshLink: ids((r) => one && !isTorrent(r) && !_running(r.state)),
    DlAction.rename: ids((_) => one),
    DlAction.edit: ids((r) => one && !isTorrent(r) && !_running(r.state) && unfinished(r)),
    DlAction.details: ids((_) => one),
  };
  return {
    for (final e in all.entries)
      if (e.value.isNotEmpty) e.key: e.value,
  };
}

/// What the bar shows, and what is left for the overflow.
(List<DlAction>, List<DlAction>) splitActions(Iterable<DlAction> actions) {
  final bar = actions.where((a) => a.onBar).take(_barSlots).toList();
  return (bar, [for (final a in actions) if (!bar.contains(a)) a]);
}

/// The words for [action] on [ids] out of [rows]. [short] fits the bar.
String actionLabel(DlAction action, List<int> ids, List<DlRow> rows, {bool short = false}) {
  final its = rows.where((r) => ids.contains(r.id));
  final one = ids.length == 1;
  return switch (action) {
    DlAction.pause => 'Pause',
    DlAction.resume =>
      its.every((r) => _failed(r.state))
          ? 'Retry'
          : its.every((r) => _waiting(r.state))
          ? 'Start now'
          : 'Resume',
    DlAction.toTop => 'To top',
    DlAction.schedule => short ? 'Schedule' : 'Add to schedule',
    DlAction.unschedule => short ? 'Unschedule' : 'Remove from schedule',
    DlAction.open => 'Open',
    DlAction.share => 'Share',
    DlAction.stopSharing => short ? 'Stop' : 'Stop sharing',
    DlAction.redownload => 'Re-download',
    DlAction.copyLinks =>
      its.every(isTorrent)
          ? (one ? 'Copy magnet' : 'Copy magnets')
          : (one ? 'Copy link' : 'Copy links'),
    DlAction.shareLinks => one ? 'Share link' : 'Share links',
    DlAction.move => 'Move',
    DlAction.speedLimit => 'Speed limit',
    DlAction.recheck => 'Recheck',
    DlAction.reannounce => 'Reannounce',
    DlAction.refreshLink => 'Refresh link',
    DlAction.rename => 'Rename',
    DlAction.edit => 'Edit',
    DlAction.details => 'Details',
  };
}
