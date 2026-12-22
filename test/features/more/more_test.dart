import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/features/more/more_page.dart';

import 'kit.dart';

void main() {
  goldenPage('More', (t, b) => openPage(t, const MorePage(), brightness: b, height: 1038));

  testWidgets('every row and the search button open their page', (t) async {
    const rows = {
      'Browser': Routes.browser,
      'Queue and scheduler': Routes.queue,
      'Site grabber': Routes.grabber,
      'Speed test': Routes.speedTest,
      'Analytics': Routes.analytics,
      'Backup and restore': Routes.backup,
      'Settings': Routes.settings,
      'Permissions': Routes.permissions,
      'How to use': Routes.howTo,
      'About': Routes.about,
    };
    for (final MapEntry(key: title, value: path) in rows.entries) {
      await openPage(t, const MorePage(), height: 1200);
      await tap(t, find.text(title));
      expect(visited, [path], reason: title);
    }
    await openPage(t, const MorePage());
    await tap(t, find.bySemanticsLabel('Search settings'));
    expect(visited, [Routes.settingsSearch]);
  });

  testWidgets('fits 320 dp at 200% text', (t) => fitsSmall(t, const MorePage()));
}
