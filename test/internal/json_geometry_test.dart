import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/internal/json_geometry.dart';

void main() {
  test('offset and size round-trip', () {
    expect(
      decodeOffset(encodeOffset(const Offset(1.5, -2))),
      const Offset(1.5, -2),
    );
    expect(decodeSize(encodeSize(const Size(160, 44))), const Size(160, 44));
  });

  test('rect round-trips and preserves negative coordinates', () {
    const Rect rect = Rect.fromLTRB(-10, -20, 30, 40);
    expect(decodeRect(encodeRect(rect)), rect);
  });

  test('finiteOrZero replaces NaN and infinities', () {
    expect(finiteOrZero(double.nan), 0);
    expect(finiteOrZero(double.infinity), 0);
    expect(finiteOrZero(2.5), 2.5);
  });
}
