import 'package:flutter_test/flutter_test.dart';
import 'package:trawl/core/entitlements.dart';

void main() {
  test('every feature is on', () {
    expect(Feature.values.every(Entitlements.isEnabled), isTrue);
  });
}
