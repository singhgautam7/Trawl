// The browser screens on a router with a fake host and a plain box for the web page.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/features/browser/browser_routes.dart';
import 'package:trawl/features/browser/browser_state.dart';
import 'package:trawl/features/grabber/grabber_routes.dart';
import 'package:trawl/features/more/page_kit.dart' show pageNowProvider;

import '../../fakes/fake_trawl.dart';
import '../harness.dart';

export 'package:trawl/core/channel/api.g.dart';
export '../../fakes/fake_trawl.dart';
export '../harness.dart';

const pageKey = Key('web-page');
final now = DateTime(2026, 12, 21, 20, 40);

PageState pageState({
  int tabId = 1,
  String url = 'https://movies.example.org/sintel',
  String title = 'Open Movie Night: Sintel',
  bool loading = false,
  int progress = 100,
  bool canBack = true,
  bool canForward = false,
  int found = 0,
  int blocked = 12,
  bool bookmarked = false,
  int tabs = 3,
  bool incognito = false,
  String? error,
}) => PageState(
  tabId: tabId,
  url: url,
  title: title,
  loading: loading,
  progress: progress,
  canBack: canBack,
  canForward: canForward,
  secure: true,
  foundCount: found,
  blockedCount: blocked,
  bookmarked: bookmarked,
  desktop: false,
  blocking: true,
  tabCount: tabs,
  incognito: incognito,
  errorCode: error,
);

PageState newTab({bool incognito = false, int tabs = 3}) =>
    pageState(url: '', title: '', canBack: false, tabs: tabs, incognito: incognito, blocked: 0);

FoundItem foundItem(String id, {String? quality, int size = 0, FileKind kind = FileKind.video, DlType? stream, bool protected = false, bool? video = true, bool? audio = true, String title = 'Open Movie Night: Sintel'}) =>
    FoundItem(
      id: id,
      url: 'https://media.example.org/sintel/$id/index.m3u8',
      title: title,
      kind: kind,
      size: size,
      isProtected: protected,
      likelyAd: false,
      quality: quality,
      streamType: stream,
      hasVideo: video,
      hasAudio: audio,
    );

List<FoundItem> boardFound() => [
  foundItem('1080', quality: '1080p', size: 1126 * mb),
  foundItem('720', quality: '720p', size: 640 * mb),
  foundItem('480', quality: '480p', size: 310 * mb),
  foundItem('audio', size: 84 * mb, kind: FileKind.music, video: false),
];

Bookmark mark(int id, String title, String url, {int? parent}) =>
    Bookmark(id: id, title: title, isFolder: false, childCount: 0, url: url, parentId: parent);
Bookmark folder(int id, String title, int count) => Bookmark(id: id, title: title, isFolder: true, childCount: count);

HistoryItem visit(int id, String title, String host, DateTime at) =>
    HistoryItem(id: id, title: title, url: 'https://$host/$id', visitedAt: at.millisecondsSinceEpoch);

/// The browser API with data a test sets, and a log of the commands that came.
class Web extends FakeBrowser {
  Web(super.t);
  var tabList = <BrowserTab>[];
  var foundList = <FoundItem>[];
  var marks = <Bookmark>[];
  var visits = <HistoryItem>[];
  var rules = <SiteRule>[];
  var words = <String>[];

  PlatformException? specError;
  /// Every call throws while true.
  var broken = false;

  List<String> get log => t.log;

  Future<T> _do<T>(String line, T value) async {
    if (broken) throw Exception('broken');
    log.add(line);
    return value;
  }

  @override
  Future<PageState> state() async => broken ? throw Exception('broken') : t.page;
  @override
  Future<List<BrowserTab>> tabs() async => broken ? throw Exception('broken') : [...tabList];
  @override
  Future<int> openTab(String? url, bool incognito, bool background) => _do('openTab:$url:$incognito:$background', 9);
  @override
  Future<void> selectTab(int id) => _do('selectTab:$id', null);
  @override
  Future<void> closeTab(int id) async {
    await _do('closeTab:$id', null);
    _closed = [for (final t in tabList) if (t.id == id) t];
    tabList.removeWhere((t) => t.id == id);
  }

  var _closed = <BrowserTab>[];
  @override
  Future<void> reopenTab(int id) async {
    await _do('reopenTab:$id', null);
    tabList.insertAll(0, _closed);
  }

  @override
  Future<void> closeAllTabs(bool incognito) async {
    await _do('closeAll:$incognito', null);
    tabList.removeWhere((t) => t.incognito == incognito);
  }

  @override
  Future<void> load(String input) => _do('load:$input', null);
  @override
  Future<void> reload() => _do('reload', null);
  @override
  Future<void> stop() => _do('stop', null);
  @override
  Future<void> back() => _do('back', null);
  @override
  Future<void> forward() => _do('forward', null);
  @override
  Future<void> setDesktop(bool on) => _do('desktop:$on', null);
  @override
  Future<void> setBlocking(bool on) => _do('blocking:$on', null);
  @override
  Future<void> findInPage(String text) => _do('find:$text', null);
  @override
  Future<void> findNext(bool forward) => _do('findNext:$forward', null);
  @override
  Future<void> clearFind() => _do('clearFind', null);
  @override
  Future<List<FoundItem>> found() async => broken ? throw Exception('broken') : [...foundList];
  @override
  Future<AddSpec> specFor(String foundId) async => specError != null
      ? throw specError!
      : await _do('specFor:$foundId', AddSpec(url: 'https://media.example.org/$foundId', headers: [], startNow: true, scheduled: false));
  @override
  Future<void> answerPrompt(String promptId, bool allow, bool remember) => _do('prompt:$promptId:$allow:$remember', null);
  @override
  Future<void> signIn(String promptId, String username, String password, bool save) => _do('signIn:$promptId:$username:$password:$save', null);
  @override
  Future<void> shareLink() => _do('shareLink', null);
  @override
  Future<List<Bookmark>> bookmarks(int? folderId, String? search) async => broken
      ? throw Exception('broken')
      : [
          for (final b in marks)
            if (search == null ? b.parentId == folderId : b.title.toLowerCase().contains(search.toLowerCase()) || b.url == search) b,
        ];
  @override
  Future<int> saveBookmark(Bookmark b) => _do('saveBookmark:${b.id}:${b.title}:${b.url}:${b.parentId}:${b.isFolder}', 99);
  @override
  Future<void> deleteBookmarks(List<int> ids) async {
    await _do('deleteBookmarks:$ids', null);
    marks.removeWhere((b) => ids.contains(b.id));
  }

  @override
  Future<List<HistoryItem>> history(String? search, int offset, int limit) async => broken
      ? throw Exception('broken')
      : visits.where((h) => search == null || h.title.contains(search)).skip(offset).take(limit).toList();
  @override
  Future<void> deleteHistory(List<int> ids) => _do('deleteHistory:$ids', null);
  @override
  Future<void> clearData(List<String> what) => _do('clearData:$what', null);
  @override
  Future<List<String>> suggestions(String text) async => words;
  @override
  Future<List<SiteRule>> siteRules() async => broken ? throw Exception('broken') : [...rules];
  @override
  Future<void> saveSiteRule(SiteRule r) => _do('saveRule:${r.host}:${r.desktop}:${r.blocking}:${r.popups}:${r.permissions}', null);
  @override
  Future<void> deleteSiteRule(String host) => _do('deleteRule:$host', null);
  @override
  Future<CommandResult> updateBlockLists() => _do('updateBlockLists', CommandResult(ok: true));
  @override
  Future<int> blockedThisMonth() async => 1846;
  @override
  Future<void> addToHomeScreen() => _do('homeScreen', null);
}

class Browser {
  Browser(this.fake, this.web, this.downloads, this.router);
  final FakeTrawl fake;
  final Web web;
  final Scripted downloads;
  final GoRouter router;

  /// How often the web page was built.
  var builds = 0;

  List<String> get log => fake.log;
}

/// Home with [path] pushed over it, so Back can leave.
Future<Browser> openBrowser(
  WidgetTester t, {
  String path = Routes.browser,
  Object? extra,
  PageState? page,
  void Function(Web web)? data,
  Map<String, Object?> engine = const {},
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size size = const Size(360, 780),
  GrabberApi? grabber,
  MotionLevel level = MotionLevel.off,
}) async {
  final fake = FakeTrawl(catalog: catalog)
    ..engineSettings.addAll(engine)
    ..page = page ?? pageState();
  final web = Web(fake);
  data?.call(web);
  final downloads = Scripted(fake);
  late final Browser b;
  final r = await rig(
    t,
    fake: fake,
    downloads: downloads,
    brightness: brightness,
    textScale: textScale,
    size: size,
    level: level,
    routes: [
      ...browserRoutes,
      ...grabberRoutes,
      for (final p in [Routes.downloads, Routes.settingsPagePattern])
        GoRoute(path: p, builder: (_, s) => Scaffold(body: Text('stub ${s.uri}'))),
    ],
    home: (_) => const Center(child: Text('home')),
    overrides: [
      browserApiProvider.overrideWithValue(web),
      pageNowProvider.overrideWithValue(now),
      if (grabber != null) grabberApiProvider.overrideWithValue(grabber),
      pageViewProvider.overrideWithValue((_) {
        b.builds++;
        return const ColoredBox(key: pageKey, color: Color(0xFF14171F), child: SizedBox.expand());
      }),
    ],
  );
  b = Browser(fake, web, downloads, r.router);
  await t.pumpWidget(r.app);
  await t.pump();
  r.router.push(path, extra: extra);
  await t.pumpAndSettle();
  return b;
}

/// A new page state, as Kotlin sends it.
Future<void> send(WidgetTester t, Browser b, TrawlEvent e) async {
  if (e is PageEvent) b.fake.page = e.state;
  b.fake.emit(e);
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Object what) async {
  final f = what is Finder ? what : (what is IconData ? find.byIcon(what) : find.text(what as String));
  await t.ensureVisible(f.first);
  await t.pumpAndSettle();
  await t.tap(f.first);
  await t.pumpAndSettle();
}

/// An icon button by its label.
Finder button(String label) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);

/// Lets snack bars finish, so no timer outlives the test.
Future<void> drain(WidgetTester t) async {
  await t.pump(const Duration(seconds: 12));
  await t.pumpAndSettle();
}
