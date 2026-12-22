/// Display formatting. Sizes are counted in 1024s and labelled KB, MB, GB.
library;

const _units = ['B', 'KB', 'MB', 'GB', 'TB'];
const _bitUnits = ['bit', 'Kbit', 'Mbit', 'Gbit', 'Tbit'];

/// Trailing ".0" dropped. As the boards: gigabytes and speeds keep one decimal
/// up to 100 ("14.2 GB", "10.3 MB/s"), everything else up to 10 ("96 MB").
String _num(double v, {required bool fine}) {
  if (v >= (fine ? 99.95 : 9.95)) return v.round().toString();
  final s = v.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// The unit whose number stays below 1024 once rounded.
int _unitFor(double v) {
  var u = 0;
  while (u < 4 && v / _pow(u) >= 1023.5) {
    u++;
  }
  return u;
}

String _scaled(double v, List<String> labels, String suffix, {bool speed = false}) {
  final u = _unitFor(v);
  return '${_num(v / _pow(u), fine: u >= 3 || (speed && u == 2))} ${labels[u]}$suffix';
}

double _pow(int u) => u == 0 ? 1 : (1 << (10 * u)).toDouble();

/// "412 MB". Negative means unknown.
String formatBytes(int bytes) => bytes < 0 ? 'Unknown' : _scaled(bytes.toDouble(), _units, '');

/// "3.7 of 5.9 GB", sharing the unit of the total. Unknown total shows the size alone.
String formatPair(int done, int total) {
  if (total < 0) return formatBytes(done);
  final u = _unitFor(total.toDouble());
  final d = done < 0 ? 0 : done;
  return '${_num(d / _pow(u), fine: u >= 3)} of ${_num(total / _pow(u), fine: u >= 3)} ${_units[u]}';
}

/// Part of a file: "0 to 738 MB", "738 MB to 1.48 GB", "2.21 to 2.95 GB". Gigabytes keep two decimals, as parts are close.
String formatRange(int from, int to) {
  (String, String) one(int v) {
    final u = _unitFor(v.toDouble());
    final n = v / _pow(u);
    return (u >= 3 ? n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '') : _num(n, fine: false), _units[u]);
  }

  final (a, ua) = one(from);
  final (b, ub) = one(to);
  return from == 0 || ua == ub ? '$a to $b $ub' : '$a $ua to $b $ub';
}

/// "8.4 MB/s", or "67 Mbit/s" when [bits] is on.
String formatSpeed(int bytesPerSec, {bool bits = false}) {
  final v = bytesPerSec < 0 ? 0 : bytesPerSec;
  return bits ? _scaled(v * 8.0, _bitUnits, '/s') : _scaled(v.toDouble(), _units, '/s', speed: true);
}

/// "4 min left", "50 s left", "1 h 20 min left". Empty when unknown.
String formatTimeLeft(int sec, {bool approx = false}) {
  if (sec < 0) return '';
  final String t;
  if (sec < 60) {
    // Something is still left while it says so.
    t = '${sec < 1 ? 1 : sec} s';
  } else {
    final m = (sec / 60).round();
    if (m < 60) {
      t = '$m min';
    } else if (m < 1440) {
      t = _hm(m ~/ 60, 'h', m % 60, 'min');
    } else {
      final h = (m / 60).round();
      t = _hm(h ~/ 24, 'd', h % 24, 'h');
    }
  }
  return '${approx ? 'about ' : ''}$t left';
}

String _hm(int a, String au, int b, String bu) => b == 0 ? '$a $au' : '$a $au $b $bu';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Minutes after midnight as "2:00 AM".
String formatMinutes(int m) {
  final h = (m ~/ 60) % 24;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${(m % 60).toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
}

String formatClock(int epochMs) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
  return formatMinutes(d.hour * 60 + d.minute);
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

String _day(DateTime d, DateTime now) => '${d.day} ${_months[d.month - 1]}${d.year == now.year ? '' : ' ${d.year}'}';

/// "Today, 8:32 PM" or "18 Dec" (with the year when it is not this year).
String formatDate(int epochMs, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
  return _sameDay(d, n) ? 'Today, ${formatClock(epochMs)}' : _day(d, n);
}

/// For list rows: the time alone for today, else "18 Dec".
String formatRowDate(int epochMs, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
  return _sameDay(d, n) ? formatClock(epochMs) : _day(d, n);
}

/// "1 file", "3 files". Pass [plural] for irregular words.
String countWord(int n, String one, {String? plural}) => '$n ${n == 1 ? one : (plural ?? '${one}s')}';
