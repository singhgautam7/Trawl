import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/app/routes.dart';

import '../browser/kit.dart';

class Grabs extends FakeGrabber {
  GrabSpec? spec;
  var found = <GrabFile>[];
  var stops = 0;
  var broken = false;
  PlatformException? refused;

  @override
  Future<void> start(GrabSpec s) async {
    if (broken) throw Exception('broken');
    spec = s;
  }

  @override
  Future<void> stop() async => stops++;
  @override
  Future<List<GrabFile>> results() async => refused != null ? throw refused! : [...found];
}

GrabFile file(String name, int size, {FileKind kind = FileKind.document, bool inList = false}) =>
    GrabFile(url: 'https://courses.example.org/$name', name: name, kind: kind, size: size, inList: inList);

List<GrabFile> boardFiles() => [
  file('lecture-01-introduction.pdf', 3000000),
  file('lecture-02-time.pdf', 3200000),
  file('lecture-12-distributed-systems.pdf', 3700000, inList: true),
  file('intro.mp4', 96 * mb, kind: FileKind.video),
  file('office-hours.mp4', 412 * mb, kind: FileKind.video),
];

Future<Browser> open(WidgetTester t, Grabs g, {Brightness brightness = Brightness.light, Size size = const Size(360, 780), double textScale = 1}) =>
    openBrowser(t, path: Routes.grabber, extra: 'https://courses.example.org/x', grabber: g, brightness: brightness, size: size, textScale: textScale);

Future<void> scan(WidgetTester t, Browser b, {required bool running, int files = 5}) =>
    send(t, b, GrabEvent(files: files, pagesRead: 9, pagesTotal: 23, running: running));

void main() {
  testWidgets('a start page that cannot be read says why', (t) async {
    final g = Grabs()..refused = PlatformException(code: 'E-21');
    final b = await open(t, g);
    await tap(t, 'Find files');
    await scan(t, b, running: false, files: 0);
    expect(find.text('Site not found'), findsOneWidget);
    expect(find.text('No files of these types'), findsNothing);
    await tap(t, 'Change what to look for');
    g.refused = PlatformException(code: 'E-28', details: <Object?, Object?>{'code': '200'});
    await tap(t, 'Find files');
    await scan(t, b, running: false, files: 0);
    expect(find.textContaining('(code 200)'), findsOneWidget);
    await drain(t);
  });

  testWidgets('set up, look, pick and download', (t) async {
    final g = Grabs()..found = boardFiles();
    final b = await open(t, g);
    await tap(t, 'Music');
    await tap(t, '2 deep');
    await tap(t, 'Stay on this site');
    await tap(t, 'Smaller than');
    await tap(t, '100 MB');
    await tap(t, 'Stop after');
    await tap(t, '50 files');
    await tap(t, 'Find files');
    expect(g.spec!.urls, ['https://courses.example.org/x']);
    expect(g.spec!.kinds, [FileKind.document, FileKind.video, FileKind.music]);
    expect((g.spec!.depth, g.spec!.sameSite, g.spec!.maxFiles, g.spec!.maxBytes), (2, false, 50, 100 * mb));
    await scan(t, b, running: true);
    expect(find.text('5 files so far'), findsOneWidget);
    expect(find.text('Read 9 of 23 pages'), findsOneWidget);
    await scan(t, b, running: false);
    expect(find.text('5 files'), findsOneWidget);
    expect(find.text('Already in your list'), findsOneWidget);
    await tap(t, 'office-hours.mp4');
    await tap(t, button('Sort'));
    await tap(t, 'Largest first');
    await tap(t, 'Videos 2');
    await tap(t, button('Select all'));
    await tap(t, 'Download 2 files, 508 MB');
    expect(b.downloads.added.map((s) => s.name), ['office-hours.mp4', 'intro.mp4']);
    await drain(t);
  });

  testWidgets('Stop and pick, then Back returns to the form', (t) async {
    final g = Grabs()..found = boardFiles();
    final b = await open(t, g);
    await tap(t, 'Find files');
    await scan(t, b, running: true);
    await tap(t, 'Stop and pick');
    expect(g.stops, 1);
    expect(find.text('5 files'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Find files'), findsOneWidget);
  });

  testWidgets('nothing found', (t) async {
    final b = await open(t, Grabs());
    await tap(t, 'Find files');
    await scan(t, b, running: false, files: 0);
    expect(find.text('No files of these types'), findsOneWidget);
    await tap(t, 'Change what to look for');
    expect(find.text('Find files'), findsOneWidget);
  });

  testWidgets('a look that cannot start says so', (t) async {
    await open(t, Grabs()..broken = true);
    await tap(t, 'Find files');
    expect(find.textContaining('Something went wrong'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('fits 320 dp at 200% text, in dark', (t) async {
    final b = await open(t, Grabs()..found = boardFiles(), size: const Size(320, 640), textScale: 2, brightness: Brightness.dark);
    expect(t.takeException(), isNull);
    await tap(t, 'Find files');
    await scan(t, b, running: true);
    await scan(t, b, running: false);
    expect(t.takeException(), isNull);
  });

  goldenScreen('Grabber', (t, br) => open(t, Grabs(), brightness: br));
  goldenScreen('GrabberResults', (t, br) async {
    final b = await open(t, Grabs()..found = boardFiles(), brightness: br);
    await tap(t, 'Find files');
    await scan(t, b, running: false);
  });
}
