// The contract between Flutter and Kotlin. Explained in specs/channel-api.md.
// Regenerate: dart run pigeon --input pigeons/api.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(PigeonOptions(
  dartOut: 'lib/core/channel/api.g.dart',
  kotlinOut: 'android/app/src/main/kotlin/com/grs/trawl/channel/Api.g.kt',
  kotlinOptions: KotlinOptions(package: 'com.grs.trawl.channel'),
  dartPackageName: 'trawl',
))

// ── Shared types ─────────────────────────────────────────────────────────

enum DlType { http, hls, dash, torrent }

enum DlState {
  queued, scheduled, waitingForNetwork, waitingForSlot, probing, downloading, paused,
  retrying, needsAction, verifying, merging, completed, failed,
}

/// The status tabs. `queued` covers queued, waiting, scheduled and paused rows.
enum ListTab { all, downloading, queued, paused, finished, failed, scheduled, missing }

enum FileKind { video, music, photo, document, compressed, program, subtitle, torrent, stream, other }

enum SortBy { newest, oldest, name, size, custom }

/// Every fix button from specs 05. The engine rejects one that doesn't apply.
enum FixAction {
  retry, startOver, downloadAgain, keepWaiting, keepOldSaveNew, keepFileAnyway, saveWebPage,
  allowCertOnce, retryMissingPieces, mergeWhatWeHave, useMobileDataOnce, resumeAnyway, ignoreSpaceCheck,
  useOneConnection, saveAsTs, saveTracksSeparately, keepPartial,
}

/// What a torrent row shows besides bytes. Set on torrent rows only.
class TorrentLive {
  TorrentLive({
    required this.peers, required this.seeds, required this.upSpeed, required this.ratio, required this.sharing,
    required this.seedRatio, required this.gettingInfo, required this.quiet,
  });
  final int peers;
  final int seeds;
  final int upSpeed;
  final double ratio;

  /// Finished and giving to others. The row's state is `completed`.
  final bool sharing;

  /// Where sharing stops. 0 means no ratio limit.
  final double seedRatio;

  /// A magnet link that has no file list yet. The row's state is `probing`.
  final bool gettingInfo;

  /// Nobody shared anything for 10 minutes (E-56). The row goes on trying.
  final bool quiet;
}

/// One row. Everything a list needs, nothing more.
class DlRow {
  DlRow({
    required this.id, required this.type, required this.state, required this.kind, required this.name,
    required this.totalBytes, required this.doneBytes, required this.speed, required this.etaSec,
    required this.percent, required this.addedAt, required this.host, required this.canResume,
    required this.wifiOnly, required this.scheduled, this.errorId, this.errorArgs, this.waitReason,
    this.queuePos, this.retryAt, this.startAt, this.completedAt, this.mime, this.torrent, this.fill,
  });
  final int id;
  final DlType type;
  final DlState state;
  final FileKind kind;
  final String name;

  /// -1 when the size isn't known.
  final int totalBytes;
  final int doneBytes;

  /// Bytes per second.
  final int speed;

  /// -1 when unknown.
  final int etaSec;

  /// 0 to 1000, or -1 when unknown. Covers merging and verifying as well.
  final int percent;
  final int addedAt;
  final String host;
  final bool canResume;
  final bool wifiOnly;
  final bool scheduled;

  /// `E-05` and so on. The words are in Dart's error table.
  final String? errorId;
  final Map<String, String>? errorArgs;

  /// offline, wifi, roaming, battery, saver, charging, dataLimit, mobileAsk.
  final String? waitReason;
  final int? queuePos;
  final int? retryAt;
  final int? startAt;
  final int? completedAt;
  final String? mime;
  final TorrentLive? torrent;

  /// What is finished, for the tint behind the row while it downloads or is paused. A web download has
  /// from, to, from, to in 1/10000 of the file; a torrent has up to 48 cells of 0 to 100. Null when there is
  /// nothing to show: a single part, an unknown size, no bytes yet.
  final Int32List? fill;
}

/// Only what changes while bytes move.
class DlProgress {
  DlProgress({required this.id, required this.doneBytes, required this.speed, required this.etaSec, required this.percent, this.torrent, this.fill});
  final int id;
  final int doneBytes;
  final int speed;
  final int etaSec;
  final int percent;
  final TorrentLive? torrent;

  /// As in [DlRow].
  final Int32List? fill;
}

class DlCounts {
  DlCounts({required this.byTab, required this.totalSpeed});
  final Map<ListTab, int> byTab;
  final int totalSpeed;
}

class DlQuery {
  DlQuery({required this.tab, required this.sort, required this.kinds, required this.onlyErrors, this.text});
  final ListTab tab;
  final SortBy sort;

  /// Empty means every type.
  final List<FileKind> kinds;
  final bool onlyErrors;
  final String? text;
}

class HeaderPair {
  HeaderPair({required this.name, required this.value});
  final String name;
  final String value;
}

/// What the link check found.
class ProbeInfo {
  ProbeInfo({
    required this.url, required this.finalUrl, required this.name, required this.size, required this.canResume,
    required this.kind, required this.folderLabel, required this.freeBytes, this.mime, this.errorId, this.errorArgs,
    this.duplicateOf, this.existingFileName, this.checksumType, this.checksum, this.streamType,
  });
  final String url;
  final String finalUrl;
  final String name;
  final int size;
  final bool canResume;
  final FileKind kind;
  final String folderLabel;
  final int freeBytes;
  final String? mime;
  final String? errorId;
  final Map<String, String>? errorArgs;

  /// Id of a download with the same link.
  final int? duplicateOf;
  final String? existingFileName;
  final String? checksumType;
  final String? checksum;

  /// Set when the link is an HLS or DASH playlist.
  final DlType? streamType;
}

/// Null means "use the setting".
class AddSpec {
  AddSpec({
    required this.url, required this.headers, required this.startNow, required this.scheduled, this.name,
    this.folderUri, this.kind, this.pageUrl, this.cookies, this.userAgent, this.username, this.password, this.parts,
    this.speedLimit, this.wifiOnly, this.maxAttempts, this.checksumType, this.checksum, this.allowBadCert,
    this.allowWebPage, this.onDuplicateFile, this.stream,
  });
  final String url;
  final List<HeaderPair> headers;
  final bool startNow;
  final bool scheduled;
  final String? name;
  final String? folderUri;
  final FileKind? kind;
  final String? pageUrl;
  final String? cookies;
  final String? userAgent;
  final String? username;
  final String? password;
  final int? parts;
  final int? speedLimit;
  final bool? wifiOnly;
  final int? maxAttempts;
  final String? checksumType;
  final String? checksum;
  final bool? allowBadCert;
  final bool? allowWebPage;

  /// number, replace or skip.
  final String? onDuplicateFile;
  final StreamChoice? stream;
}

class CommandResult {
  CommandResult({required this.ok, this.id, this.errorId, this.errorArgs});
  final bool ok;
  final int? id;
  final String? errorId;
  final Map<String, String>? errorArgs;
}

class PartInfo {
  PartInfo({required this.index, required this.start, required this.end, required this.done, required this.active, required this.speed});
  final int index;
  final int start;
  final int end;
  final int done;
  final bool active;

  /// Bytes per second, 0 while it waits for a connection.
  final int speed;
}

/// Pieces of a stream, squeezed into at most 48 cells of 0 to 100.
class TrackInfo {
  TrackInfo({required this.role, required this.label, required this.bytes, required this.piecesDone, required this.piecesTotal, required this.cells});

  /// video, audio or subtitle.
  final String role;
  final String label;
  final int bytes;
  final int piecesDone;
  final int piecesTotal;
  final Uint8List cells;
}

class DlDetails {
  DlDetails({
    required this.row, required this.url, required this.folderLabel, required this.parts, required this.tracks,
    required this.headers, required this.avgSpeed, required this.activeMs, required this.retries, required this.warnings,
    this.finalUrl, this.pageUrl, this.userAgent, this.speedLimit, this.partsLimit, this.checksumType,
    this.expectedChecksum, this.actualChecksum, this.checksumOk, this.startedAt, this.httpCode, this.quality,
    this.container, this.fileUri, this.fileMissing,
  });
  final DlRow row;
  final String url;
  final String folderLabel;
  final List<PartInfo> parts;
  final List<TrackInfo> tracks;
  final List<HeaderPair> headers;
  final int avgSpeed;
  final int activeMs;
  final int retries;

  /// gaps, tsFallback.
  final List<String> warnings;
  final String? finalUrl;
  final String? pageUrl;
  final String? userAgent;
  final int? speedLimit;
  final int? partsLimit;
  final String? checksumType;
  final String? expectedChecksum;
  final String? actualChecksum;
  final bool? checksumOk;
  final int? startedAt;
  final int? httpCode;
  final String? quality;
  final String? container;
  final String? fileUri;
  final bool? fileMissing;
}

// ── Downloads ────────────────────────────────────────────────────────────

@HostApi()
abstract class DownloadsApi {
  /// Checks one link without adding it. Problems come back in `errorId`.
  @async
  ProbeInfo probe(String url, List<HeaderPair> headers, String? cookies, String? userAgent);

  /// Finds links in free text, a list or a pattern such as `file[01-20].zip`.
  @async
  List<String> parseLinks(String text);
  @async
  CommandResult add(AddSpec spec);
  @async
  List<CommandResult> addMany(List<AddSpec> specs);

  @async
  List<DlRow> list(DlQuery query);
  @async
  DlRow? row(int id);
  @async
  DlDetails? details(int id);
  @async
  DlCounts counts();

  /// All of these are safe to repeat. An empty list means every download.
  @async
  CommandResult start(List<int> ids);
  @async
  CommandResult pause(List<int> ids);

  /// Hides the rows at once. The delete runs when the undo time ends.
  @async
  CommandResult remove(List<int> ids, bool deleteFiles);
  @async
  CommandResult undoRemove(List<int> ids);
  @async
  CommandResult removeFinished();

  @async
  CommandResult rename(int id, String name);
  @async
  CommandResult move(int id, String folderUri);
  @async
  CommandResult setSpeedLimit(int id, int? bytesPerSec);
  @async
  CommandResult setScheduled(List<int> ids, bool scheduled);

  /// Moves a waiting download before another one, or to the end when null.
  @async
  CommandResult reorder(int id, int? beforeId);
  @async
  CommandResult editSpec(int id, AddSpec spec);
  @async
  CommandResult refreshLink(int id, String url);
  @async
  CommandResult redownload(int id);
  @async
  CommandResult verify(int id, String? type, String? expected);
  @async
  CommandResult setSignIn(int id, String username, String password, bool saveForSite);
  @async
  CommandResult fix(int id, FixAction action);
  @async
  CommandResult open(int id);
  @async
  CommandResult share(List<int> ids);

  /// Shows the folder of a finished file in the Files app.
  @async
  CommandResult openFolder(int id);

  /// Shares the links as text, one per line.
  @async
  CommandResult shareLinks(List<int> ids);
  @async
  String exportLinks();
}

// ── Streams ──────────────────────────────────────────────────────────────

class StreamOption {
  StreamOption({required this.id, required this.label, required this.bytes, required this.selected, this.height, this.bandwidth, this.language, this.codecs});
  final String id;
  final String label;

  /// Estimate, -1 when unknown.
  final int bytes;
  final bool selected;
  final int? height;
  final int? bandwidth;
  final String? language;
  final String? codecs;
}

class StreamInfo {
  StreamInfo({required this.type, required this.title, required this.video, required this.audio, required this.subtitles, required this.durationMs, this.errorId});
  final DlType type;
  final String title;
  final List<StreamOption> video;
  final List<StreamOption> audio;
  final List<StreamOption> subtitles;
  final int durationMs;

  /// E-10 protected, E-11 live, and so on.
  final String? errorId;
}

class StreamChoice {
  StreamChoice({required this.type, required this.subtitleIds, this.videoId, this.audioId});
  final DlType type;
  final List<String> subtitleIds;
  final String? videoId;
  final String? audioId;
}

@HostApi()
abstract class StreamsApi {
  @async
  StreamInfo inspect(String url, List<HeaderPair> headers, String? cookies, String? userAgent);
}

// ── Torrents ─────────────────────────────────────────────────────────────

class TorrentFile {
  TorrentFile({required this.index, required this.path, required this.size, required this.doneBytes, required this.priority});
  final int index;

  /// Inside the torrent, parted by `/`. Never starts with one.
  final String path;
  final int size;
  final int doneBytes;

  /// 0 don't download, 1 normal, 2 first.
  final int priority;
}

/// What a magnet link or torrent file holds, before it is added.
class TorrentMeta {
  TorrentMeta({
    required this.source, required this.infoHash, required this.name, required this.totalBytes, required this.files,
    required this.folderLabel, required this.freeBytes, this.duplicateOf, this.errorId, this.errorArgs,
  });

  /// Pass this back in [TorrentSpec.source].
  final String source;
  final String infoHash;
  final String name;
  final int totalBytes;
  final List<TorrentFile> files;
  final String folderLabel;
  final int freeBytes;

  /// Id of a download with the same info hash.
  final int? duplicateOf;

  /// E-55 no details in 2 minutes, E-58 not a torrent, or a link error.
  final String? errorId;
  final Map<String, String>? errorArgs;
}

class TorrentSpec {
  TorrentSpec({required this.source, required this.startNow, required this.scheduled, this.folderUri, this.fileIndexes, this.sequential});

  /// A magnet link, or the `source` of a [TorrentMeta].
  final String source;
  final bool startNow;
  final bool scheduled;
  final String? folderUri;

  /// Null means every file.
  final List<int>? fileIndexes;

  /// Null means use `tr.sequential`.
  final bool? sequential;
}

class SeedLimits {
  SeedLimits({required this.enabled, required this.ratio, required this.minutes, required this.wifiOnly});
  final bool enabled;

  /// 0 means no limit, for both.
  final double ratio;
  final int minutes;
  final bool wifiOnly;
}

class TorrentPeer {
  TorrentPeer({required this.address, required this.encrypted, required this.downSpeed, required this.percent});
  final String address;
  final bool encrypted;
  final int downSpeed;

  /// 0 to 1000 of the file.
  final int percent;
}

class TorrentTracker {
  TorrentTracker({required this.url, required this.status, required this.seeds, required this.peers, this.nextAt});
  final String url;

  /// working, updating, waiting or failing.
  final String status;

  /// -1 when the tracker doesn't say.
  final int seeds;
  final int peers;
  final int? nextAt;
}

class TorrentDetails {
  TorrentDetails({
    required this.live, required this.infoHash, required this.magnet, required this.pieceCount, required this.pieceSize, required this.cells,
    required this.uploaded, required this.sequential, required this.isPrivate, required this.limits, required this.files,
    required this.peers, required this.trackers,
  });
  final TorrentLive live;
  final String infoHash;
  final String magnet;

  /// 0 until the file list is known.
  final int pieceCount;
  final int pieceSize;

  /// Pieces squeezed into at most 48 cells of 0 to 100.
  final Uint8List cells;
  final int uploaded;
  final bool sequential;
  final bool isPrivate;
  final SeedLimits limits;
  final List<TorrentFile> files;

  /// Empty while `tr.showPeers` is off.
  final List<TorrentPeer> peers;
  final List<TorrentTracker> trackers;
}

/// Pause, start, remove, move and the rest are in [DownloadsApi].
@HostApi()
abstract class TorrentsApi {
  /// Reads a magnet link, an info hash, a web link to a torrent file or a content uri.
  /// A magnet link waits up to 2 minutes for its file list. Problems come back in `errorId`.
  @async
  TorrentMeta open(String source);

  /// Ends a waiting [open]. It then returns with E-55.
  @async
  void cancelOpen(String source);

  /// Android's file picker, then [open]. Null when nothing was picked.
  @async
  TorrentMeta? pickFile();
  @async
  CommandResult add(TorrentSpec spec);

  /// Null when it is not a torrent.
  @async
  TorrentDetails? details(int id);
  @async
  CommandResult setPriority(int id, List<int> fileIndexes, int priority);

  /// Tracker addresses in free text, one per line.
  @async
  CommandResult addTrackers(int id, String text);
  @async
  CommandResult removeTracker(int id, String url);
  @async
  CommandResult reannounce(int id);
  @async
  CommandResult recheck(int id);
  @async
  CommandResult setSequential(int id, bool sequential);

  /// Null goes back to the settings.
  @async
  CommandResult setLimits(int id, SeedLimits? limits);
  @async
  CommandResult stopSharing(int id);

  /// Saves the torrent file into the download's folder.
  @async
  CommandResult saveTorrentFile(int id);
}

// ── Queue and schedule ───────────────────────────────────────────────────

class ScheduleState {
  ScheduleState({required this.enabled, required this.exactAllowed, required this.batteryUnrestricted, this.nextStart});
  final bool enabled;
  final bool exactAllowed;
  final bool batteryUnrestricted;
  final int? nextStart;
}

/// One line of "Why isn't it running?".
class BlockReason {
  BlockReason({required this.id, required this.ok, required this.count});

  /// wifiOnly, battery, exactAlarm, notifications, space, dataLimit, paused, slots, offline.
  final String id;
  final bool ok;
  final int count;
}

@HostApi()
abstract class QueueApi {
  @async
  ScheduleState schedule();
  @async
  List<BlockReason> whyNotRunning();
}

// ── Settings ─────────────────────────────────────────────────────────────

/// Values are bool, int, double, String or a list of them. Keys, defaults and
/// limits come from assets/settings.json. Kotlin checks every write.
@HostApi()
abstract class SettingsApi {
  @async
  Map<String, Object?> getAll();

  /// False when the value is not allowed. Secrets are write-only.
  @async
  bool set(String key, Object? value);
  @async
  void resetAll();
}

// ── Browser ──────────────────────────────────────────────────────────────

class BrowserTab {
  BrowserTab({required this.id, required this.title, required this.url, required this.incognito, required this.active, this.thumbPath});
  final int id;
  final String title;
  final String url;
  final bool incognito;
  final bool active;
  final String? thumbPath;
}

class PageState {
  PageState({
    required this.tabId, required this.url, required this.title, required this.loading, required this.progress, required this.canBack,
    required this.canForward, required this.secure, required this.foundCount, required this.blockedCount, required this.bookmarked,
    required this.desktop, required this.blocking, required this.tabCount, required this.incognito, this.errorCode,
  });
  final int tabId;

  /// Empty on the start page.
  final String url;
  final String title;
  final bool loading;
  final int progress;
  final bool canBack;
  final bool canForward;
  final bool secure;
  final int foundCount;
  final int blockedCount;
  final bool bookmarked;
  final bool desktop;
  final bool blocking;
  final int tabCount;
  final bool incognito;
  final String? errorCode;
}

class FoundItem {
  FoundItem({
    required this.id, required this.url, required this.title, required this.kind, required this.size, required this.isProtected,
    required this.likelyAd, this.quality, this.streamType, this.mime, this.hasAudio, this.hasVideo,
  });
  final String id;
  final String url;
  final String title;
  final FileKind kind;
  final int size;
  final bool isProtected;
  final bool likelyAd;
  final String? quality;
  final DlType? streamType;
  final String? mime;
  final bool? hasAudio;
  final bool? hasVideo;
}

class Bookmark {
  Bookmark({required this.id, required this.title, required this.isFolder, required this.childCount, this.url, this.parentId});
  final int id;
  final String title;
  final bool isFolder;
  final int childCount;
  final String? url;
  final int? parentId;
}

class HistoryItem {
  HistoryItem({required this.id, required this.title, required this.url, required this.visitedAt});
  final int id;
  final String title;
  final String url;
  final int visitedAt;
}

/// Null means "use the setting".
class SiteRule {
  SiteRule({required this.host, this.desktop, this.blocking, this.permissions, this.popups, this.parts, this.maxDownloads});
  final String host;
  final bool? desktop;
  final bool? blocking;
  final String? permissions;
  final String? popups;
  final int? parts;
  final int? maxDownloads;
}

class BlockListInfo {
  BlockListInfo({required this.id, required this.name, required this.url, required this.licence, required this.enabled, required this.rules, this.updatedAt});
  final String id;
  final String name;
  final String url;
  final String licence;
  final bool enabled;
  final int rules;
  final int? updatedAt;
}

@HostApi()
abstract class BrowserApi {
  @async
  PageState state();
  @async
  List<BrowserTab> tabs();
  @async
  int openTab(String? url, bool incognito, bool background);
  void selectTab(int id);
  void closeTab(int id);

  /// Undo for [closeTab], for a few seconds. Never for an incognito tab.
  void reopenTab(int id);
  void closeAllTabs(bool incognito);

  /// An address or search words.
  void load(String input);
  void reload();
  void stop();
  void back();
  void forward();
  void setDesktop(bool on);
  void setBlocking(bool on);

  void findInPage(String text);
  void findNext(bool forward);
  void clearFind();

  @async
  List<FoundItem> found();

  /// Builds a ready AddSpec with the page's cookies, referer and user agent.
  @async
  AddSpec specFor(String foundId);

  /// Answers a BrowserPrompt event.
  void answerPrompt(String promptId, bool allow, bool remember);

  /// Answers a "signIn" prompt. [save] keeps it for this host.
  void signIn(String promptId, String username, String password, bool save);

  /// The page's address, in Android's share sheet.
  void shareLink();

  @async
  List<Bookmark> bookmarks(int? folderId, String? search);
  @async
  int saveBookmark(Bookmark b);
  @async
  void deleteBookmarks(List<int> ids);
  @async
  List<HistoryItem> history(String? search, int offset, int limit);
  @async
  void deleteHistory(List<int> ids);

  /// Any of history, cookies, cache, siteData.
  @async
  void clearData(List<String> what);
  @async
  List<String> suggestions(String text);

  @async
  List<SiteRule> siteRules();
  @async
  void saveSiteRule(SiteRule rule);
  @async
  void deleteSiteRule(String host);

  @async
  List<BlockListInfo> blockLists();
  @async
  CommandResult setBlockList(String id, bool enabled);
  @async
  CommandResult addBlockList(String url);
  @async
  CommandResult updateBlockLists();
  @async
  int blockedThisMonth();
  void addToHomeScreen();
}

// ── Site grabber ─────────────────────────────────────────────────────────

class GrabSpec {
  GrabSpec({required this.urls, required this.kinds, required this.depth, required this.sameSite, required this.maxFiles, this.maxBytes, this.filter});
  final List<String> urls;
  final List<FileKind> kinds;

  /// 0 is this page only.
  final int depth;
  final bool sameSite;
  final int maxFiles;
  final int? maxBytes;
  final String? filter;
}

class GrabFile {
  GrabFile({required this.url, required this.name, required this.kind, required this.size, required this.inList});
  final String url;
  final String name;
  final FileKind kind;
  final int size;
  final bool inList;
}

@HostApi()
abstract class GrabberApi {
  void start(GrabSpec spec);
  void stop();
  @async
  List<GrabFile> results();
}

// ── Backup ───────────────────────────────────────────────────────────────

class BackupInfo {
  BackupInfo({required this.fileName, required this.bytes, required this.createdAt, required this.appVersion, required this.schema, required this.counts, required this.encrypted});
  final String fileName;
  final int bytes;
  final int createdAt;
  final String appVersion;
  final int schema;

  /// Per section name: settings, downloads, bookmarks, history, sites, adRules, schedule, signins.
  final Map<String, int> counts;
  final bool encrypted;
}

class BackupResult {
  BackupResult({required this.ok, this.info, this.errorId, this.uiSettings});
  final bool ok;
  final BackupInfo? info;
  final String? errorId;

  /// After a restore: Flutter's own settings, to be written on the Dart side.
  final Map<String, Object?>? uiSettings;
}

@HostApi()
abstract class BackupApi {
  /// Opens the system's save dialog.
  @async
  BackupResult export(List<String> sections, String? password, Map<String, Object?> uiSettings);

  /// Opens the system's file picker and reads the manifest only.
  @async
  BackupResult pickAndPreview(String? password);
  @async
  BackupResult restore(List<String> sections, bool replace, String? password);
  @async
  BackupInfo? lastBackup();
  @async
  CommandResult importFromOtherApp();
}

// ── Speed test ───────────────────────────────────────────────────────────

class SpeedResult {
  SpeedResult({required this.at, required this.downBps, required this.upBps, required this.pingMs, required this.network});
  final int at;
  final int downBps;
  final int upBps;
  final int pingMs;

  /// wifi, mobile or other.
  final String network;
}

@HostApi()
abstract class SpeedApi {
  void start(bool pauseDownloads);
  void stop();
  @async
  List<SpeedResult> history();
}

// ── Phone ────────────────────────────────────────────────────────────────

class SystemState {
  SystemState({
    required this.notifications, required this.batteryUnrestricted, required this.exactAlarm, required this.overlay, required this.usageAccess,
    required this.folderOk, required this.folderLabel, required this.freeBytes, required this.totalBytes, required this.network, required this.version, required this.lowRam,
  });
  final bool notifications;
  final bool batteryUnrestricted;
  final bool exactAlarm;
  final bool overlay;
  final bool usageAccess;
  final bool folderOk;
  final String folderLabel;
  final int freeBytes;
  final int totalBytes;

  /// wifi, mobile, other or none.
  final String network;
  final String version;
  final bool lowRam;
}

class FolderPick {
  FolderPick({required this.uri, required this.label, required this.freeBytes});
  final String uri;
  final String label;
  final int freeBytes;
}

class KindBytes {
  KindBytes({required this.kind, required this.bytes, required this.count});
  final FileKind kind;
  final int bytes;
  final int count;
}

class HostBytes {
  HostBytes({required this.host, required this.bytes});
  final String host;
  final int bytes;
}

class Stats {
  Stats({required this.bytes, required this.files, required this.failed, required this.avgSpeed, required this.days, required this.byKind, required this.topHosts});
  final int bytes;
  final int files;
  final int failed;
  final int avgSpeed;

  /// Oldest first, one entry per day.
  final List<int> days;
  final List<KindBytes> byKind;
  final List<HostBytes> topHosts;
}

@HostApi()
abstract class SystemApi {
  @async
  SystemState state();
  @async
  bool requestNotifications();

  /// battery, exactAlarm, overlay, usageAccess, notifications, network, storage, notificationSounds, app.
  void openSettings(String page);
  @async
  FolderPick? pickFolder();

  /// Plain text from a file the person picks. Null when cancelled.
  @async
  String? pickTextFile();
  @async
  bool saveTextFile(String name, String text);

  /// Read only when the person taps.
  @async
  String? readClipboard();
  @async
  List<KindBytes> storageUse();
  @async
  void clearWorkFiles();
  @async
  Stats stats(int days);
  @async
  CommandResult shareLog();
  void openUrl(String url);
  void addTile(String tile);
  void pinShortcut(String shortcut);

  /// A link, page or action that opened the app. Cleared once read.
  @async
  LaunchAction? takeLaunchAction();
}

/// kind: add, addMany, browser, download, queue, fix, pasteLink, newTab, incognito, torrent.
/// For torrent, `text` is what [TorrentsApi.open] takes.
class LaunchAction {
  LaunchAction({required this.kind, this.text, this.id});
  final String kind;
  final String? text;
  final int? id;
}

// ── Kotlin to Flutter ────────────────────────────────────────────────────

sealed class TrawlEvent {}

/// Sent up to 4 times a second for visible rows, once a second otherwise.
class ProgressEvent extends TrawlEvent {
  ProgressEvent({required this.items, required this.totalSpeed});
  final List<DlProgress> items;
  final int totalSpeed;
}

/// A row was added or changed state. Rows gone from the list are in `removed`.
class RowsEvent extends TrawlEvent {
  RowsEvent({required this.changed, required this.removed, required this.counts});
  final List<DlRow> changed;
  final List<int> removed;
  final DlCounts counts;
}

class PageEvent extends TrawlEvent {
  PageEvent({required this.state});
  final PageState state;
}

/// The page asks for something. type: camera, microphone, location, popup, externalApp, download, blockList, signIn, image.
class BrowserPromptEvent extends TrawlEvent {
  BrowserPromptEvent({required this.promptId, required this.type, required this.host, this.detail, this.spec});
  final String promptId;
  final String type;
  final String host;
  final String? detail;
  final AddSpec? spec;
}

class GrabEvent extends TrawlEvent {
  GrabEvent({required this.files, required this.pagesRead, required this.pagesTotal, required this.running});
  final int files;
  final int pagesRead;
  final int pagesTotal;
  final bool running;
}

/// phase: ping, download, upload, done, failed, stopped.
class SpeedEvent extends TrawlEvent {
  SpeedEvent({required this.phase, required this.bps, required this.fraction, this.result, this.pingMs, this.secondsLeft});
  final String phase;
  final int bps;
  final double fraction;
  final SpeedResult? result;

  /// Set once the ping phase is over.
  final int? pingMs;

  /// Of the running phase.
  final int? secondsLeft;
}

class SystemEvent extends TrawlEvent {
  SystemEvent({required this.state});
  final SystemState state;
}

/// Something to say in a snack bar or page: an error id with its values, or listReset.
class MessageEvent extends TrawlEvent {
  MessageEvent({required this.id, required this.args, this.downloadId});
  final String id;
  final Map<String, String> args;
  final int? downloadId;
}

class LaunchEvent extends TrawlEvent {
  LaunchEvent({required this.action});
  final LaunchAction action;
}

@HostApi()
abstract class TrawlEvents {
  Stream<TrawlEvent> events();
}

/// The UI tells Kotlin what is on screen, so progress is sent only for that.
@HostApi()
abstract class VisibilityApi {
  void setVisible(List<int> ids, bool foreground);
}
