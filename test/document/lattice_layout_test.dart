import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position, [Size size = const Size(160, 44)]) {
  return Node(id: id, type: 'default', position: position, size: size);
}

void main() {
  group('latticeAnchorTopLeft', () {
    test('top-left origin passes position through as-is', () {
      const node = Node(
        id: 'n1',
        type: 'default',
        position: Offset(10, 20),
        size: Size(100, 50),
      );
      expect(
        latticeAnchorTopLeft(node, Offset.zero),
        equals(const Offset(10, 20)),
      );
    });

    test('center origin shifts by half size', () {
      const node = Node(
        id: 'n1',
        type: 'default',
        position: Offset(10, 20),
        size: Size(100, 50),
      );
      expect(
        latticeAnchorTopLeft(node, const Offset(0.5, 0.5)),
        equals(const Offset(-40, -5)),
      );
    });

    test('per-node origin override wins over default', () {
      const node = Node(
        id: 'n1',
        type: 'default',
        position: Offset(100, 100),
        origin: Offset(0.5, 0.5),
        size: Size(20, 20),
      );
      expect(
        latticeAnchorTopLeft(node, Offset.zero),
        equals(const Offset(90, 90)),
      );
    });
  });

  group('latticeAbsoluteTopLeft', () {
    test('nested child resolves through parent', () {
      const parent = Node(
        id: 'parent',
        type: 'default',
        position: Offset(100, 50),
      );
      const child = Node(
        id: 'child',
        type: 'default',
        position: Offset(10, 10),
        parentId: 'parent',
      );
      final nodes = <String, Node>{'parent': parent, 'child': child};
      expect(
        latticeAbsoluteTopLeft(nodes, 'child', defaultOrigin: Offset.zero),
        equals(const Offset(110, 60)),
      );
    });

    test('unknown id returns Offset.zero', () {
      expect(
        latticeAbsoluteTopLeft(
          const <String, Node>{},
          'ghost',
          defaultOrigin: Offset.zero,
        ),
        equals(Offset.zero),
      );
    });

    test('missing parent id stops gracefully', () {
      const orphan = Node(
        id: 'orphan',
        type: 'default',
        position: Offset(7, 8),
        parentId: 'ghost',
      );
      final nodes = <String, Node>{'orphan': orphan};
      expect(
        latticeAbsoluteTopLeft(nodes, 'orphan', defaultOrigin: Offset.zero),
        equals(const Offset(7, 8)),
      );
    });

    test('parent cycle terminates with a finite offset', () {
      const a = Node(
        id: 'a',
        type: 'default',
        position: Offset(10, 10),
        parentId: 'b',
      );
      const b = Node(
        id: 'b',
        type: 'default',
        position: Offset(5, 5),
        parentId: 'a',
      );
      final nodes = <String, Node>{'a': a, 'b': b};
      final result = latticeAbsoluteTopLeft(
        nodes,
        'a',
        defaultOrigin: Offset.zero,
      );
      expect(result.dx.isFinite, isTrue);
      expect(result.dy.isFinite, isTrue);
    });
  });

  group('latticeAbsoluteRect', () {
    test('returns topLeft & size', () {
      const parent = Node(
        id: 'parent',
        type: 'default',
        position: Offset(100, 50),
      );
      const child = Node(
        id: 'child',
        type: 'default',
        position: Offset(10, 10),
        size: Size(20, 30),
        parentId: 'parent',
      );
      final nodes = <String, Node>{'parent': parent, 'child': child};
      expect(
        latticeAbsoluteRect(nodes, 'child', defaultOrigin: Offset.zero),
        equals(const Offset(110, 60) & const Size(20, 30)),
      );
    });
  });

  group('latticeAllowedExtentRect', () {
    test('coordinate extents use the stored rect in position space', () {
      const CoordinateExtent extent = CoordinateExtent(
        Rect.fromLTWH(0, 0, 200, 200),
      );
      final Node parent = _node(
        'p',
        const Offset(100, 100),
        const Size(300, 300),
      );
      final Node child = _node(
        'c',
        const Offset(120, 120),
        const Size(40, 40),
      ).copyWith(parentId: 'p', extent: extent);
      final nodes = <String, Node>{'p': parent, 'c': child};

      // Child positions are parent-relative, so the stored rect applies
      // unchanged (extent is parent-local too).
      expect(latticeAllowedExtentRect(nodes, child), equals(extent.rect));
    });

    test('parent extents resolve to the parent local rect', () {
      final Node parent = _node(
        'p',
        const Offset(100, 100),
        const Size(300, 300),
      );
      final Node child = _node(
        'c',
        const Offset(20, 20),
        const Size(40, 40),
      ).copyWith(parentId: 'p', extent: const ParentExtent());
      final nodes = <String, Node>{'p': parent, 'c': child};

      expect(
        latticeAllowedExtentRect(nodes, child),
        equals(Offset.zero & const Size(300, 300)),
      );
    });

    test('parent extents are unconstrained when growing or orphaned', () {
      final Node parent = _node('p', Offset.zero, const Size(300, 300));
      final Node growing = _node('g', const Offset(20, 20)).copyWith(
        parentId: 'p',
        expandParent: true,
        extent: const ParentExtent(),
      );
      final Node orphan = _node(
        'o',
        const Offset(20, 20),
      ).copyWith(parentId: 'ghost', extent: const ParentExtent());
      final nodes = <String, Node>{'p': parent, 'g': growing, 'o': orphan};

      expect(latticeAllowedExtentRect(nodes, growing), isNull);
      expect(latticeAllowedExtentRect(nodes, orphan), isNull);
      expect(latticeAllowedExtentRect(nodes, parent), isNull);
    });
  });

  group('latticeClampPositionToExtent', () {
    const Rect allowed = Rect.fromLTWH(0, 0, 200, 200);

    test('clamps the top-left into the allowed rect', () {
      const Node node = Node(
        id: 'n',
        type: 'default',
        position: Offset.zero,
        size: Size(40, 40),
      );

      expect(
        latticeClampPositionToExtent(
          node,
          const Offset(1000, 1000),
          allowed,
          defaultOrigin: Offset.zero,
        ),
        equals(const Offset(160, 160)),
      );
      expect(
        latticeClampPositionToExtent(
          node,
          const Offset(-50, -50),
          allowed,
          defaultOrigin: Offset.zero,
        ),
        equals(Offset.zero),
      );
      expect(
        latticeClampPositionToExtent(
          node,
          const Offset(50, 50),
          allowed,
          defaultOrigin: Offset.zero,
        ),
        equals(const Offset(50, 50)),
      );
    });

    test('center origin clamps the top-left, not the anchor', () {
      const Node node = Node(
        id: 'n',
        type: 'default',
        position: Offset.zero,
        origin: Offset(0.5, 0.5),
        size: Size(40, 40),
      );

      // topLeft = position - 20, so the anchor may reach 180.
      expect(
        latticeClampPositionToExtent(
          node,
          const Offset(1000, 1000),
          allowed,
          defaultOrigin: Offset.zero,
        ),
        equals(const Offset(180, 180)),
      );
      expect(
        latticeClampPositionToExtent(
          node,
          Offset.zero,
          allowed,
          defaultOrigin: Offset.zero,
        ),
        equals(const Offset(20, 20)),
      );
    });

    test('nodes larger than the allowed rect pin to its top-left', () {
      const Node node = Node(
        id: 'n',
        type: 'default',
        position: Offset.zero,
        size: Size(400, 400),
      );

      expect(
        latticeClampPositionToExtent(
          node,
          const Offset(30, 30),
          allowed,
          defaultOrigin: Offset.zero,
        ),
        equals(Offset.zero),
      );
    });
  });

  group('latticeClampResizeRect', () {
    test('clamps the far edge to the allowed rect', () {
      final Rect clamped = latticeClampResizeRect(
        const Rect.fromLTWH(0, 0, 500, 500),
        const Rect.fromLTWH(0, 0, 100, 100),
        minSize: const Size(40, 40),
      );
      expect(clamped, equals(const Rect.fromLTWH(0, 0, 100, 100)));
    });

    test('clamps a west/north growth to the allowed near edge', () {
      final Rect clamped = latticeClampResizeRect(
        const Rect.fromLTWH(-80, -80, 120, 120),
        const Rect.fromLTWH(0, 0, 100, 100),
        minSize: const Size(40, 40),
      );
      expect(clamped, equals(const Rect.fromLTWH(0, 0, 40, 40)));
    });

    test('keeps min size when the allowed rect is smaller', () {
      final Rect clamped = latticeClampResizeRect(
        const Rect.fromLTWH(0, 0, 10, 10),
        const Rect.fromLTWH(0, 0, 50, 50),
        minSize: const Size(40, 40),
      );
      expect(clamped.size, equals(const Size(40, 40)));
    });
  });

  group('latticeParentExpansions', () {
    test('expands a parent to the right and bottom', () {
      final Map<String, Node> nodes = <String, Node>{
        'parent': _node('parent', Offset.zero, const Size(200, 200)),
        'child': _node(
          'child',
          const Offset(50, 50),
          const Size(40, 40),
        ).copyWith(parentId: 'parent', expandParent: true),
      };

      final Map<String, ({Offset position, Size size})> result =
          latticeParentExpansions(
            nodes,
            <String, Offset>{'child': const Offset(400, 300)},
            const <String, Size>{},
            defaultOrigin: Offset.zero,
          );

      expect(result.keys, equals(<String>['parent']));
      expect(result['parent']!.size, equals(const Size(440, 340)));
      expect(result['parent']!.position, equals(Offset.zero));
    });

    test('expands a parent to the left by shifting it', () {
      final Map<String, Node> nodes = <String, Node>{
        'parent': _node('parent', const Offset(100, 100), const Size(200, 200)),
        'child': _node(
          'child',
          const Offset(120, 120),
          const Size(40, 40),
        ).copyWith(parentId: 'parent', expandParent: true),
      };

      // Child positions are parent-relative: (-100,-100) puts the child's
      // absolute top-left at (0,0).
      final Map<String, ({Offset position, Size size})> result =
          latticeParentExpansions(
            nodes,
            <String, Offset>{'child': const Offset(-100, -100)},
            const <String, Size>{},
            defaultOrigin: Offset.zero,
          );

      expect(result['parent']!.position, equals(Offset.zero));
      expect(result['parent']!.size, equals(const Size(300, 300)));
    });

    test('ignores moved nodes without expandParent', () {
      final Map<String, Node> nodes = <String, Node>{
        'parent': _node('parent', Offset.zero, const Size(200, 200)),
        'child': _node(
          'child',
          const Offset(50, 50),
          const Size(40, 40),
        ).copyWith(parentId: 'parent'),
      };

      expect(
        latticeParentExpansions(
          nodes,
          <String, Offset>{'child': const Offset(400, 300)},
          const <String, Size>{},
          defaultOrigin: Offset.zero,
        ),
        isEmpty,
      );
    });

    test('walks the ancestor chain while it keeps overflowing', () {
      final Map<String, Node> nodes = <String, Node>{
        'grand': _node('grand', Offset.zero, const Size(500, 500)),
        'parent': _node(
          'parent',
          const Offset(100, 100),
          const Size(200, 200),
        ).copyWith(parentId: 'grand', expandParent: true),
        'child': _node(
          'child',
          const Offset(50, 50),
          const Size(40, 40),
        ).copyWith(parentId: 'parent', expandParent: true),
      };

      // Child absolute top-left: (100,100) + (500,500) = (600,600).
      final Map<String, ({Offset position, Size size})> result =
          latticeParentExpansions(
            nodes,
            <String, Offset>{'child': const Offset(500, 500)},
            const <String, Size>{},
            defaultOrigin: Offset.zero,
          );

      expect(result['parent']!.position, equals(const Offset(100, 100)));
      expect(result['parent']!.size, equals(const Size(540, 540)));
      expect(result['grand']!.position, equals(Offset.zero));
      expect(result['grand']!.size, equals(const Size(640, 640)));
    });
  });
}
