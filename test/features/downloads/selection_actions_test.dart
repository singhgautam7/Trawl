import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/features/downloads/selection_actions.dart';

DlRow _row(int id, DlState state, {DlType type = DlType.http, int done = 0, bool scheduled = false, bool sharing = false}) => DlRow(
  id: id,
  type: type,
  state: state,
  kind: FileKind.other,
  name: 'f$id',
  totalBytes: 100,
  doneBytes: done,
  speed: 0,
  etaSec: -1,
  percent: -1,
  addedAt: id,
  host: 'example.com',
  canResume: true,
  wifiOnly: false,
  scheduled: scheduled,
  torrent: sharing
      ? TorrentLive(
          peers: 0,
          seeds: 0,
          upSpeed: 0,
          ratio: 0,
          seedRatio: 1,
          sharing: true,
          quiet: false,
          gettingInfo: false,
        )
      : null,
);

void main() {
  test('nothing selected has nothing to do', () => expect(selectionActions([]), isEmpty));

  test('a mixed selection gives each command only its own ids', () {
    final a = selectionActions([
      _row(1, DlState.downloading, done: 5),
      _row(2, DlState.paused, done: 5),
      _row(3, DlState.queued),
      _row(4, DlState.failed),
      _row(5, DlState.completed, done: 100),
    ]);
    expect(a[DlAction.pause], [1, 3]);
    expect(a[DlAction.resume], [2, 4]);
    expect(a[DlAction.toTop], [3]);
    expect(a[DlAction.schedule], [1, 2, 3]);
    expect(a[DlAction.share], [5]);
    expect(a[DlAction.redownload], [2, 4, 5]);
    expect(a[DlAction.speedLimit], [1, 2, 3, 4]);
    expect(a[DlAction.move], [3, 4, 5]);
    expect(a[DlAction.copyLinks], [1, 2, 3, 4, 5]);
    for (final single in [DlAction.open, DlAction.details, DlAction.rename, DlAction.edit, DlAction.refreshLink]) {
      expect(a, isNot(contains(single)), reason: single.name);
    }
    final (bar, more) = splitActions(a.keys);
    expect(bar, [DlAction.pause, DlAction.resume, DlAction.toTop, DlAction.schedule, DlAction.share]);
    expect(more, containsAll([DlAction.redownload, DlAction.copyLinks, DlAction.shareLinks, DlAction.speedLimit]));
  });

  test('finished only', () {
    final a = selectionActions([_row(1, DlState.completed), _row(2, DlState.completed)]);
    expect(a.keys, [DlAction.share, DlAction.redownload, DlAction.copyLinks, DlAction.shareLinks, DlAction.move]);
  });

  test('failed only is a retry', () {
    final rows = [_row(1, DlState.failed), _row(2, DlState.needsAction)];
    final a = selectionActions(rows);
    expect(a[DlAction.resume], [1, 2]);
    expect(actionLabel(DlAction.resume, a[DlAction.resume]!, rows), 'Retry');
    expect(a, isNot(contains(DlAction.pause)));
    expect(a, isNot(contains(DlAction.schedule)));
  });

  test('waiting only is a start now', () {
    final rows = [_row(1, DlState.queued), _row(2, DlState.scheduled, scheduled: true), _row(3, DlState.retrying)];
    final a = selectionActions(rows);
    expect(actionLabel(DlAction.resume, a[DlAction.resume]!, rows), 'Start now');
    expect(a[DlAction.unschedule], [2]);
    expect(a[DlAction.schedule], [1, 3]);
  });

  test('a sharing torrent can stop, and is never downloaded again', () {
    final a = selectionActions([_row(1, DlState.completed, type: DlType.torrent, sharing: true)]);
    expect(a[DlAction.stopSharing], [1]);
    expect(a[DlAction.recheck], [1]);
    expect(a[DlAction.reannounce], [1]);
    for (final no in [DlAction.redownload, DlAction.refreshLink, DlAction.edit, DlAction.speedLimit]) {
      expect(a, isNot(contains(no)), reason: no.name);
    }
  });

  test('one selected download has the actions for one', () {
    final a = selectionActions([_row(1, DlState.paused)]);
    expect(a.keys, containsAll([DlAction.details, DlAction.rename, DlAction.edit, DlAction.refreshLink]));
    expect(a, isNot(contains(DlAction.open)));
    expect(selectionActions([_row(1, DlState.completed)])[DlAction.open], [1]);
    // A running one can be neither edited nor moved.
    final running = selectionActions([_row(1, DlState.downloading)]);
    for (final no in [DlAction.edit, DlAction.move, DlAction.redownload, DlAction.refreshLink]) {
      expect(running, isNot(contains(no)), reason: no.name);
    }
  });
}
