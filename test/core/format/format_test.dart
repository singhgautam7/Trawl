import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/format/format.dart';

const kb = 1024, mb = 1024 * 1024, gb = 1024 * 1024 * 1024;

void main() {
  test('bytes', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(1023), '1023 B');
    expect(formatBytes(38 * kb), '38 KB');
    expect(formatBytes((1.5 * kb).round()), '1.5 KB');
    expect(formatBytes(412 * mb), '412 MB');
    expect(formatBytes((5.9 * gb).round()), '5.9 GB');
    expect(formatBytes((14.2 * gb).round()), '14.2 GB');
    expect(formatBytes((96.4 * mb).round()), '96 MB');
    expect(formatSpeed((10.3 * mb).round()), '10.3 MB/s');
    expect(formatBytes(3 * mb + 400 * kb), '3.4 MB');
    expect(formatBytes(999 * kb), '999 KB');
    expect(formatBytes(1023 * kb + 900), '1 MB'); // rounds up to the next unit
    expect(formatBytes(1024 * gb), '1 TB');
    expect(formatBytes(50000 * gb), '48.8 TB');
    expect(formatBytes(-1), 'Unknown');
  });

  test('pair shares the unit of the total', () {
    expect(formatPair((3.7 * gb).round(), (5.9 * gb).round()), '3.7 of 5.9 GB');
    expect(formatPair(309 * mb, 754 * mb), '309 of 754 MB');
    expect(formatPair(400 * mb, (5.9 * gb).round()), '0.4 of 5.9 GB');
    expect(formatPair(0, 5 * gb), '0 of 5 GB');
    expect(formatPair(158 * mb, 880 * mb), '158 of 880 MB');
    expect(formatPair(12 * mb, -1), '12 MB');
  });

  test('speed in bytes and bits', () {
    expect(formatSpeed((8.4 * mb).round()), '8.4 MB/s');
    expect(formatSpeed((8.4 * mb).round(), bits: true), '67 Mbit/s');
    expect(formatSpeed(0), '0 B/s');
    expect(formatSpeed(-1), '0 B/s');
    expect(formatSpeed(1, bits: true), '8 bit/s');
    expect(formatSpeed(1900000), '1.8 MB/s');
  });

  test('time left', () {
    expect(formatTimeLeft(240), '4 min left');
    expect(formatTimeLeft(50), '50 s left');
    expect(formatTimeLeft(0), '1 s left');
    expect(formatTimeLeft(4800), '1 h 20 min left');
    expect(formatTimeLeft(7200), '2 h left');
    expect(formatTimeLeft(3599), '1 h left');
    expect(formatTimeLeft(120, approx: true), 'about 2 min left');
    expect(formatTimeLeft(90000), '1 d 1 h left');
    expect(formatTimeLeft(-1), '');
    expect(formatTimeLeft(1 << 40), contains(' d'));
  });

  test('dates and times', () {
    final now = DateTime(2026, 12, 21, 21);
    int at(int y, int mo, int d, int h, int mi) => DateTime(y, mo, d, h, mi).millisecondsSinceEpoch;
    expect(formatDate(at(2026, 12, 21, 20, 32), now: now), 'Today, 8:32 PM');
    expect(formatDate(at(2026, 12, 18, 9, 0), now: now), '18 Dec');
    expect(formatDate(at(2025, 12, 18, 9, 0), now: now), '18 Dec 2025');
    expect(formatRowDate(at(2026, 12, 21, 7, 52), now: now), '7:52 AM');
    expect(formatRowDate(at(2026, 12, 21, 19, 52), now: now), '7:52 PM');
    expect(formatRowDate(at(2026, 12, 20, 19, 52), now: now), '20 Dec');
    expect(formatMinutes(120), '2:00 AM');
    expect(formatMinutes(0), '12:00 AM');
    expect(formatMinutes(720), '12:00 PM');
    expect(formatMinutes(1439), '11:59 PM');
  });

  test('count words', () {
    expect(countWord(0, 'file'), '0 files');
    expect(countWord(1, 'file'), '1 file');
    expect(countWord(2, 'file'), '2 files');
    expect(countWord(2, 'entry', plural: 'entries'), '2 entries');
  });

  test('a range of a file says its unit once when it can', () {
    const mb = 1 << 20, gb = 1 << 30;
    expect(formatRange(0, 738 * mb), '0 to 738 MB');
    expect(formatRange(738 * mb, (1.48 * gb).round()), '738 MB to 1.48 GB');
    expect(formatRange((2.21 * gb).round(), (2.95 * gb).round()), '2.21 to 2.95 GB');
    expect(formatRange((5.16 * gb).round(), (5.9 * gb).round()), '5.16 to 5.9 GB');
    expect(formatRange(10 * gb, 20 * gb), '10 to 20 GB');
  });
}
