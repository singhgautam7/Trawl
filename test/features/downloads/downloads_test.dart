import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/features/downloads/downloads_page.dart';

import '../support.dart';

void main() {
  goldenScreen('downloads_all', () => const DownloadsPage());
  goldenScreen('downloads_tall', () => const DownloadsPage(), height: 1700);
}
