import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/channel/api.g.dart';
import 'package:trawl/core/data/apis.dart';
import 'package:trawl/core/errors/error_table.dart';
import 'package:trawl/features/backup/backup_page.dart';
import 'package:trawl/features/backup/backup_sheets.dart';

import '../../fakes/fake_trawl.dart';
import '../more/kit.dart';

/// A backup side that records what it was asked, and can be missing or refuse.
class Backups extends BackupApi {
  Backups({this.encrypted = false, this.broken = false, this.errorId});
  final bool encrypted, broken;
  final String? errorId;
  final log = <String>[];

  BackupInfo get info => BackupInfo(
    fileName: 'trawl-2026-12-18.trawlbackup',
    bytes: 212 * 1024,
    createdAt: DateTime(2026, 12, 18, 21, 12).millisecondsSinceEpoch,
    appVersion: '1.0.0',
    schema: 1,
    counts: {'settings': 41, 'downloads': 148, 'bookmarks': 10, 'schedule': 1},
    encrypted: encrypted,
  );

  Future<T> _say<T>(String call, T value) async {
    log.add(call);
    if (broken) throw Exception('no Kotlin');
    return value;
  }

  BackupResult _done([BackupInfo? i]) => BackupResult(ok: errorId == null, errorId: errorId, info: i);

  @override
  Future<BackupResult> export(List<String> sections, String? password, Map<String, Object?> uiSettings) =>
      _say('export:${sections.join(',')}:$password', _done());
  @override
  Future<BackupResult> pickAndPreview(String? password) => _say('preview:$password', _done(info));
  @override
  Future<BackupResult> restore(List<String> sections, bool replace, String? password) =>
      _say('restore:${sections.join(',')}:$replace:$password', encrypted && password != 'secret' ? BackupResult(ok: false, errorId: 'E-63') : _done());
  @override
  Future<BackupInfo?> lastBackup() => _say('last', info);
  @override
  Future<CommandResult> importFromOtherApp() => _say('import', ok());
}

Future<Backups> open(WidgetTester t, {Backups? api, double height = 1225, Brightness brightness = Brightness.light}) async {
  final b = api ?? Backups();
  await openPage(t, const BackupPage(), height: height, brightness: brightness, overrides: [backupApiProvider.overrideWithValue(b)]);
  return b;
}

Future<void> openRestore(WidgetTester t) => tap(t, find.text('Restore').first);

void main() {
  goldenPage('Backup', (t, b) => open(t, brightness: b));
  goldenPage('RestorePreview', (t, b) async {
    await open(t, brightness: b, height: 780);
    await openRestore(t);
  });

  testWidgets('back up now sends the chosen sections', (t) async {
    final api = await open(t);
    await tap(t, find.text('Bookmarks'));
    await tap(t, find.text('Back up now'));
    expect(api.log, contains('export:settings,downloads,history,sites,adRules,schedule:null'));
    expect(find.text('Backup saved'), findsOneWidget);
    await drainSnack(t);
  });

  testWidgets('a password is asked twice, and lets sign-ins in', (t) async {
    final api = await open(t);
    await tap(t, find.text('Protect with a password'));
    await tap(t, find.text('Back up now'));
    await t.enterText(find.byType(TextField).first, 'abc');
    await t.enterText(find.byType(TextField).last, 'abd');
    await settle(t);
    expect(find.text('The passwords differ'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'abc');
    await settle(t);
    await tap(t, find.text('Continue'));
    expect(api.log.last, 'last');
    expect(api.log, contains(predicate<String>((s) => s.startsWith('export:') && s.endsWith(':abc'))));
    await drainSnack(t);
  });

  testWidgets('restore sends the sections and the strategy', (t) async {
    final api = await open(t);
    await openRestore(t);
    await tap(t, find.widgetWithText(CheckRow, 'Schedule').last);
    await tap(t, find.text('Merge'));
    await tap(t, find.text('Replace'));
    await tap(t, find.text('Restore').last);
    expect(api.log, contains('restore:settings,downloads,bookmarks:true:null'));
    expect(find.text('Restored'), findsOneWidget);
    await drainSnack(t);
  });

  testWidgets('an encrypted file asks for its password, and again after a wrong one', (t) async {
    final api = await open(t, api: Backups(encrypted: true));
    await openRestore(t);
    await tap(t, find.text('Restore').last);
    await t.enterText(find.byType(TextField), 'wrong');
    await settle(t);
    await tap(t, find.text('Continue'));
    expect(find.text(errorFor('E-63').message), findsOneWidget);
    await t.enterText(find.byType(TextField), 'secret');
    await settle(t);
    expect(find.text(errorFor('E-63').message), findsNothing);
    await tap(t, find.text('Continue'));
    expect(api.log.where((c) => c.startsWith('preview')), hasLength(1));
    expect(api.log, contains('restore:settings,downloads,bookmarks,schedule:false:secret'));
    await drainSnack(t);
  });

  testWidgets('import from another app', (t) async {
    final api = await open(t);
    await tap(t, find.text('Import from another app'));
    expect(api.log, contains('import'));
    expect(find.text('Links added, paused'), findsOneWidget);
    await drainSnack(t);
  });

  testWidgets('with no Kotlin side every button says so and nothing crashes', (t) async {
    final api = await open(t, api: Backups(broken: true));
    expect(find.text('Couldn\u2019t read the last backup'), findsOneWidget);
    await tap(t, find.text('Try again'));
    expect(api.log.where((c) => c == 'last'), hasLength(2));
    for (final button in ['Back up now', 'Restore', 'Import from another app']) {
      await tap(t, find.text(button));
      expect(find.text(errorFor(null).message), findsWidgets, reason: button);
      await drainSnack(t);
      await settle(t);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('a refusal shows the table words', (t) async {
    await open(t, api: Backups(errorId: 'E-60'));
    await tap(t, find.text('Back up now'));
    expect(find.text(errorFor('E-60').message), findsOneWidget);
    await drainSnack(t);
  });

  testWidgets('fits 320 dp at 200% text, sheet too', (t) async {
    await fitsSmall(t, const BackupPage(), overrides: [backupApiProvider.overrideWithValue(Backups())]);
    await openPage(t, const BackupPage(), width: 320, height: 640, textScale: 2,
        overrides: [backupApiProvider.overrideWithValue(Backups())]);
    await openRestore(t);
    expect(find.byType(RestoreSheet), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
