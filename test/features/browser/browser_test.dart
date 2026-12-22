import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trawl/features/browser/browser_state.dart';
import 'package:trawl/core/errors/error_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/features/add/editor_sheet.dart';
import 'package:trawl/features/add/quality_sheet.dart';

import 'kit.dart';

void main() {
  testWidgets('bar buttons send their commands', (t) async {
    final b = await openBrowser(t, page: pageState(canForward: true));
    await tap(t, button('Back'));
    await tap(t, button('Forward'));
    await tap(t, button('Reload'));
    await send(t, b, PageEvent(state: pageState(loading: true, progress: 40)));
    await tap(t, button('Stop'));
    expect(b.log, ['back', 'forward', 'reload', 'stop']);
  });

  testWidgets('the address field loads what is typed, and offers suggestions', (t) async {
    final b = await openBrowser(t, data: (w) => w.words = ['open movies']);
    expect(find.text('movies.example.org'), findsOneWidget);
    await tap(t, 'movies.example.org');
    await t.enterText(find.byType(TextField), 'open');
    await t.pumpAndSettle();
    await tap(t, 'open movies');
    await tap(t, 'movies.example.org');
    await t.enterText(find.byType(TextField), 'sintel film');
    await t.testTextInput.receiveAction(TextInputAction.go);
    await t.pumpAndSettle();
    expect(b.log, ['load:open movies', 'load:sintel film']);
  });

  testWidgets('a link from elsewhere loads, and shortcuts open tabs', (t) async {
    final b = await openBrowser(t, extra: 'example.org/file');
    expect(b.log, ['load:example.org/file']);
  });

  testWidgets('incognito shortcut', (t) async {
    final b = await openBrowser(t, extra: 'incognito');
    expect(b.log, ['openTab:null:true:false']);
  });

  testWidgets('sheets, find, progress and found count never rebuild or resize the page', (t) async {
    final b = await openBrowser(t);
    final size = t.getRect(find.byKey(pageKey));
    final builds = b.builds;
    expect(builds, 1);
    void same() {
      expect(t.getRect(find.byKey(pageKey)), size);
      expect(b.builds, builds);
    }

    await send(t, b, PageEvent(state: pageState(loading: true, progress: 10)));
    await send(t, b, PageEvent(state: pageState(loading: true, progress: 70, found: 2)));
    same();
    await tap(t, button('Page tools'));
    same();
    // The keyboard under a sheet or the find bar leaves the page alone.
    t.view.viewInsets = const FakeViewPadding(bottom: 600);
    await t.pumpAndSettle();
    same();
    await tap(t, 'Find in page');
    same();
    await t.enterText(find.byType(TextField), 'film');
    await t.pumpAndSettle();
    same();
    await tap(t, button('Next match'));
    await tap(t, button('Previous match'));
    await tap(t, button('Close find').first);
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pumpAndSettle();
    same();
    expect(b.log, ['find:film', 'findNext:true', 'findNext:false', 'clearFind']);
  });

  testWidgets('bars hide on scroll down and come back at once on scroll up', (t) async {
    final b = await openBrowser(t);
    final shown = t.getRect(find.byKey(pageKey));
    await t.drag(find.byKey(pageKey), const Offset(0, -200));
    await t.pumpAndSettle();
    final hidden = t.getRect(find.byKey(pageKey));
    expect(hidden.height, greaterThan(shown.height));
    expect(button('Page tools').hitTestable(), findsNothing);
    expect(hidden.top, 0);
    final g = await t.startGesture(t.getCenter(find.byKey(pageKey)));
    await g.moveBy(const Offset(0, 30));
    await t.pumpAndSettle();
    await g.up();
    expect(t.getRect(find.byKey(pageKey)), shown);
    expect(b.builds, 1);
  });

  testWidgets('the page is resized once as the bars leave, and never overlapped by them at rest', (t) async {
    await openBrowser(t);
    final page = find.byKey(pageKey);
    final shown = t.getRect(page);
    expect(shown.bottom, lessThanOrEqualTo(t.getRect(button('Page tools')).top));
    await t.drag(page, const Offset(0, -200));
    final heights = <double>{};
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 16));
      heights.add(t.getSize(page).height.roundToDouble());
    }
    expect(heights, hasLength(1));
    expect(heights.single, greaterThan(shown.height));
  });

  testWidgets('bars stay for a screen reader, and for a pinch', (t) async {
    await openBrowser(t);
    final page = find.byKey(pageKey);
    final shown = t.getRect(page);
    final a = await t.startGesture(t.getCenter(page));
    final b = await t.startGesture(t.getCenter(page) + const Offset(40, 40));
    await a.moveBy(const Offset(0, -100));
    await b.moveBy(const Offset(0, -100));
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    expect(t.getRect(page), shown);
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pump();
    await t.drag(page, const Offset(0, -200));
    await t.pumpAndSettle();
    expect(t.getRect(page), shown);
  });

  testWidgets('the address is an ordinary field with no focus ring, never a password one', (t) async {
    await openBrowser(t);
    await tap(t, 'movies.example.org');
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.enableSuggestions, true); // false makes Android ask for the password keyboard
    expect(field.enableIMEPersonalizedLearning, true);
    expect(field.decoration!.focusedBorder, InputBorder.none);
    expect(field.controller!.text, 'https://movies.example.org/sintel');
    await tap(t, button('Close address'));
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a new tab has ways on, and no Reload', (t) async {
    await openBrowser(t, page: newTab());
    expect(button('Reload'), findsNothing);
    for (final (label, route) in [('Bookmarks', '/browser/bookmarks'), ('History', '/browser/history')]) {
      expect(find.text(label), findsOneWidget, reason: route);
    }
    await tap(t, 'Settings');
    expect(find.textContaining('/settings/page'), findsOneWidget);
  });

  testWidgets('a YouTube page says it is not supported', (t) async {
    final b = await openBrowser(t);
    b.fake.emit(MessageEvent(id: 'E-35', args: {'scheme': 'YouTube'}));
    await t.pump();
    await t.pump();
    expect(find.text(errorFor('E-35').variants['scheme']!.replaceFirst('{scheme}', 'YouTube')), findsOneWidget);
    await drain(t);
  });

  testWidgets('a found file the page no longer has says so in table words', (t) async {
    await openBrowser(t, page: pageState(found: 1), data: (w) {
      w.foundList = [foundItem('a', quality: '720p')];
      w.specError = PlatformException(code: 'E-25');
    });
    await tap(t, button('Found files, 1'));
    await t.tap(find.byIcon(Icons.download_rounded).last);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text(errorFor('E-25').message), findsOneWidget);
    await drain(t);
  });

  testWidgets('Back goes back in the page, then closes the tab, then leaves', (t) async {
    final b = await openBrowser(t);
    Future<void> back() async {
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }

    await back();
    expect(b.log, ['back']);
    await send(t, b, PageEvent(state: pageState(canBack: false, tabs: 2)));
    await back();
    expect(b.log.last, 'closeTab:1');
    await send(t, b, PageEvent(state: pageState(canBack: false, tabs: 1)));
    await back();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('Back with no history can go to downloads', (t) async {
    await openBrowser(t, page: pageState(canBack: false), engine: {'br.backNoHistory': 'downloads'});
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('stub /downloads'), findsOneWidget);
  });

  testWidgets('a permission is asked and can be remembered', (t) async {
    final b = await openBrowser(t);
    await send(t, b, BrowserPromptEvent(promptId: 'p1', type: 'camera', host: 'meet.example.org'));
    expect(find.text('meet.example.org wants to use your camera.'), findsOneWidget);
    await tap(t, 'Remember for this site');
    await tap(t, 'Allow');
    await send(t, b, BrowserPromptEvent(promptId: 'p2', type: 'externalApp', host: 'shop.example.org'));
    await tap(t, 'Cancel');
    await send(t, b, BrowserPromptEvent(promptId: 'p3', type: 'location', host: 'map.example.org'));
    await t.tapAt(const Offset(180, 20));
    await t.pumpAndSettle();
    expect(b.log, ['prompt:p1:true:true', 'prompt:p2:false:false', 'prompt:p3:false:false']);
  });

  testWidgets('a blocked pop-up shows a bar', (t) async {
    final b = await openBrowser(t);
    final size = t.getRect(find.byKey(pageKey));
    await send(t, b, BrowserPromptEvent(promptId: 'p1', type: 'popup', host: 'ads.example.org'));
    expect(find.text('Pop-up blocked from ads.example.org'), findsOneWidget);
    expect(t.getRect(find.byKey(pageKey)), size);
    await tap(t, 'Allow');
    await send(t, b, BrowserPromptEvent(promptId: 'p2', type: 'popup', host: 'ads.example.org'));
    await tap(t, find.byType(CloseButton));
    expect(find.textContaining('Pop-up blocked'), findsNothing);
    expect(b.log, ['prompt:p1:true:false', 'prompt:p2:false:false']);
  });

  for (final (name, label, answer) in [('No', 'Not now', false), ('Yes', 'Download', true)]) {
    testWidgets('the block list question: $name is remembered', (t) async {
      final b = await openBrowser(t);
      await send(t, b, BrowserPromptEvent(promptId: 'bl', type: 'blockList', host: ''));
      expect(find.text('Download a block list?'), findsOneWidget);
      await tap(t, label);
      expect(b.log, ['prompt:bl:$answer:true']);
    });
  }

  AddSpec spec() => AddSpec(url: 'https://files.example.org/subs.zip', headers: [], startNow: true, scheduled: false);

  testWidgets('a page sign-in sends what was typed, and closing the sheet cancels', (t) async {
    final b = await openBrowser(t);
    await send(t, b, BrowserPromptEvent(promptId: 's1', type: 'signIn', host: 'files.example.org'));
    expect(find.text('files.example.org asks for a user name and password.'), findsOneWidget);
    await t.enterText(find.byType(TextField).at(find.byType(TextField).evaluate().length - 2), 'ana');
    await t.enterText(find.byType(TextField).last, 'secret');
    await tap(t, 'Save password');
    await tap(t, find.text('Sign in').last); // the first is the title
    await send(t, b, BrowserPromptEvent(promptId: 's2', type: 'signIn', host: 'files.example.org'));
    await tap(t, 'Cancel');
    expect(b.log, ['signIn:s1:ana:secret:true', 'prompt:s2:false:false']);
  });

  testWidgets('an incognito sign-in cannot be saved', (t) async {
    final b = await openBrowser(t, page: pageState(incognito: true));
    await send(t, b, BrowserPromptEvent(promptId: 's', type: 'signIn', host: 'files.example.org'));
    expect(find.text('Save password'), findsNothing);
  });

  testWidgets('a long press on an image opens the editor, or adds when the editor is skipped', (t) async {
    final b = await openBrowser(t);
    await send(t, b, BrowserPromptEvent(promptId: 'i1', type: 'image', host: 'img.example.org', spec: spec()));
    expect(find.byType(EditorSheet), findsOneWidget);
    expect(b.downloads.added, isEmpty);
  });

  testWidgets('a long press on an image adds at once when told to', (t) async {
    final b = await openBrowser(t, engine: {'br.skipEditorFor': ['image']});
    await send(t, b, BrowserPromptEvent(promptId: 'i2', type: 'image', host: 'img.example.org', spec: spec()));
    expect(find.byType(EditorSheet), findsNothing);
    expect(b.downloads.added.single.url, spec().url);
    await drain(t);
  });

  testWidgets('Share link opens the share sheet', (t) async {
    final b = await openBrowser(t);
    await tap(t, button('Page tools'));
    await tap(t, 'Share link');
    expect(b.log, ['shareLink']);
  });

  testWidgets('a download the site starts can be added', (t) async {
    final b = await openBrowser(t);
    await send(t, b, BrowserPromptEvent(promptId: 'd1', type: 'download', host: 'movies.example.org', spec: spec()));
    expect(find.text('subs.zip'), findsOneWidget);
    await tap(t, 'Add');
    expect(b.downloads.added.single.url, spec().url);
    expect(b.log, contains('prompt:d1:true:false'));
    await drain(t);
  });

  testWidgets('More options opens the editor', (t) async {
    final b = await openBrowser(t);
    await send(t, b, BrowserPromptEvent(promptId: 'd1', type: 'download', host: 'movies.example.org', spec: spec()));
    await tap(t, 'More options');
    expect(find.byType(EditorSheet), findsOneWidget);
    expect(b.downloads.added, isEmpty);
    await drain(t);
  });

  testWidgets('a found file goes to the editor', (t) async {
    final b = await openBrowser(t, page: pageState(found: 4), data: (w) => w.foundList = boardFound());
    await tap(t, button('Found files, 4'));
    expect(find.text('4 files'), findsOneWidget);
    await tap(t, button('Download 720p'));
    expect(b.log, ['specFor:720']);
    expect(find.byType(EditorSheet), findsOneWidget);
    await drain(t);
  });

  testWidgets('a found stream goes to the quality sheet', (t) async {
    final b = await openBrowser(
      t,
      page: pageState(found: 1),
      data: (w) => w.foundList = [foundItem('s', quality: '1080p', stream: DlType.hls)],
    );
    await tap(t, button('Found files, 1'));
    await tap(t, button('Download 1080p'));
    expect(find.byType(QualitySheet), findsOneWidget);
    await tap(t, 'Download 0 B');
    expect(b.log, ['specFor:s', 'add:https://media.example.org/s']);
    expect(b.downloads.added.single.stream!.type, DlType.hls);
    await drain(t);
  });

  testWidgets('several found files are added together, protected ones never', (t) async {
    final b = await openBrowser(
      t,
      page: pageState(found: 3),
      data: (w) => w.foundList = [
        foundItem('a', quality: '1080p', size: 100 * mb),
        foundItem('b', quality: '720p', size: 100 * mb),
        foundItem('p', protected: true, title: 'Studio preview'),
      ],
    );
    await tap(t, button('Found files, 3'));
    expect(find.text('Protected video'), findsOneWidget);
    expect(button('Download Video'), findsNothing);
    await tap(t, '1080p');
    expect(find.text('Details'), findsOneWidget);
    await t.longPress(find.text('720p'));
    await t.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tap(t, 'Select all');
    expect(find.text('2 selected'), findsOneWidget);
    await tap(t, 'Download 2 files');
    expect(b.log, ['specFor:a', 'specFor:b', 'add:https://media.example.org/a', 'add:https://media.example.org/b']);
    expect(b.downloads.added, hasLength(2));
    await drain(t);
  });

  testWidgets('a page with only protected video says so', (t) async {
    await openBrowser(t, page: pageState(found: 1), data: (w) => w.foundList = [foundItem('p', protected: true)]);
    await tap(t, button('Found files, 1'));
    expect(find.text('1 item'), findsOneWidget);
    expect(find.text('Can\u2019t download'), findsOneWidget);
    expect(find.text('This video is copy-protected, so Trawl can\'t download it.'), findsOneWidget);
    expect(button('Download Video'), findsNothing);
  });

  testWidgets('nothing found, and a list that cannot be read', (t) async {
    final b = await openBrowser(t);
    await tap(t, button('Found files, none'));
    expect(find.text('Nothing found yet'), findsOneWidget);
    await tap(t, button('Close'));
    b.web.broken = true;
    await tap(t, button('Found files, none'));
    expect(find.text('Try again'), findsOneWidget);
    b.web.broken = false;
    await tap(t, 'Try again');
    expect(find.text('Nothing found yet'), findsOneWidget);
  });

  testWidgets('the badge counts up at most every two seconds', (t) async {
    final b = await openBrowser(t);
    await send(t, b, PageEvent(state: pageState(found: 1)));
    expect(button('Found files, 1'), findsOneWidget);
    await send(t, b, PageEvent(state: pageState(found: 3)));
    expect(button('Found files, 1'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(button('Found files, 3'), findsOneWidget);
    await send(t, b, PageEvent(state: pageState(found: 0)));
    expect(button('Found files, none'), findsOneWidget);
    expect(b.builds, 1);
  });

  testWidgets('page tools send their commands', (t) async {
    final b = await openBrowser(t);
    Future<void> tool(String row) async {
      await tap(t, button('Page tools'));
      await tap(t, row);
    }

    await tool('New tab');
    await tool('New incognito tab');
    await tool('Bookmark this page');
    await tool('Desktop site');
    await tap(t, button('Close'));
    await tool('Add to home screen');
    await tool('Open in app');
    await tap(t, button('Page tools'));
    await t.ensureVisible(find.text('Copy link'));
    await t.pumpAndSettle();
    await t.tap(find.text('Copy link'));
    await t.pump();
    expect(find.text('Link copied'), findsOneWidget);
    await drain(t);
    expect(b.log, [
      'openTab:null:false:false',
      'openTab:null:true:false',
      'saveBookmark:0:Open Movie Night: Sintel:https://movies.example.org/sintel:null:false',
      'desktop:true',
      'homeScreen',
      'openUrl:https://movies.example.org/sintel',
    ]);
  });

  testWidgets('a bookmarked page can be unbookmarked', (t) async {
    final b = await openBrowser(
      t,
      page: pageState(bookmarked: true),
      data: (w) => w.marks = [mark(7, 'Sintel', 'https://movies.example.org/sintel')],
    );
    await tap(t, button('Page tools'));
    await tap(t, button('Remove bookmark'));
    expect(b.log, ['deleteBookmarks:[7]']);
  });

  testWidgets('ad blocking panel and clearing data', (t) async {
    final b = await openBrowser(t);
    await tap(t, button('Page tools'));
    await tap(t, 'Block ads on this site');
    expect(find.text('1,846'), findsOneWidget);
    await tap(t, 'Block ads on this site');
    await tap(t, 'Update now');
    await drain(t);
    await tap(t, button('Close'));
    await tap(t, button('Page tools'));
    await tap(t, 'Clear browsing data');
    await tap(t, 'Cache');
    await tap(t, 'Clear');
    await drain(t);
    expect(b.log, ['blocking:false', 'updateBlockLists', 'clearData:[history, cookies]']);
  });

  testWidgets('tools lead to the other screens', (t) async {
    final b = await openBrowser(t);
    for (final (row, title) in [('Bookmarks', 'No bookmarks yet'), ('History', 'No history yet'), ('Site grabber', 'Find files')]) {
      await tap(t, button('Page tools'));
      await tap(t, row);
      expect(find.text(title), findsOneWidget);
      b.router.pop();
      await t.pumpAndSettle();
    }
    await tap(t, button('Page tools'));
    await tap(t, 'Browser settings');
    expect(find.text('stub ${Routes.settingsPage('Browser')}'), findsOneWidget);
  });

  testWidgets('a page that cannot load says why and tries again', (t) async {
    final b = await openBrowser(t, page: pageState(url: 'https://moviez.example.org', error: 'E-21'));
    expect(find.text('Site not found'), findsOneWidget);
    expect(find.textContaining('Can\'t find this website'), findsOneWidget);
    await tap(t, 'Try again');
    expect(b.log, ['reload']);
  });

  testWidgets('a command that throws shows a snack bar', (t) async {
    final b = await openBrowser(t);
    b.web.broken = true;
    await t.tap(button('Back'));
    await t.pump();
    await t.pump();
    expect(find.textContaining('Something went wrong'), findsOneWidget);
    expect(t.takeException(), isNull);
    await drain(t);
  });

  testWidgets('a browser that cannot start offers Try again', (t) async {
    final b = await openBrowser(t, data: (w) => w.broken = true);
    expect(find.text('Try again'), findsOneWidget);
    b.web.broken = false;
    await tap(t, 'Try again');
    expect(find.text('movies.example.org'), findsOneWidget);
  });

  testWidgets('fits 320 dp at 200% text, in dark', (t) async {
    final b = await openBrowser(
      t,
      size: const Size(320, 640),
      textScale: 2,
      brightness: Brightness.dark,
      page: pageState(found: 4),
      data: (w) {
        w.foundList = [...boardFound(), foundItem('p', protected: true)];
        w.marks = [mark(1, 'Movies', 'https://movies.example.org'), mark(2, 'Releases', 'https://releases.example.org')];
      },
    );
    await tap(t, button('Found files, 4'));
    await tap(t, '1080p');
    await t.longPress(find.text('720p'));
    await t.pumpAndSettle();
    await tap(t, button('Close'));
    await tap(t, button('Page tools'));
    await tap(t, 'Block ads on this site');
    await tap(t, button('Close'));
    await send(t, b, PageEvent(state: newTab()));
    await send(t, b, PageEvent(state: newTab(incognito: true)));
    await send(t, b, PageEvent(state: pageState(error: 'E-21')));
    await send(t, b, BrowserPromptEvent(promptId: 'p', type: 'popup', host: 'ads.example.org'));
    expect(t.takeException(), isNull);
  });

  testWidgets('the status bar strip is dark while an incognito page is in front', (t) async {
    final b = await openBrowser(t, page: pageState(incognito: true));
    ColorScheme? strip() {
      final at = find.byType(StatusStrip, skipOffstage: false).first;
      final m = ProviderScope.containerOf(t.element(at)).read(statusStripProvider);
      return m.isEmpty ? null : m.values.last;
    }

    expect(strip()?.brightness, Brightness.dark);
    await tap(t, button('Page tools'));
    expect(strip()?.brightness, Brightness.dark, reason: 'a sheet covers nothing');
    await tap(t, 'Bookmarks');
    expect(strip()?.brightness, Brightness.dark);
    b.router.pop();
    await t.pumpAndSettle();
    expect(strip()?.brightness, Brightness.dark);
    await tap(t, button('3 tabs'));
    await tap(t, 'Tabs 0');
    expect(strip(), isNull, reason: 'the list of ordinary tabs is light');
    b.router.pop();
    await t.pumpAndSettle();
    expect(strip()?.brightness, Brightness.dark);
    await send(t, b, PageEvent(state: pageState()));
    expect(strip(), isNull);
  });

  testWidgets('a screen reader hears whether the page tool switches are on', (t) async {
    final handle = t.ensureSemantics();
    await openBrowser(t);
    await tap(t, button('Page tools'));
    final desktop = find.bySemanticsLabel(RegExp('^Desktop site'));
    await t.ensureVisible(find.text('Desktop site'));
    await t.pumpAndSettle();
    expect(t.getSemantics(desktop), isSemantics(hasToggledState: true, isToggled: false, hasTapAction: true));
    expect(
      t.getSemantics(find.byType(Switch).first),
      isSemantics(label: 'Block ads on this site', hasToggledState: true, isToggled: true, hasTapAction: true),
    );
    handle.dispose();
  });
}
