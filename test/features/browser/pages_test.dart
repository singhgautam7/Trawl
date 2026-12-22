// Tabs, bookmarks, history and site settings.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/core/motion/motion.dart';
import 'package:trawl/core/theme/trawl_tokens.dart' show TrawlIncognito;
import 'package:trawl/features/browser/bookmarks_page.dart';

import 'kit.dart';

List<BrowserTab> tabs() => [
  BrowserTab(id: 1, title: 'Open Movie Night: Sintel', url: 'https://movies.example.org', incognito: false, active: true),
  BrowserTab(id: 2, title: 'Releases', url: 'https://releases.example.org', incognito: false, active: false),
  BrowserTab(id: 3, title: 'Private page', url: 'https://example.org', incognito: true, active: false),
];

/// Long enough for a card to leave and its message to show, not long enough for the message to run out.
Future<void> leave(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('tabs: select, close, new, close all, incognito colours', (t) async {
    final b = await openBrowser(t, data: (w) => w.tabList = tabs());
    await tap(t, button('3 tabs'));
    expect(find.text('Tabs 2'), findsOneWidget);
    expect(find.text('Private page'), findsNothing);
    await tap(t, find.byTooltip('Close tab').at(1));
    expect(find.text('Tabs 1'), findsOneWidget);
    await tap(t, 'Incognito 1');
    final card = find.text('Private page');
    expect(Theme.of(t.element(card)).colorScheme.surface, TrawlIncognito.scheme(const ColorScheme.dark()).surface);
    await tap(t, button('Tab options'));
    await tap(t, 'Close all incognito tabs');
    expect(find.text('Open Movie Night: Sintel'), findsOneWidget); // back to the tabs that are left
    await tap(t, 'Incognito 0');
    await tap(t, button('New tab'));
    expect(b.log, ['closeTab:2', 'closeAll:true', 'openTab:null:true:false']);
    await tap(t, button('2 tabs').evaluate().isEmpty ? button('3 tabs') : button('2 tabs'));
    await tap(t, 'Open Movie Night: Sintel');
    expect(b.log.last, 'selectTab:1');
  });

  testWidgets('a swipe closes a tab, and Undo brings it back', (t) async {
    final b = await openBrowser(t, data: (w) => w.tabList = tabs());
    await tap(t, button('3 tabs'));
    await t.drag(find.text('Releases'), const Offset(-40, 0)); // too short
    await t.pumpAndSettle();
    expect(b.log, isEmpty);
    await t.drag(find.text('Releases'), const Offset(-160, 0));
    await leave(t);
    expect(b.log, ['closeTab:2']);
    expect(find.text('Tabs 1'), findsOneWidget);
    expect(find.text('Tab closed'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(b.log.last, 'reopenTab:2');
    expect(find.text('Tabs 2'), findsOneWidget);
    expect(find.text('Releases'), findsOneWidget);
  });

  testWidgets('Undo still works after the last tab took its screen with it', (t) async {
    final b = await openBrowser(t, data: (w) => w.tabList = tabs().sublist(0, 1));
    await tap(t, button('3 tabs'));
    await t.drag(find.text('Open Movie Night: Sintel').last, const Offset(160, 0));
    await leave(t);
    expect(find.byKey(pageKey), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(b.log, ['closeTab:1', 'reopenTab:1']);
  });

  testWidgets('an incognito tab closes for good', (t) async {
    await openBrowser(t, data: (w) => w.tabList = tabs());
    await tap(t, button('3 tabs'));
    await tap(t, 'Incognito 1');
    await t.tap(find.byTooltip('Close tab'));
    await leave(t);
    expect(find.text('Incognito tab closed'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    await t.pumpAndSettle(); // the message runs out
  });

  testWidgets('closing the last tab ends on the start page', (t) async {
    final b = await openBrowser(t, data: (w) => w.tabList = tabs().sublist(0, 1));
    await tap(t, button('3 tabs'));
    await tap(t, find.byTooltip('Close tab'));
    expect(b.log, ['closeTab:1']);
    expect(find.byKey(pageKey), findsOneWidget);
  });

  testWidgets('closing the last tab beside incognito ones opens a normal one', (t) async {
    final b = await openBrowser(t, data: (w) => w.tabList = tabs().sublist(1));
    await tap(t, button('3 tabs'));
    await tap(t, find.byTooltip('Close tab'));
    expect(b.log, ['closeTab:2', 'openTab:null:false:false']);
    expect(find.byKey(pageKey), findsOneWidget);
  });

  testWidgets('tabs and incognito slide in from their side, and so does another tab', (t) async {
    final b = await openBrowser(t, level: MotionLevel.expressive, data: (w) => w.tabList = tabs());
    double left(Finder f) => t.getTopLeft(f).dx;
    final page = find.byKey(pageKey);
    final rest = left(page);
    b.fake.emit(PageEvent(state: b.fake.page = pageState(tabId: 2)));
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(left(page), greaterThan(rest));
    await t.pumpAndSettle();
    expect(left(page), rest);
    await tap(t, button('3 tabs'));
    await t.tap(find.text('Incognito 1'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    final card = find.text('Private page');
    final moving = left(card);
    await t.pumpAndSettle();
    expect(moving, greaterThan(left(card)));
  });

  testWidgets('a sideways swipe on the address bar changes tab', (t) async {
    final b = await openBrowser(t, data: (w) => w.tabList = tabs());
    await t.fling(find.text('movies.example.org'), const Offset(-200, 0), 1000);
    await t.pumpAndSettle();
    expect(b.log, ['selectTab:2']);
  });

  testWidgets('bookmarks: open, edit, delete, new folder, into a folder', (t) async {
    final b = await openBrowser(
      t,
      path: Routes.bookmarks,
      data: (w) => w.marks = [
        folder(1, 'Courses', 1),
        mark(2, 'Releases', 'https://releases.example.org'),
        mark(3, 'Lecture notes', 'https://courses.example.org', parent: 1),
      ],
    );
    expect(find.text('1 bookmark'), findsOneWidget);
    await tap(t, 'Courses');
    expect(find.text('Lecture notes'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, button('Options'));
    await tap(t, 'Edit');
    await t.enterText(find.byType(TextField).first, 'New releases');
    await tap(t, 'Save');
    await tap(t, button('More options'));
    await tap(t, 'New folder');
    await t.enterText(find.byType(TextField).first, 'Films');
    await tap(t, 'Save');
    await tap(t, button('Options'));
    await tap(t, 'Open in new tab');
    await tap(t, button('Options'));
    await tap(t, 'Delete');
    expect(find.text('Releases'), findsNothing);
    expect(b.log, [
      'saveBookmark:2:New releases:https://releases.example.org:null:false',
      'saveBookmark:0:Films:null:null:true',
      'openTab:https://releases.example.org:false:true',
      'deleteBookmarks:[2]',
    ]);
  });

  testWidgets('opening a bookmark inside a folder returns to the page', (t) async {
    final b = await openBrowser(
      t,
      data: (w) => w.marks = [folder(1, 'Courses', 1), mark(3, 'Lecture notes', 'https://courses.example.org', parent: 1)],
    );
    b.router.push(Routes.bookmarks);
    await t.pumpAndSettle();
    await tap(t, 'Courses');
    await tap(t, 'Lecture notes');
    expect(b.log, ['load:https://courses.example.org']);
    expect(find.byKey(pageKey), findsOneWidget);
    expect(find.byType(BookmarksPage), findsNothing);
  });

  testWidgets('a bookmarks file is read back', (t) async {
    expect(
      parseBookmarksHtml('<DT><A HREF="https://a.example.org/?x=1&amp;y=2" ADD_DATE="1">A &amp; B</A>\n<DT><a href="javascript:1">no</a>'),
      [('A & B', 'https://a.example.org/?x=1&y=2')],
    );
  });

  testWidgets('history: days, delete, open, clear', (t) async {
    final b = await openBrowser(
      t,
      data: (w) => w.visits = [
        visit(1, 'Releases', 'releases.example.org', DateTime(2026, 12, 21, 20, 30)),
        visit(2, 'Podcast', 'audio.example.org', DateTime(2026, 12, 20, 9, 20)),
      ],
    );
    b.router.push(Routes.history);
    await t.pumpAndSettle();
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);
    expect(find.text('releases.example.org \u00b7 8:30 PM'), findsOneWidget);
    await tap(t, button('Delete from history'));
    expect(find.text('TODAY'), findsNothing);
    await tap(t, button('Clear history'));
    await tap(t, 'Cancel');
    await tap(t, 'Podcast');
    expect(b.log, ['deleteHistory:[1]', 'load:https://audio.example.org/2']);
    expect(find.byKey(pageKey), findsOneWidget);
  });

  testWidgets('history is read a page at a time', (t) async {
    await openBrowser(
      t,
      path: Routes.history,
      data: (w) => w.visits = [for (var i = 0; i < 120; i++) visit(i, 'Page $i', 'example.org', now)],
    );
    await t.scrollUntilVisible(find.text('Page 119'), 600, scrollable: find.byType(Scrollable).first, maxScrolls: 100);
    expect(find.text('Page 119'), findsOneWidget);
  });

  testWidgets('site settings: change one and reset it', (t) async {
    final b = await openBrowser(t, path: Routes.siteRules, data: (w) => w.rules = [SiteRule(host: 'movies.example.org', blocking: false)]);
    expect(find.text('Ads allowed'), findsOneWidget);
    await tap(t, 'movies.example.org');
    await tap(t, 'Default');
    await tap(t, 'On');
    await tap(t, 'Reset this site');
    expect(b.log, ['saveRule:movies.example.org:true:false:null:null', 'deleteRule:movies.example.org']);
  });

  testWidgets('site permissions are read and written as kind=answer pairs', (t) async {
    final b = await openBrowser(t, path: Routes.siteRules, data: (w) => w.rules = [SiteRule(host: 'a.org', permissions: 'camera=allow,microphone=block')]);
    expect(find.text('Camera: allowed \u00b7 Microphone: blocked'), findsOneWidget);
    await tap(t, 'a.org');
    await tap(t, 'Block');
    await tap(t, find.text('Allow').last);
    expect(b.log, ['saveRule:a.org:null:null:null:camera=allow,microphone=allow']);
  });

  testWidgets('lists that cannot be read show Try again', (t) async {
    final b = await openBrowser(t);
    b.web.broken = true;
    for (final path in [Routes.bookmarks, Routes.history, Routes.siteRules]) {
      b.router.push(path);
      await t.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget, reason: path);
      b.router.pop();
      await t.pumpAndSettle();
    }
    await tap(t, button('3 tabs'));
    expect(find.text('Try again'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('pages fit 320 dp at 200% text, in dark', (t) async {
    final b = await openBrowser(
      t,
      size: const Size(320, 640),
      textScale: 2,
      brightness: Brightness.dark,
      data: (w) {
        w.tabList = tabs();
        w.marks = [folder(1, 'Courses', 6), mark(2, 'A very long bookmark name that goes on and on', 'https://releases.example.org')];
        w.visits = [visit(1, 'Releases', 'releases.example.org', now)];
        w.rules = [SiteRule(host: 'movies.example.org', blocking: false, desktop: true, popups: 'allow')];
      },
    );
    await tap(t, button('3 tabs'));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    for (final path in [Routes.bookmarks, Routes.history, Routes.siteRules]) {
      b.router.push(path);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: path);
      b.router.pop();
      await t.pumpAndSettle();
    }
  });
}
