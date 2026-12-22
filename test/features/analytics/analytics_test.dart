import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/features/analytics/analytics_page.dart';

import '../../fakes/fake_trawl.dart';
import '../harness.dart' show gb, mb;
import '../more/kit.dart';

/// The board's numbers, or nothing, or no Kotlin side.
class Counts extends FakeSystem {
  Counts({this.empty = false, this.broken = false}) : super(FakeTrawl(rows: const []));
  final bool empty, broken;
  final asked = <int>[];

  @override
  Future<Stats> stats(int days) async {
    asked.add(days);
    if (broken) throw Exception('no Kotlin');
    if (empty) return super.stats(days);
    final week = days == 7;
    return Stats(
      bytes: week ? 6349 * mb : (23.6 * gb).round(),
      files: week ? 31 : 141,
      failed: week ? 1 : 7,
      avgSpeed: (6.8 * mb).round(),
      days: [for (final v in [0.6, 1.1, 0.4, 0.9, 1.3, 0.7, 1.2]) (v * gb).round()],
      byKind: [
        KindBytes(kind: FileKind.video, bytes: (11.2 * gb).round(), count: 40),
        KindBytes(kind: FileKind.compressed, bytes: (5.1 * gb).round(), count: 30),
        KindBytes(kind: FileKind.program, bytes: (4.6 * gb).round(), count: 20),
        KindBytes(kind: FileKind.music, bytes: (1.5 * gb).round(), count: 30),
        KindBytes(kind: FileKind.document, bytes: (1.2 * gb).round(), count: 21),
      ],
      topHosts: [
        HostBytes(host: 'releases.example.org', bytes: (8.2 * gb).round()),
        HostBytes(host: 'movies.example.org', bytes: (6.4 * gb).round()),
        HostBytes(host: 'files.example.net', bytes: (3.1 * gb).round()),
      ],
    );
  }
}

Future<Counts> open(WidgetTester t, {Counts? counts, double height = 1426, Brightness brightness = Brightness.light}) async {
  final c = counts ?? Counts();
  await openPage(t, const AnalyticsPage(), height: height, brightness: brightness, overrides: [systemApiProvider.overrideWithValue(c)]);
  return c;
}

void main() {
  goldenPage('Analytics', (t, b) => open(t, brightness: b));

  testWidgets('week, month and refresh', (t) async {
    final c = await open(t);
    expect(c.asked, unorderedEquals([7, 21]));
    expect(find.text('Downloaded in December, 141 files'), findsOneWidget);
    await tap(t, find.text('Week'));
    expect(find.text('Downloaded in the last 7 days, 31 files'), findsOneWidget);
    await tap(t, find.bySemanticsLabel('Refresh'));
    expect(c.asked, hasLength(4));
  });

  testWidgets('nothing finished yet', (t) async {
    await open(t, counts: Counts(empty: true), height: 780);
    expect(find.text('Nothing to count yet'), findsOneWidget);
    expect(find.bySemanticsLabel('Refresh'), findsNothing);
  });

  testWidgets('with no Kotlin side it says so and can try again', (t) async {
    final c = await open(t, counts: Counts(broken: true), height: 780);
    expect(find.text('Couldn\u2019t count your downloads'), findsOneWidget);
    await tap(t, find.text('Try again'));
    expect(c.asked.length, greaterThan(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('fits 320 dp at 200% text', (t) => fitsSmall(t, const AnalyticsPage(), overrides: [systemApiProvider.overrideWithValue(Counts())]));
}
