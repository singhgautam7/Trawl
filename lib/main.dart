import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Theme settings come in here as provider overrides, so the first frame is
  // already the right colour.
  runApp(const ProviderScope(child: TrawlApp()));
}
