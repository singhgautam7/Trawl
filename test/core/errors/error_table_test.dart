import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/errors/error_table.dart';

void main() {
  // Columns from the right: message, buttons, observed, test (a cell may hold a pipe).
  final rows = [
    for (final l in File('test/fixtures/error_catalogue.md').readAsLinesSync())
      if (l.startsWith('| E-')) l.split('|').sublist(1).map((c) => c.trim()).toList()..removeLast(),
  ];

  test('the table has one entry per catalogue row, in order', () {
    expect(rows.length, 67);
    expect(errorTable.map((e) => e.id), rows.map((r) => r.first));
  });

  for (final r in rows) {
    final id = r.first;
    test('$id words and buttons match the catalogue', () {
      final def = errorFor(id);
      expect(def.id, id);
      expect(def.title, isNotEmpty);
      final msgs = RegExp(r'"([^"]+)"').allMatches(r[r.length - 4]).map((m) => m[1]!).toList();
      expect([if (def.template.isNotEmpty) def.template, ...def.variants.values], msgs);
      final btns = RegExp(r'\*\*(.+?)\*\*').allMatches(r[r.length - 3]).map((m) => m[1]!).toList();
      expect(def.buttons.map((b) => b.label), btns);
    });
  }

  test('every button is used and every label is unique', () {
    final used = {for (final e in errorTable) ...e.buttons};
    expect(used, FixButton.values.toSet());
    expect(FixButton.values.map((b) => b.label).toSet().length, FixButton.values.length);
  });

  test('unknown ids fall back to the internal error', () {
    expect(errorFor('E-99'), same(internalError));
    expect(errorFor(null), same(internalError));
  });

  test('placeholders are filled and byte values formatted', () {
    expect(
      fillMessage(errorFor('E-03').template, {'size': '5905580032', 'free': '412000000'}),
      "Not enough space. This download needs 5.5 GB, and 393 MB is free.",
    );
    expect(fillMessage(errorFor('E-18').template, {'name': 'a.zip'}), 'A file called a.zip is already here.');
    expect(fillMessage('Few allowed. Using {n} at a time.', {'n': '3'}), 'Few allowed. Using 3 at a time.');
    expect(fillMessage('Few allowed. Using {n} at a time.'), 'Few allowed.');
    expect(fillMessage('Saved as {name}. Type {type}.', {'name': 'a{b}. c.zip'}), 'Saved as a{b}. c.zip.');
    for (final e in errorTable) {
      expect(e.message, isNot(contains('{')), reason: e.id);
      expect(e.message.isEmpty, e.template.isEmpty, reason: e.id);
    }
    expect(fillMessage('Plain'), 'Plain');
  });
}
