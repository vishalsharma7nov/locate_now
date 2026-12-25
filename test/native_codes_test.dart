import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:locate_now/locate_now.dart';

/// Native sources that send error codes to Dart.
const List<String> _nativeSources = <String>[
  'android/src/main/kotlin/com/hovr/locate_now/LocationRules.kt',
  'darwin/locate_now/Sources/locate_now/LocationRules.swift',
];

void main() {
  final Set<String> dartCodes = LocationFailure.values
      .map((LocationFailure f) => f.code)
      .toSet();

  for (final String path in _nativeSources) {
    test('every error code in $path is known to Dart', () {
      final String source = File(path).readAsStringSync();
      // Kotlin: const val NAME = "CODE"; Swift: static let name = "CODE"
      final Iterable<String> codes = RegExp(
        r'(?:const val|static let) \w+ = "([A-Z_]+)"',
      ).allMatches(source).map((RegExpMatch m) => m.group(1)!);
      expect(codes, isNotEmpty, reason: 'no codes found in $path');
      for (final String code in codes) {
        expect(dartCodes, contains(code), reason: '$code from $path');
      }
    });
  }
}
