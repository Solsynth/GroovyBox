import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Mock Mode artwork is opt-in and never a release asset', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();

    // `tool/mock.dart` injects these lines for a single mock run/build and
    // restores the file afterwards. Seeing one here means a normal release
    // would ship the demo covers and avatars.
    expect(
      RegExp(r'^\s*-\s*assets/mock/', multiLine: true).hasMatch(pubspec),
      isFalse,
      reason:
          'assets/mock/ must stay out of pubspec.yaml; run mock builds with '
          '`dart run tool/mock.dart ...`.',
    );
  });
}
