import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

void main() {
  group('NodeExtent', () {
    test('variants round-trip through JSON', () {
      const Node parentClamp = Node(
        id: 'a',
        type: 'default',
        position: Offset.zero,
        extent: ParentExtent(),
      );
      const Node coordinateClamp = Node(
        id: 'b',
        type: 'default',
        position: Offset.zero,
        extent: CoordinateExtent(Rect.fromLTWH(10, 20, 200, 100)),
      );

      expect(Node.fromJson(parentClamp.toJson()), parentClamp);
      expect(Node.fromJson(coordinateClamp.toJson()), coordinateClamp);
      expect(coordinateClamp.copyWith(extent: null).extent, isNull);
    });

    test('extents are value types', () {
      const CoordinateExtent coordinate = CoordinateExtent(
        Rect.fromLTWH(0, 0, 10, 10),
      );
      expect(
        coordinate,
        equals(const CoordinateExtent(Rect.fromLTWH(0, 0, 10, 10))),
      );
      expect(coordinate, isNot(equals(const ParentExtent())));
      expect(const ParentExtent(), equals(const ParentExtent()));
      expect(
        const ParentExtent().hashCode,
        equals(const ParentExtent().hashCode),
      );
    });

    test('unknown extent JSON throws', () {
      expect(
        () => NodeExtent.fromJson(<String, Object?>{'type': 'nope'}),
        throwsArgumentError,
      );
    });
  });
}
