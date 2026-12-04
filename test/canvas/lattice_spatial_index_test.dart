import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(
    id: id,
    type: 'custom',
    position: position,
    size: const Size(100, 100),
  );
}

void main() {
  group('LatticeSpatialIndex', () {
    test('query returns overlapping ids only', () {
      final index = LatticeSpatialIndex();
      index.rebuild(<String, Node>{
        'n1': _node('n1', const Offset(0, 0)),
        'n2': _node('n2', const Offset(500, 500)),
        'n3': _node('n3', const Offset(1000, 0)),
      }, defaultOrigin: Offset.zero);

      expect(
        index.queryNodes(const Rect.fromLTWH(10, 10, 50, 50)),
        equals(<String>{'n1'}),
      );
    });

    test('moveNode updates query results', () {
      final before = _node('n1', const Offset(0, 0));
      final index = LatticeSpatialIndex();
      index.rebuild(<String, Node>{
        'n1': before,
        'n2': _node('n2', const Offset(500, 500)),
      }, defaultOrigin: Offset.zero);

      const oldRect = Rect.fromLTWH(10, 10, 50, 50);
      expect(index.queryNodes(oldRect), equals(<String>{'n1'}));

      final after = Node(
        id: 'n1',
        type: 'custom',
        position: const Offset(2000, 2000),
        size: const Size(100, 100),
      );
      index.moveNode(before, after);

      expect(index.queryNodes(oldRect), isEmpty);
      expect(
        index.queryNodes(const Rect.fromLTWH(2010, 2010, 50, 50)),
        equals(<String>{'n1'}),
      );
    });

    test('rebuild honors defaultOrigin', () {
      final index = LatticeSpatialIndex();
      index.rebuild(<String, Node>{
        'n1': _node('n1', const Offset(100, 100)),
      }, defaultOrigin: const Offset(0.5, 0.5));

      // Absolute rect is (50,50,100,100) with a center origin.
      expect(
        index.queryNodes(const Rect.fromLTWH(0, 0, 60, 60)),
        equals(<String>{'n1'}),
      );
    });

    test(
      'sync rebuilds on key-set changes and applies move deltas otherwise',
      () {
        final index = LatticeSpatialIndex();
        final Map<String, Node> first = <String, Node>{
          'n1': _node('n1', const Offset(0, 0)),
          'n2': _node('n2', const Offset(900, 900)),
        };
        index.sync(first, defaultOrigin: Offset.zero);
        expect(index.rebuildCount, 1);

        // Same map identity: no work at all.
        index.sync(first, defaultOrigin: Offset.zero);
        expect(index.rebuildCount, 1);

        // Same key set, one moved record: incremental delta, no rebuild.
        final Map<String, Node> moved = <String, Node>{
          ...first,
          'n1': _node('n1', const Offset(2000, 0)),
        };
        index.sync(moved, defaultOrigin: Offset.zero);
        expect(index.rebuildCount, 1);
        expect(index.queryNodes(const Rect.fromLTWH(10, 10, 10, 10)), isEmpty);
        expect(
          index.queryNodes(const Rect.fromLTWH(2000, 0, 10, 10)),
          equals(<String>{'n1'}),
        );

        // Added key: rebuild.
        index.sync(<String, Node>{
          ...moved,
          'n3': _node('n3', const Offset(4000, 0)),
        }, defaultOrigin: Offset.zero);
        expect(index.rebuildCount, 2);

        // Removed key: rebuild, so the ghost id leaves the cells.
        index.sync(<String, Node>{
          'n3': _node('n3', const Offset(4000, 0)),
        }, defaultOrigin: Offset.zero);
        expect(index.rebuildCount, 3);
        expect(index.queryNodes(const Rect.fromLTWH(2000, 0, 10, 10)), isEmpty);

        // Origin change: rebuild so absolute rects stay correct.
        index.sync(<String, Node>{
          'n1': _node('n1', const Offset(100, 100)),
        }, defaultOrigin: const Offset(0.5, 0.5));
        expect(index.rebuildCount, 4);
        expect(
          index.queryNodes(const Rect.fromLTWH(0, 0, 60, 60)),
          equals(<String>{'n1'}),
        );
      },
    );

    test('sync delta refreshes descendants of a moved parent', () {
      final Node parent = _node('p', const Offset(0, 0));
      final Node child = Node(
        id: 'c',
        type: 'custom',
        position: const Offset(0, 0),
        size: const Size(50, 50),
        parentId: 'p',
      );
      final index = LatticeSpatialIndex();
      index.sync(<String, Node>{
        'p': parent,
        'c': child,
      }, defaultOrigin: Offset.zero);
      expect(
        index.queryNodes(const Rect.fromLTWH(0, 0, 10, 10)),
        equals(<String>{'p', 'c'}),
      );

      final Node movedParent = parent.copyWith(
        position: const Offset(1000, 1000),
      );
      index.sync(<String, Node>{
        'p': movedParent,
        'c': child,
      }, defaultOrigin: Offset.zero);
      expect(index.rebuildCount, 1);
      expect(index.queryNodes(const Rect.fromLTWH(0, 0, 10, 10)), isEmpty);
      expect(
        index.queryNodes(const Rect.fromLTWH(1000, 1000, 10, 10)),
        equals(<String>{'p', 'c'}),
      );
    });
  });
}
