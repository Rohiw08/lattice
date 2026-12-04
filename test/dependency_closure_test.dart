import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Dependency-closure guard.
///
/// Implementation code under `lib/src/` must not import packages outside
/// the small allowed set: `flutter`, `flutter_riverpod`, and `riverpod`.
void main() {
  test('lattice implementation imports no banned packages', () {
    const banned = <String>[
      'package:freezed_annotation',
      'package:equatable',
      'package:uuid',
      'package:vector_math',
    ];
    final srcDir = Directory('lib/src');
    expect(srcDir.existsSync(), isTrue, reason: 'lib/src/ must exist');
    final offenders = <String>[];
    for (final entity in srcDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final package in banned) {
        if (source.contains(package)) {
          offenders.add('${entity.path} imports $package');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
