import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/internal/equality.dart';

void main() {
  test('setsEqual compares contents, not identity', () {
    expect(setsEqual<int>(<int>{1, 2}, <int>{2, 1}), isTrue);
    expect(setsEqual<int>(<int>{1}, <int>{1, 2}), isFalse);
    expect(setsEqual<int>(<int>{}, <int>{}), isTrue);
    expect(setsEqual<String>(<String>{'a'}, <String>{'b'}), isFalse);
  });

  test('mapsEqual compares keys and values', () {
    expect(
      mapsEqual<String, int>(<String, int>{'a': 1}, <String, int>{'a': 1}),
      isTrue,
    );
    expect(
      mapsEqual<String, int>(<String, int>{'a': 1}, <String, int>{'a': 2}),
      isFalse,
    );
    expect(
      mapsEqual<String, int>(<String, int>{'a': 1}, <String, int>{'b': 1}),
      isFalse,
    );
    expect(
      mapsEqual<String, int>(
        <String, int>{'a': 1},
        <String, int>{'a': 1, 'b': 2},
      ),
      isFalse,
    );
  });
}
