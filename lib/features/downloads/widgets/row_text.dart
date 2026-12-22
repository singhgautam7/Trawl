import '../../../core/channel/api.g.dart' as api;
import '../../../core/channel/api.g.dart' hide FileKind;
import '../../../core/errors/error_table.dart';
import '../../../core/format/format.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/download_bar.dart';

/// The colour family of a status line. Waiting is never an error colour.
enum RowTone { neutral, warning, merging, completed, error }

/// What a row says under its bar. [speed] is the second line while bytes move.
class RowText {
  const RowText(this.text, this.tone, {this.speed});
  final String text;
  final RowTone tone;
  final String? speed;

  /// [text] on one line. A sentence drops its full stop before the dot.
  String get line => text.replaceAll('.\n', '\n').replaceAll('\n', ' · ');
}

/// The one button of a row (design rule 1, board R1).
enum RowButton { none, cancel, pause, resume, startNow, retryNow, retry, fix, open }

/// The tone tile of a row: torrents and streams have their own, the rest follow the file kind.
FileKind toneKind(DlRow r) {
  if (r.type == DlType.torrent) return FileKind.torrents;
  if (r.type == DlType.hls || r.type == DlType.dash) return FileKind.streams;
  return toneOfKind(r.kind);
}

FileKind toneOfKind(api.FileKind k) {
  return switch (k) {
    api.FileKind.video => FileKind.videos,
    api.FileKind.music => FileKind.music,
    api.FileKind.photo => FileKind.photos,
    api.FileKind.document => FileKind.documents,
    api.FileKind.compressed => FileKind.compressed,
    api.FileKind.program => FileKind.programs,
    api.FileKind.subtitle => FileKind.subtitles,
    api.FileKind.torrent => FileKind.torrents,
    api.FileKind.stream => FileKind.streams,
    api.FileKind.other => FileKind.others,
  };
}

/// The bar of a state, or null when the state has none (queued, scheduled, done).
DownloadBarMode? barMode(DlRow r) => switch (r.state) {
  DlState.probing => DownloadBarMode.probe,
  DlState.downloading => DownloadBarMode.down,
  DlState.waitingForNetwork || DlState.waitingForSlot || DlState.paused => DownloadBarMode.wait,
  DlState.retrying => DownloadBarMode.retry,
  DlState.verifying => DownloadBarMode.verify,
  DlState.merging => DownloadBarMode.merge,
  DlState.needsAction || DlState.failed => DownloadBarMode.fail,
  _ => null,
};

/// Whether the failure's first fix is only "try again".
bool _plainRetry(DlRow r) {
  final first = errorFor(r.errorId).buttons.firstOrNull;
  return first == FixButton.retry || first == FixButton.retryNow || first == FixButton.tryAgain;
}

RowButton buttonFor(DlRow r) => switch (r.state) {
  DlState.probing => RowButton.cancel,
  DlState.downloading || DlState.merging || DlState.waitingForNetwork || DlState.waitingForSlot => RowButton.pause,
  DlState.paused => RowButton.resume,
  DlState.queued || DlState.scheduled => RowButton.startNow,
  DlState.retrying => RowButton.retryNow,
  DlState.verifying => RowButton.none,
  DlState.completed => RowButton.open,
  DlState.needsAction => RowButton.fix,
  DlState.failed => _plainRetry(r) ? RowButton.retry : RowButton.fix,
};

String ordinal(int n) {
  final m = n % 100;
  if (m >= 11 && m <= 13) return '${n}th';
  return '$n${switch (n % 10) {
    1 => 'st',
    2 => 'nd',
    3 => 'rd',
    _ => 'th',
  }}';
}

/// "12 s" or "2 min", for a countdown.
String formatCountdown(int sec) => sec < 60 ? '${sec < 0 ? 0 : sec} s' : '${(sec / 60).ceil()} min';

String _waitWords(DlRow r) {
  final id = switch (r.waitReason) {
    'offline' => 'E-01',
    'wifi' => 'E-02',
    'roaming' || 'dataLimit' || 'mobileAsk' => 'E-47',
    'battery' || 'saver' || 'charging' => 'E-48',
    _ => null,
  };
  if (id == null) return r.state == DlState.waitingForSlot ? 'Waiting for a free slot.' : 'Waiting.';
  final e = errorFor(id);
  final v = switch (r.waitReason) {
    'roaming' => e.variants['roaming'],
    'dataLimit' => e.variants['limit'],
    _ => null,
  };
  return fillMessage(v ?? e.template, r.errorArgs ?? {'size': '${r.totalBytes}'});
}

/// "3.7 of 5.9 GB" when both are in one unit, "640 MB of 2.3 GB" when they are not.
String _pair(int done, int total) {
  final a = formatBytes(done), b = formatBytes(total);
  return a.split(' ').last == b.split(' ').last ? formatPair(done, total) : '$a of $b';
}

String _size(DlRow r, int done) => r.totalBytes < 0 ? '${formatBytes(done)} so far' : _pair(done, r.totalBytes);

String _percent(int p) => p < 0 ? '' : ' · ${(p / 10).floor()}%';

/// The words under the bar. Pure, so it can be tested without a widget.
/// [progress] is `size`, `percent` or `both` (the `ui.progressText` setting).
RowText rowText(DlRow r, DlProgress p, {bool bits = false, String progress = 'both', DateTime? now}) {
  final done = p.doneBytes;
  switch (r.state) {
    case DlState.probing:
      return const RowText('Checking the link', RowTone.neutral);
    case DlState.downloading:
      final left = formatTimeLeft(p.etaSec);
      final head = progress == 'percent' && p.percent >= 0
          ? '${(p.percent / 10).floor()}%${r.totalBytes < 0 ? '' : ' of ${formatBytes(r.totalBytes)}'}'
          : _size(r, done);
      return RowText(
        left.isEmpty ? head : '$head · $left',
        RowTone.neutral,
        speed: p.speed > 0 ? formatSpeed(p.speed, bits: bits) : null,
      );
    case DlState.queued:
      final q = r.queuePos == null ? 'Queued' : 'Queued ${ordinal(r.queuePos!)}';
      return RowText(r.totalBytes < 0 ? q : '$q · ${formatBytes(r.totalBytes)}', RowTone.neutral);
    case DlState.scheduled:
      final s = r.startAt == null ? 'Scheduled' : 'Starts at ${formatClock(r.startAt!)}';
      return RowText(r.totalBytes < 0 ? s : '$s · ${formatBytes(r.totalBytes)}', RowTone.neutral);
    case DlState.waitingForNetwork || DlState.waitingForSlot:
      return RowText('${_waitWords(r)}\n${_size(r, done)}', RowTone.neutral);
    case DlState.paused:
      return RowText('Paused · ${_size(r, done)}', RowTone.neutral);
    case DlState.retrying:
      final at = r.retryAt;
      final sec = at == null ? 0 : ((at - (now ?? DateTime.now()).millisecondsSinceEpoch) / 1000).ceil();
      return RowText('${at == null ? 'Trying again' : 'Trying again in ${formatCountdown(sec)}'}\n${_size(r, done)}', RowTone.warning);
    case DlState.verifying:
      return RowText('Checking the file${_percent(p.percent)}', RowTone.merging);
    case DlState.merging:
      return RowText('Merging video and audio${_percent(p.percent)}', RowTone.merging);
    case DlState.completed:
      final size = r.totalBytes < 0 ? formatBytes(done) : formatBytes(r.totalBytes);
      final at = r.completedAt;
      return RowText(at == null ? size : '$size · ${formatRowDate(at, now: now)}', RowTone.neutral);
    case DlState.needsAction:
    case DlState.failed:
      final e = errorFor(r.errorId);
      final words = r.state == DlState.failed ? (e.variants['giveUp'] ?? e.message) : e.message;
      return RowText(fillMessage(words, r.errorArgs), RowTone.error);
  }
}

/// The quiet lines of a row with no bar (finished, queued, scheduled), so it doesn't
/// look empty: one or two, never an empty one. What isn't known is left out.
List<String> rowDetail(DlRow r, DlProgress p, {DateTime? now}) {
  if (r.state != DlState.completed) return [rowText(r, p, now: now).text, if (r.host.isNotEmpty) r.host];
  final size = formatBytes(r.totalBytes < 0 ? p.doneBytes : r.totalBytes);
  final at = r.completedAt;
  return [
    r.host.isEmpty ? size : '$size · ${r.host}',
    if (at != null) 'Downloaded ${formatDate(at, now: now).replaceFirst('Today', 'today')}',
  ];
}

/// "3.7 of 5.9 GB · 8.4 MB/s" for a sheet header.
String rowSummary(DlRow r, {bool bits = false}) {
  final base = r.state == DlState.completed
      ? formatBytes(r.totalBytes < 0 ? r.doneBytes : r.totalBytes)
      : (r.totalBytes < 0 ? formatBytes(r.doneBytes) : _pair(r.doneBytes, r.totalBytes));
  return r.speed > 0 ? '$base · ${formatSpeed(r.speed, bits: bits)}' : base;
}
