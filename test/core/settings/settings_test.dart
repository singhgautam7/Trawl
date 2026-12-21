import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trawl/core/settings/setting_def.dart';
import 'package:trawl/core/settings/settings_store.dart';

import '../../fakes/fake_trawl.dart';

final cat = SettingsCatalog.parse(File('assets/settings.json').readAsStringSync());

Future<(ProviderContainer, FakeTrawl, SharedPreferences)> make([Map<String, Object> stored = const {}]) async {
  SharedPreferences.setMockInitialValues(stored);
  final prefs = await SharedPreferences.getInstance();
  final fake = FakeTrawl(catalog: cat);
  final c = ProviderContainer(
    overrides: [catalogProvider.overrideWithValue(cat), prefsProvider.overrideWithValue(prefs), ...fake.overrides],
  );
  addTearDown(c.dispose);
  return (c, fake, prefs);
}

/// A value the row accepts and that differs from its default where it can.
Object sampleValid(SettingDef d) => switch (d.type) {
  SettingType.toggle => d.defaultValue != true,
  SettingType.slider || SettingType.number => d.defaultValue == d.max ? d.min! : d.max!,
  SettingType.choice =>
    d.options.isEmpty
        ? 'sample'
        : d.options.map((o) => o.value).firstWhere((v) => v != d.defaultValue, orElse: () => d.options.first.value),
  SettingType.multi => d.options.isEmpty ? ['sample'] : [d.options.last.value],
  SettingType.time => 90,
  SettingType.text => 'abc',
  SettingType.folder => 'content://x/tree/Movies',
  SettingType.action || SettingType.screen => throw StateError('no value'),
};

Object sampleInvalid(SettingDef d) => switch (d.type) {
  SettingType.toggle => 'yes',
  SettingType.slider || SettingType.number => d.max! + 1,
  SettingType.choice => d.options.isEmpty ? 7 : '__not_an_option__',
  SettingType.multi => d.options.isEmpty ? [7] : ['__not_an_option__'],
  SettingType.time => 1440,
  SettingType.text => d.maxLength == null ? 7 : 'a' * (d.maxLength! + 1),
  SettingType.folder => 7,
  SettingType.action || SettingType.screen => 'x',
};

void main() {
  final valued = cat.byKey.values.where((d) => d.hasValue).toList();

  test('the file loads and typeFolder expands to nine keys', () {
    expect(cat.defs.length, 226);
    final folders = cat.byKey.keys.where((k) => k.startsWith('fs.typeFolder.')).toList();
    expect(folders, [
      for (final k in [
        'videos',
        'music',
        'photos',
        'documents',
        'compressed',
        'programs',
        'torrents',
        'subtitles',
        'others',
      ])
        'fs.typeFolder.$k',
    ]);
    expect(cat.byKey.containsKey('fs.typeFolder.*'), isFalse);
    expect(cat['fs.typeFolder.videos'].label, 'Videos');
  });

  for (final d in valued) {
    group(d.key, () {
      test('default has the right type and range', () {
        final v = d.defaultValue;
        expect(v, isNotNull);
        expect(d.isValid(v), isTrue, reason: '$v');
        switch (d.type) {
          case SettingType.toggle:
            expect(v, isA<bool>());
          case SettingType.slider || SettingType.number:
            expect(v, isA<num>());
            expect(d.min, lessThanOrEqualTo(v as num));
            expect(d.max, greaterThanOrEqualTo(v));
            expect(d.step, isNotNull);
            for (final p in d.presets) {
              expect(p, inInclusiveRange(d.min!, d.max!));
            }
          case SettingType.choice:
            expect(d.options.isEmpty || d.options.any((o) => o.value == v), isTrue);
          case SettingType.multi:
            expect(v, isA<List>());
          case SettingType.time:
            expect(v, isA<int>());
          case SettingType.text || SettingType.folder:
            expect(v, isA<String>());
          case SettingType.action || SettingType.screen:
            fail('not a value row');
        }
        expect(d.display(v), isNotEmpty);
      });

      test('writes and reads back, and survives a restart', () async {
        final (c, fake, prefs) = await make();
        final v = sampleValid(d);
        expect(await c.read(settingsProvider.notifier).setSetting(d.key, v), isTrue);
        final shown = d.secret ? true : v;
        expect(c.read(settingProvider(d.key)), shown);
        final c2 = ProviderContainer(
          overrides: [
            catalogProvider.overrideWithValue(cat),
            prefsProvider.overrideWithValue(prefs),
            ...fake.overrides,
          ],
        );
        addTearDown(c2.dispose);
        await c2.read(settingsProvider.notifier).loadEngine();
        expect(c2.read(settingProvider(d.key)), shown);
      });

      test('an invalid value is refused and nothing changes', () async {
        final (c, fake, prefs) = await make();
        final before = c.read(settingProvider(d.key));
        expect(await c.read(settingsProvider.notifier).setSetting(d.key, sampleInvalid(d)), isFalse);
        expect(c.read(settingProvider(d.key)), before);
        expect(fake.engineSettings.containsKey(d.key), isFalse);
        expect(prefs.containsKey(d.key), isFalse);
      });
    });
  }

  for (final d in cat.defs) {
    test('${d.key} is found by its own label', () {
      expect(cat.search(d.label), contains(d));
    });
  }

  test('actions and screens hold no value', () async {
    final (c, _, _) = await make();
    final rows = cat.defs.where((d) => !d.hasValue && !d.isWildcard);
    expect(rows, isNotEmpty);
    for (final d in rows) {
      expect(c.read(settingsProvider).containsKey(d.key), isFalse);
      expect(await c.read(settingsProvider.notifier).setSetting(d.key, true), isFalse);
    }
  });

  test('engine write rolls back when Kotlin says no', () async {
    final (c, fake, _) = await make();
    final n = c.read(settingsProvider.notifier);
    final seen = <Object?>[];
    c.listen(settingsProvider, (_, m) => seen.add(m['dl.maxConcurrent']));
    fake.refuseSettings = true;
    expect(await n.setSetting('dl.maxConcurrent', 7), isFalse);
    expect(seen, [7, cat['dl.maxConcurrent'].defaultValue]);
    expect(c.read(settingProvider('dl.maxConcurrent')), cat['dl.maxConcurrent'].defaultValue);
  });

  test('ui values live in SharedPreferences, engine values go through the API', () async {
    final (c, fake, prefs) = await make();
    final n = c.read(settingsProvider.notifier);
    await n.setSetting('ui.theme', 'dark');
    await n.setSetting('ui.listTabs', ['all', 'failed']);
    await n.setSetting('ui.nameLines', 3);
    await n.setSetting('dl.parts', 4);
    expect(prefs.getString('ui.theme'), 'dark');
    expect(prefs.getStringList('ui.listTabs'), ['all', 'failed']);
    expect(prefs.getInt('ui.nameLines'), 3);
    expect(prefs.containsKey('dl.parts'), isFalse);
    expect(fake.engineSettings, {'dl.parts': 4});
  });

  test('stored ui values load synchronously and a bad one falls back to the default', () async {
    final (c, _, _) = await make({
      'ui.theme': 'dark',
      'ui.nameLines': 3,
      'ui.reduceMotion': 'wild',
      'ui.listTabs': ['all', 'failed'],
    });
    expect(c.read(settingProvider('ui.theme')), 'dark');
    expect(c.read(settingProvider('ui.nameLines')), 3);
    expect(c.read(settingProvider('ui.reduceMotion')), cat['ui.reduceMotion'].defaultValue);
    expect(c.read(settingProvider('ui.listTabs')), ['all', 'failed']);
    final boot = Boot(cat, await SharedPreferences.getInstance());
    expect(boot.first['ui.theme'], 'dark');
    expect(boot.first.keys, hasLength(6));
    expect(boot.onboarded, isFalse);
  });

  test('engine values arrive after boot and secrets read back as true', () async {
    final (c, fake, _) = await make();
    fake.engineSettings['dl.parts'] = 12;
    fake.engineSettings['net.proxy.password'] = true;
    fake.engineSettings['not.a.key'] = 1;
    await c.read(settingsProvider.notifier).loadEngine();
    expect(c.read(settingProvider('dl.parts')), 12);
    expect(c.read(settingProvider('net.proxy.password')), true);
    expect(c.read(settingsProvider).containsKey('not.a.key'), isFalse);
  });

  test('reset puts every default back', () async {
    final (c, fake, prefs) = await make();
    final n = c.read(settingsProvider.notifier);
    await n.setSetting('ui.theme', 'dark');
    await n.setSetting('dl.parts', 4);
    await n.resetAll();
    expect(c.read(settingProvider('ui.theme')), cat['ui.theme'].defaultValue);
    expect(c.read(settingProvider('dl.parts')), cat['dl.parts'].defaultValue);
    expect(prefs.containsKey('ui.theme'), isFalse);
    expect(fake.engineSettings, isEmpty);
  });

  test('onboarded flag persists', () async {
    final (c, _, prefs) = await make();
    expect(c.read(onboardedProvider), isFalse);
    await c.read(onboardedProvider.notifier).finish();
    expect(c.read(onboardedProvider), isTrue);
    expect(prefs.getBool('ui.onboarded'), isTrue);
  });

  test('a row rebuilds only when its own key changes', () async {
    final (c, _, _) = await make();
    var hits = 0;
    c.listen(settingProvider('ui.haptics'), (_, _) => hits++);
    await c.read(settingsProvider.notifier).setSetting('ui.theme', 'dark');
    await c.pump();
    expect(hits, 0);
    await c.read(settingsProvider.notifier).setSetting('ui.haptics', false);
    await c.pump();
    expect(hits, 1);
  });

  group('search', () {
    test('matches hints, page names and option labels, label hits first', () {
      expect(cat.search('Restart from zero').map((d) => d.key), containsAll(['dl.nonResumable', 'dl.changedFile']));
      expect(
        cat
            .search('advanced')
            .every(
              (d) =>
                  d.page.toLowerCase().contains('advanced') ||
                  d.label.toLowerCase().contains('advanced') ||
                  (d.sub ?? '').toLowerCase().contains('advanced') ||
                  d.options.any((o) => o.label.toLowerCase().contains('advanced')),
            ),
        isTrue,
      );
      final r = cat.search('connections');
      expect(r.first.label.toLowerCase(), contains('connections'));
      expect(cat.search('zzzz'), isEmpty);
      expect(cat.search('  '), isEmpty);
      expect(cat.search('SIMULTANEOUS downloads').map((d) => d.key), ['dl.maxConcurrent']);
    });

    test('page path is split and cleaned', () {
      expect(cat['dl.dynamicSplit'].pagePath, ['Downloads', 'Advanced']);
      expect(cat.defs.every((d) => d.pagePath.every((p) => !p.contains('`'))), isTrue);
    });
  });

  group('row value text', () {
    String show(String key, [Object? v]) => cat[key].display(v ?? cat[key].defaultValue);

    test('as the design shows', () {
      expect(show('dl.maxConcurrent'), '3');
      expect(show('dl.dynamicSplit'), 'On');
      expect(show('dl.dynamicSplit', false), 'Off');
      expect(show('dl.speedLimit'), 'Off');
      expect(show('dl.speedLimit', 5242880), '5 MB/s');
      expect(show('net.dataLimit.amount'), '2 GB');
      expect(show('dl.cleanupDays', 7), '7 days');
      expect(show('dl.cleanupDays', 1), '1 day');
      expect(show('ui.listTabs'), '5 of 8');
      expect(show('q.schedule.start'), '2:00 AM');
      expect(show('q.schedule.stop'), '6:00 AM');
      expect(show('q.schedule.days'), 'Every day');
      expect(show('q.schedule.days', [1, 2]), '2 of 7');
      expect(show('q.schedule.days', []), 'None');
      expect(show('fs.defaultFolder'), 'Not set');
      expect(show('fs.defaultFolder', 'content://x/tree/primary%3AMovies'), 'Movies');
      expect(show('net.proxy.host'), 'Not set');
      expect(show('net.proxy.host', 'proxy.example.com'), 'proxy.example.com');
      expect(show('net.proxy.password'), 'Not set');
      expect(show('net.proxy.password', true), 'Set');
      expect(show('dl.nonResumable'), 'Ask');
      expect(show('dl.minPartSize'), '512 KiB');
      expect(show('net.connectTimeout'), '20 s');
      expect(show('ov.opacity'), '80%');
      expect(show('tr.seedMinutes'), '2 h');
    });
  });
}
