import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/app/routes.dart';
import 'package:trawl/features/about/about_page.dart';
import 'package:trawl/features/about/how_to_page.dart';
import 'package:trawl/features/about/licences_page.dart';
import 'package:trawl/shared/widgets/trawl_list.dart';

import '../more/kit.dart';

class _NoBundle extends CachingAssetBundle {
  var reads = 0;
  @override
  Future<ByteData> load(String key) async {
    reads++;
    throw Exception('missing');
  }
}

void main() {
  goldenPage('About', (t, b) => openPage(t, const AboutPage(), brightness: b, height: 1162));

  testWidgets('feedback writes to the contact address', (t) async {
    await openPage(t, const AboutPage(), height: 1200);
    await tap(t, find.text('Send feedback'));
    expect(fake.log, contains('openUrl:mailto:$contactEmail'));
  });

  testWidgets('help and licences open their pages', (t) async {
    for (final (title, path) in [('Help and FAQ', Routes.howTo), ('Open-source licences', Routes.licences)]) {
      await openPage(t, const AboutPage(), height: 1200);
      await tap(t, find.text(title));
      expect(visited, [path]);
    }
  });

  testWidgets('no repository address yet: the privacy link says so and opens nothing', (t) async {
    await openPage(t, const AboutPage(), height: 1200);
    await tap(t, find.text('Privacy policy'));
    expect(find.text('The privacy policy isn\u2019t published yet'), findsOneWidget);
    expect(fake.log, isEmpty);
    await drainSnack(t);
  });

  testWidgets('licences load lazily and open their text', (t) async {
    await openPage(t, const LicencesPage());
    await tap(t, find.byType(TrawlChevron));
    expect(find.bySemanticsLabel('Close'), findsOneWidget);
  });

  testWidgets('unreadable licences show the error state and can be retried', (t) async {
    final bundle = _NoBundle();
    await openPage(t, const LicencesPage(), overrides: [licenceBundleProvider.overrideWithValue(bundle)]);
    expect(find.text('Couldn\u2019t read the licences'), findsOneWidget);
    await tap(t, find.text('Try again'));
    expect(bundle.reads, 2);
  });

  testWidgets('how to explains torrents', (t) async {
    await openPage(t, const HowToPage(), height: 1000);
    expect(find.textContaining('Paste a magnet link'), findsOneWidget);
    expect(find.textContaining('soon'), findsNothing);
  });

  testWidgets('about fits 320 dp at 200% text', (t) => fitsSmall(t, const AboutPage()));
  testWidgets('how to fits 320 dp at 200% text', (t) => fitsSmall(t, const HowToPage()));
  testWidgets('licences fit 320 dp at 200% text', (t) => fitsSmall(t, const LicencesPage()));
}
