import 'package:trawl/app/routes.dart';

import 'kit.dart';
import 'pages_test.dart' show tabs;

void main() {
  List<Bookmark> tiles() => [
    for (final (i, n) in ['Movies', 'Releases', 'Lectures', 'Podcasts'].indexed) mark(i + 1, n, 'https://${n.toLowerCase()}.example.org'),
  ];

  goldenScreen('BrowserNewTab', (t, br) => openBrowser(t, brightness: br, page: newTab(), data: (w) => w.marks = tiles()));
  goldenScreen('BrowserPage', (t, br) => openBrowser(t, brightness: br, page: pageState(found: 4)));
  goldenScreen('BrowserIncognito', (t, br) => openBrowser(t, brightness: br, page: newTab(incognito: true, tabs: 1)));
  goldenScreen('CantLoad', (t, br) => openBrowser(t, brightness: br, page: pageState(url: 'https://moviez.example.org', canBack: true, blocked: 0, error: 'E-21')));
  goldenScreen('FoundMedia', (t, br) async {
    await openBrowser(t, brightness: br, page: pageState(found: 4), data: (w) => w.foundList = boardFound());
    await tap(t, button('Found files, 4'));
    await tap(t, '1080p');
  });
  goldenScreen('Tabs', (t, br) async {
    await openBrowser(t, brightness: br, data: (w) => w.tabList = tabs());
    await tap(t, button('3 tabs'));
  });
  goldenScreen('Bookmarks', (t, br) => openBrowser(
    t,
    brightness: br,
    path: Routes.bookmarks,
    engine: {'br.bm.foldersFirst': true},
    data: (w) => w.marks = [
      folder(1, 'Courses', 6),
      folder(2, 'Open movies', 4),
      mark(3, 'Open Movie Night: Sintel', 'https://movies.example.org'),
      mark(4, 'Releases', 'https://releases.example.org'),
      mark(5, 'Lecture notes', 'https://courses.example.org'),
    ],
  ));
  goldenScreen('History', (t, br) => openBrowser(
    t,
    brightness: br,
    path: Routes.history,
    data: (w) => w.visits = [
      visit(1, 'Open Movie Night: Sintel', 'movies.example.org', DateTime(2026, 12, 21, 20, 32)),
      visit(2, 'Releases', 'releases.example.org', DateTime(2026, 12, 21, 20, 30)),
      visit(3, 'Files', 'files.example.net', DateTime(2026, 12, 21, 20, 2)),
      visit(4, 'Lecture notes', 'courses.example.org', DateTime(2026, 12, 20, 18, 14)),
      visit(5, 'Podcast, episode 148', 'audio.example.org', DateTime(2026, 12, 20, 9, 20)),
    ],
  ));
}
