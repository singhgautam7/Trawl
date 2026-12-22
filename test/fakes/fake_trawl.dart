// An in-memory Trawl: every host API and the event stream, holding the ten downloads the
// design boards use. For screen tests (`overrides`) and for running the app on demo data.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/core/data/downloads.dart';
import 'package:trawl/core/settings/setting_def.dart';

const _mb = 1024 * 1024;
const _gb = 1024 * _mb;

CommandResult ok([int? id]) => CommandResult(ok: true, id: id);

DlRow _row(
  int id,
  String name,
  DlState state, {
  DlType type = DlType.http,
  FileKind kind = FileKind.other,
  int total = -1,
  int done = 0,
  int speed = 0,
  int eta = -1,
  int percent = -1,
  String host = 'files.example.com',
  String? errorId,
  String? waitReason,
  int? queuePos,
  int? completedAt,
  bool wifiOnly = false,
  bool canResume = true,
}) => DlRow(
  id: id,
  type: type,
  state: state,
  kind: kind,
  name: name,
  totalBytes: total,
  doneBytes: done,
  speed: speed,
  etaSec: eta,
  percent: percent,
  addedAt: DateTime.now().subtract(Duration(hours: 12 - id)).millisecondsSinceEpoch,
  host: host,
  canResume: canResume,
  wifiOnly: wifiOnly,
  scheduled: false,
  errorId: errorId,
  waitReason: waitReason,
  queuePos: queuePos,
  completedAt: completedAt,
);

int _today(int h, int m) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day, h, m).millisecondsSinceEpoch;
}

/// The ten rows of Downloads.dc.html, ids 1 to 10, in the order the board lists them.
List<DlRow> sampleRows() => [
  _row(
    1,
    'ubuntu-24.04.2-desktop-amd64.iso',
    DlState.downloading,
    total: (5.9 * _gb).round(),
    done: (3.7 * _gb).round(),
    speed: (8.4 * _mb).round(),
    eta: 240,
    percent: 627,
    host: 'releases.ubuntu.com',
  ),
  _row(
    2,
    'Sintel (2010) 1080p.mp4',
    DlState.merging,
    type: DlType.hls,
    kind: FileKind.video,
    total: 900 * _mb,
    done: 900 * _mb,
    percent: 620,
    host: 'durian.example.org',
  ),
  _row(
    3,
    'photos-goa-trip.zip',
    DlState.waitingForNetwork,
    kind: FileKind.compressed,
    total: 880 * _mb,
    done: 158 * _mb,
    percent: 179,
    waitReason: 'wifi',
    wifiOnly: true,
    host: 'photos.example.com',
  ),
  _row(
    4,
    'setup-tool-v3.apk',
    DlState.failed,
    kind: FileKind.program,
    total: 36 * _mb,
    done: 12 * _mb,
    percent: 333,
    errorId: 'E-05',
    host: 'downloads.example.org',
  ),
  _row(
    5,
    'dataset-2026-q4.zip',
    DlState.paused,
    kind: FileKind.compressed,
    total: (2.3 * _gb).round(),
    done: 640 * _mb,
    percent: 271,
    host: 'data.example.net',
  ),
  _row(
    6,
    'Big Buck Bunny 720p.mp4',
    DlState.completed,
    kind: FileKind.video,
    total: 412 * _mb,
    done: 412 * _mb,
    percent: 1000,
    completedAt: _today(19, 52),
    host: 'peach.example.org',
  ),
  _row(
    7,
    'podcast-ep-148.mp3',
    DlState.queued,
    kind: FileKind.music,
    total: 58 * _mb,
    queuePos: 2,
    percent: 0,
    host: 'podcasts.example.com',
  ),
  _row(
    8,
    'debian-13-netinst.iso',
    DlState.downloading,
    type: DlType.torrent,
    total: 754 * _mb,
    done: 309 * _mb,
    speed: (1.9 * _mb).round(),
    eta: 234,
    percent: 410,
    host: 'cdimage.debian.org',
  ),
  _row(
    9,
    'report-final.pdf',
    DlState.failed,
    kind: FileKind.document,
    errorId: 'E-09',
    host: 'reports.example.com',
    canResume: false,
  ),
  _row(
    10,
    'Lecture 12, Distributed systems.pdf',
    DlState.completed,
    kind: FileKind.document,
    total: (3.4 * _mb).round(),
    done: (3.4 * _mb).round(),
    percent: 1000,
    completedAt: _today(18, 15),
    host: 'uni.example.edu',
  ),
];

SystemState sampleSystem() => SystemState(
  notifications: true,
  batteryUnrestricted: true,
  exactAlarm: true,
  overlay: false,
  usageAccess: false,
  folderOk: true,
  folderLabel: 'Downloads',
  freeBytes: 48 * _gb,
  totalBytes: 128 * _gb,
  network: 'wifi',
  version: '1.0.0',
  lowRam: false,
);

PageState startPage() => PageState(
  tabId: 1,
  url: '',
  title: '',
  loading: false,
  progress: 0,
  canBack: false,
  canForward: false,
  secure: false,
  foundCount: 0,
  blockedCount: 0,
  bookmarked: false,
  desktop: false,
  blocking: true,
  tabCount: 1,
  incognito: false,
);

class FakeTrawl {
  /// [catalog] lets the fake settings API refuse values as Kotlin does.
  FakeTrawl({List<DlRow>? rows, this.catalog}) {
    for (final r in rows ?? sampleRows()) {
      this.rows[r.id] = r;
    }
    _events = StreamController<TrawlEvent>.broadcast(
      onListen: () => scheduleMicrotask(() {
        emit(RowsEvent(changed: this.rows.values.toList(), removed: [], counts: counts()));
        emit(SystemEvent(state: system));
      }),
    );
  }

  final SettingsCatalog? catalog;
  final rows = <int, DlRow>{};
  final trash = <int, DlRow>{};
  late final StreamController<TrawlEvent> _events;
  SystemState system = sampleSystem();
  PageState page = startPage();
  final engineSettings = <String, Object?>{};
  LaunchAction? launch;

  /// What the UI told Kotlin is on screen, newest last.
  final visibleCalls = <(List<int>, bool)>[];

  /// Names of commands received, such as `pause:[1]`, for tests to check.
  final log = <String>[];

  /// Set to make the next settings `set` answer false.
  bool refuseSettings = false;

  void emit(TrawlEvent e) => _events.add(e);

  /// Counts as Kotlin would answer them.
  DlCounts counts() => DlCounts(
    byTab: {for (final t in ListTab.values) t: rows.values.where((r) => tabMatches(t, r)).length},
    totalSpeed: rows.values.fold(0, (s, r) => s + r.speed),
  );

  /// Changes rows and tells listeners, as the engine does.
  void update(Iterable<int> ids, DlRow Function(DlRow) change) {
    final changed = <DlRow>[];
    for (final id in ids.isEmpty ? rows.keys.toList() : ids) {
      final r = rows[id];
      if (r != null) changed.add(rows[id] = change(r));
    }
    emit(RowsEvent(changed: changed, removed: [], counts: counts()));
  }

  void removeRows(Iterable<int> ids) {
    final gone = [
      for (final id in ids)
        if (rows.containsKey(id)) id,
    ];
    for (final id in gone) {
      trash[id] = rows.remove(id)!;
    }
    emit(RowsEvent(changed: [], removed: gone, counts: counts()));
  }

  late final downloads = FakeDownloads(this);
  late final settings = FakeSettings(this);
  late final browser = FakeBrowser(this);
  late final systemApi = FakeSystem(this);
  late final events = FakeEvents(this);

  List<Override> get overrides => [
    downloadsApiProvider.overrideWithValue(downloads),
    streamsApiProvider.overrideWithValue(FakeStreams()),
    queueApiProvider.overrideWithValue(FakeQueue()),
    settingsApiProvider.overrideWithValue(settings),
    browserApiProvider.overrideWithValue(browser),
    grabberApiProvider.overrideWithValue(FakeGrabber()),
    backupApiProvider.overrideWithValue(FakeBackup()),
    speedApiProvider.overrideWithValue(FakeSpeed()),
    systemApiProvider.overrideWithValue(systemApi),
    eventsApiProvider.overrideWithValue(events),
    visibilityApiProvider.overrideWithValue(FakeVisibility(this)),
  ];
}

DlRow copyRow(DlRow r, {DlState? state, int? speed, bool clearError = false}) => DlRow(
  id: r.id,
  type: r.type,
  state: state ?? r.state,
  kind: r.kind,
  name: r.name,
  totalBytes: r.totalBytes,
  doneBytes: r.doneBytes,
  speed: speed ?? r.speed,
  etaSec: r.etaSec,
  percent: r.percent,
  addedAt: r.addedAt,
  host: r.host,
  canResume: r.canResume,
  wifiOnly: r.wifiOnly,
  scheduled: r.scheduled,
  errorId: clearError ? null : r.errorId,
  errorArgs: r.errorArgs,
  waitReason: r.waitReason,
  queuePos: r.queuePos,
  retryAt: r.retryAt,
  startAt: r.startAt,
  completedAt: r.completedAt,
  mime: r.mime,
);

class FakeDownloads extends DownloadsApi {
  FakeDownloads(this.t);
  final FakeTrawl t;
  final detailsCalls = <int>[];
  final listCalls = <DlQuery>[];

  @override
  Future<List<DlRow>> list(DlQuery q) async {
    listCalls.add(q);
    final text = (q.text ?? '').toLowerCase();
    final out = t.rows.values.where((r) => queryMatches(q, r) && r.name.toLowerCase().contains(text)).toList();
    out.sort(
      (a, b) => switch (q.sort) {
        SortBy.oldest => a.addedAt.compareTo(b.addedAt),
        SortBy.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        SortBy.size => b.totalBytes.compareTo(a.totalBytes),
        _ => b.addedAt.compareTo(a.addedAt),
      },
    );
    return out;
  }

  @override
  Future<DlRow?> row(int id) async => t.rows[id];

  @override
  Future<DlDetails?> details(int id) async {
    detailsCalls.add(id);
    final r = t.rows[id];
    if (r == null) return null;
    return DlDetails(
      row: r,
      url: 'https://${r.host}/${Uri.encodeComponent(r.name)}',
      folderLabel: 'Downloads',
      parts: [],
      tracks: [],
      headers: [],
      avgSpeed: r.speed,
      activeMs: 0,
      retries: 0,
      warnings: [],
    );
  }

  @override
  Future<DlCounts> counts() async => t.counts();

  @override
  Future<CommandResult> start(List<int> ids) async {
    t.log.add('start:$ids');
    t.update(
      ids,
      (r) => const {DlState.paused, DlState.failed, DlState.needsAction}.contains(r.state)
          ? copyRow(r, state: DlState.queued, clearError: true)
          : r,
    );
    return ok();
  }

  @override
  Future<CommandResult> pause(List<int> ids) async {
    t.log.add('pause:$ids');
    t.update(
      ids,
      (r) =>
          r.state == DlState.completed || r.state == DlState.failed ? r : copyRow(r, state: DlState.paused, speed: 0),
    );
    return ok();
  }

  @override
  Future<CommandResult> remove(List<int> ids, bool deleteFiles) async {
    t.log.add('remove:$ids');
    t.removeRows(ids.isEmpty ? t.rows.keys.toList() : ids);
    return ok();
  }

  @override
  Future<CommandResult> undoRemove(List<int> ids) async {
    t.log.add('undoRemove:$ids');
    final back = [
      for (final id in ids)
        if (t.trash.containsKey(id)) t.trash.remove(id)!,
    ];
    for (final r in back) {
      t.rows[r.id] = r;
    }
    t.emit(RowsEvent(changed: back, removed: [], counts: t.counts()));
    return ok();
  }

  @override
  Future<CommandResult> removeFinished() async {
    t.log.add('removeFinished');
    t.removeRows([
      for (final r in t.rows.values)
        if (r.state == DlState.completed) r.id,
    ]);
    return ok();
  }

  @override
  Future<CommandResult> fix(int id, FixAction action) async {
    t.log.add('fix:$id:${action.name}');
    t.update([id], (r) => copyRow(r, state: DlState.queued, clearError: true));
    return ok();
  }

  @override
  Future<CommandResult> add(AddSpec spec) async {
    t.log.add('add:${spec.url}');
    return ok(t.rows.keys.fold<int>(0, (m, id) => id > m ? id : m) + 1);
  }

  @override
  Future<ProbeInfo> probe(String url, List<HeaderPair> headers, String? cookies, String? userAgent) async => ProbeInfo(
    url: url,
    finalUrl: url,
    name: Uri.parse(url).pathSegments.lastOrNull ?? 'file',
    size: 10 * _mb,
    canResume: true,
    kind: FileKind.other,
    folderLabel: 'Downloads',
    freeBytes: t.system.freeBytes,
  );

  @override
  Future<List<String>> parseLinks(String text) async =>
      RegExp(r'https?://\S+').allMatches(text).map((m) => m[0]!).toList();
  @override
  Future<List<CommandResult>> addMany(List<AddSpec> specs) async => [for (final s in specs) await add(s)];
  @override
  Future<CommandResult> rename(int id, String name) async => ok();
  @override
  Future<CommandResult> move(int id, String folderUri) async => ok();
  @override
  Future<CommandResult> setSpeedLimit(int id, int? bytesPerSec) async => ok();
  @override
  Future<CommandResult> setScheduled(List<int> ids, bool scheduled) async => ok();
  @override
  Future<CommandResult> reorder(int id, int? beforeId) async => ok();
  @override
  Future<CommandResult> editSpec(int id, AddSpec spec) async => ok();
  @override
  Future<CommandResult> refreshLink(int id, String url) async => ok();
  @override
  Future<CommandResult> redownload(int id) async => ok();
  @override
  Future<CommandResult> verify(int id, String? type, String? expected) async => ok();
  @override
  Future<CommandResult> setSignIn(int id, String username, String password, bool saveForSite) async => ok();
  @override
  Future<CommandResult> open(int id) async => ok();
  @override
  Future<CommandResult> share(List<int> ids) async => ok();
  @override
  Future<String> exportLinks() async => t.rows.values.map((r) => 'https://${r.host}/${r.name}').join('\n');
}

class FakeStreams extends StreamsApi {
  @override
  Future<StreamInfo> inspect(String url, List<HeaderPair> headers, String? cookies, String? userAgent) async =>
      StreamInfo(type: DlType.hls, title: 'Sample', video: [], audio: [], subtitles: [], durationMs: 0);
}

class FakeQueue extends QueueApi {
  @override
  Future<ScheduleState> schedule() async =>
      ScheduleState(enabled: false, exactAllowed: true, batteryUnrestricted: true);
  @override
  Future<List<BlockReason>> whyNotRunning() async => [];
}

class FakeSettings extends SettingsApi {
  FakeSettings(this.t);
  final FakeTrawl t;

  @override
  Future<Map<String, Object?>> getAll() async {
    final cat = t.catalog;
    return {
      if (cat != null)
        for (final d in cat.byKey.values)
          if (d.hasValue && d.store == SettingStore.engine && !d.secret) d.key: d.defaultValue,
      // A secret that is set reads back as true.
      ...t.engineSettings,
    };
  }

  @override
  Future<bool> set(String key, Object? value) async {
    final d = t.catalog?.byKey[key];
    if (t.refuseSettings || (t.catalog != null && (d == null || !d.isValid(value)))) return false;
    t.engineSettings[key] = d?.secret == true ? true : value;
    return true;
  }

  @override
  Future<void> resetAll() async => t.engineSettings.clear();
}

class FakeBrowser extends BrowserApi {
  FakeBrowser(this.t);
  final FakeTrawl t;
  final _bookmarks = <Bookmark>[];
  final _history = <HistoryItem>[];

  @override
  Future<PageState> state() async => t.page;
  @override
  Future<List<BrowserTab>> tabs() async => [
    BrowserTab(id: t.page.tabId, title: t.page.title, url: t.page.url, incognito: t.page.incognito, active: true),
  ];
  @override
  Future<int> openTab(String? url, bool incognito, bool background) async => t.page.tabId + 1;
  @override
  Future<void> selectTab(int id) async {}
  @override
  Future<void> closeTab(int id) async {}
  @override
  Future<void> closeAllTabs(bool incognito) async {}
  @override
  Future<void> load(String input) async {
    t.page = PageState(
      tabId: t.page.tabId,
      url: input,
      title: input,
      loading: false,
      progress: 100,
      canBack: true,
      canForward: false,
      secure: input.startsWith('https'),
      foundCount: 0,
      blockedCount: 0,
      bookmarked: false,
      desktop: false,
      blocking: true,
      tabCount: 1,
      incognito: false,
    );
    _history.add(
      HistoryItem(id: _history.length + 1, title: input, url: input, visitedAt: DateTime.now().millisecondsSinceEpoch),
    );
    t.emit(PageEvent(state: t.page));
  }

  @override
  Future<void> reload() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> back() async {}
  @override
  Future<void> forward() async {}
  @override
  Future<void> setDesktop(bool on) async {}
  @override
  Future<void> setBlocking(bool on) async {}
  @override
  Future<void> findInPage(String text) async {}
  @override
  Future<void> findNext(bool forward) async {}
  @override
  Future<void> clearFind() async {}
  @override
  Future<List<FoundItem>> found() async => [];
  @override
  Future<AddSpec> specFor(String foundId) async => AddSpec(url: foundId, headers: [], startNow: true, scheduled: false);
  @override
  Future<void> answerPrompt(String promptId, bool allow, bool remember) async => t.log.add('prompt:$promptId:$allow');
  @override
  Future<void> signIn(String promptId, String username, String password, bool save) async => t.log.add('signIn:$promptId');
  @override
  Future<void> shareLink() async => t.log.add('shareLink');
  @override
  Future<List<Bookmark>> bookmarks(int? folderId, String? search) async => _bookmarks
      .where((b) => b.parentId == folderId && (search == null || b.title.toLowerCase().contains(search.toLowerCase())))
      .toList();
  @override
  Future<int> saveBookmark(Bookmark b) async {
    final id = _bookmarks.length + 1;
    _bookmarks.add(
      Bookmark(
        id: id,
        title: b.title,
        isFolder: b.isFolder,
        childCount: b.childCount,
        url: b.url,
        parentId: b.parentId,
      ),
    );
    return id;
  }

  @override
  Future<void> deleteBookmarks(List<int> ids) async => _bookmarks.removeWhere((b) => ids.contains(b.id));
  @override
  Future<List<HistoryItem>> history(String? search, int offset, int limit) async =>
      _history.reversed.skip(offset).take(limit).toList();
  @override
  Future<void> deleteHistory(List<int> ids) async => _history.removeWhere((h) => ids.contains(h.id));
  @override
  Future<void> clearData(List<String> what) async {
    if (what.contains('history')) _history.clear();
  }

  @override
  Future<List<String>> suggestions(String text) async => [];
  @override
  Future<List<SiteRule>> siteRules() async => [];
  @override
  Future<void> saveSiteRule(SiteRule rule) async {}
  @override
  Future<void> deleteSiteRule(String host) async {}
  @override
  Future<List<BlockListInfo>> blockLists() async => [];
  @override
  Future<CommandResult> setBlockList(String id, bool enabled) async => ok();
  @override
  Future<CommandResult> addBlockList(String url) async => ok();
  @override
  Future<CommandResult> updateBlockLists() async => ok();
  @override
  Future<int> blockedThisMonth() async => 0;
  @override
  Future<void> addToHomeScreen() async {}
}

class FakeGrabber extends GrabberApi {
  @override
  Future<void> start(GrabSpec spec) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<List<GrabFile>> results() async => [];
}

class FakeBackup extends BackupApi {
  @override
  Future<BackupResult> export(List<String> sections, String? password, Map<String, Object?> uiSettings) async =>
      BackupResult(ok: true);
  @override
  Future<BackupResult> pickAndPreview(String? password) async => BackupResult(ok: false, errorId: 'E-61');
  @override
  Future<BackupResult> restore(List<String> sections, bool replace, String? password) async => BackupResult(ok: true);
  @override
  Future<BackupInfo?> lastBackup() async => null;
  @override
  Future<CommandResult> importFromOtherApp() async => ok();
}

class FakeSpeed extends SpeedApi {
  @override
  Future<void> start(bool pauseDownloads) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<List<SpeedResult>> history() async => [];
}

class FakeSystem extends SystemApi {
  FakeSystem(this.t);
  final FakeTrawl t;

  @override
  Future<SystemState> state() async => t.system;
  @override
  Future<bool> requestNotifications() async => true;
  @override
  Future<void> openSettings(String page) async => t.log.add('openSettings:$page');
  @override
  Future<FolderPick?> pickFolder() async =>
      FolderPick(uri: 'content://fake/Downloads', label: 'Downloads', freeBytes: t.system.freeBytes);
  @override
  Future<String?> pickTextFile() async => null;
  @override
  Future<bool> saveTextFile(String name, String text) async => true;
  @override
  Future<String?> readClipboard() async => null;
  @override
  Future<List<KindBytes>> storageUse() async => [];
  @override
  Future<void> clearWorkFiles() async {}
  @override
  Future<Stats> stats(int days) async =>
      Stats(bytes: 0, files: 0, failed: 0, avgSpeed: 0, days: List.filled(days, 0), byKind: [], topHosts: []);
  @override
  Future<CommandResult> shareLog() async => ok();
  @override
  Future<void> openUrl(String url) async => t.log.add('openUrl:$url');
  @override
  Future<void> addTile(String tile) async {}
  @override
  Future<void> pinShortcut(String shortcut) async {}
  @override
  Future<LaunchAction?> takeLaunchAction() async {
    final a = t.launch;
    t.launch = null;
    return a;
  }
}

class FakeEvents extends TrawlEvents {
  FakeEvents(this.t);
  final FakeTrawl t;
  @override
  Stream<TrawlEvent> events() => t._events.stream;
}

class FakeVisibility extends VisibilityApi {
  FakeVisibility(this.t);
  final FakeTrawl t;
  @override
  Future<void> setVisible(List<int> ids, bool foreground) async => t.visibleCalls.add((ids, foreground));
}
