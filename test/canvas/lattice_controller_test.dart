import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, [Offset offset = Offset.zero, Size? size]) {
  return Node(
    id: id,
    type: 'default',
    position: offset,
    size: size ?? const Size(160, 44),
  );
}

const Edge _edgeAB = Edge(
  id: 'e1',
  source: Endpoint(nodeId: 'a'),
  target: Endpoint(nodeId: 'b'),
);

void main() {
  group('LatticeOptions value', () {
    test('==/hashCode/copyWith/defaults', () {
      const a = LatticeOptions();
      const b = LatticeOptions();
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.minZoom, equals(0.05));
      expect(a.maxZoom, equals(4.0));
      expect(a.defaultViewport, isNull);
      expect(a.snapToGrid, isFalse);
      expect(a.snapGrid, equals(const Size(15, 15)));
      expect(a.autoPanOnNodeDrag, isTrue);
      expect(a.autoPanOnConnect, isTrue);
      expect(a.autoPanOnSelection, isTrue);
      expect(a.autoPanSpeed, equals(15.0));
      expect(a.autoPanEdgePadding, equals(40.0));
      expect(
        a.copyWith(maxZoom: 2.0),
        equals(const LatticeOptions(minZoom: 0.05, maxZoom: 2.0)),
      );
    });
  });

  group('LatticeController', () {
    test(
      'initial nodes readable via container.read(latticeDocumentProvider)',
      () {
        final controller = LatticeController(
          initialNodes: [_node('a'), _node('b', const Offset(1, 2))],
        );
        addTearDown(controller.dispose);
        final document = controller.container.read(latticeDocumentProvider);
        expect(document.nodes.keys, unorderedEquals(<String>['a', 'b']));
        expect(controller.document, equals(document));
        expect(controller.isAttached, isFalse);
      },
    );

    test('setNodes notifies controller listeners exactly once', () {
      final controller = LatticeController(initialNodes: [_node('a')]);
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);
      controller.setNodes([_node('a'), _node('c')]);
      expect(notifications, equals(1));
      expect(
        controller.container.read(latticeDocumentProvider).nodes.keys,
        unorderedEquals(<String>['a', 'c']),
      );
    });

    test('setEdges replaces edges only', () {
      final controller = LatticeController(
        initialNodes: [_node('a'), _node('b')],
        initialEdges: const [_edgeAB],
      );
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);
      const edge2 = Edge(
        id: 'e2',
        source: Endpoint(nodeId: 'b'),
        target: Endpoint(nodeId: 'a'),
      );
      controller.setEdges(const [edge2]);
      expect(notifications, equals(1));
      final document = controller.container.read(latticeDocumentProvider);
      expect(document.edges.keys, unorderedEquals(<String>['e2']));
      // Nodes untouched.
      expect(document.nodes.keys, unorderedEquals(<String>['a', 'b']));
    });

    test('load replaces all three parts and clears selection', () {
      final controller = LatticeController(
        initialNodes: [_node('a')],
        initialEdges: const [_edgeAB],
      );
      addTearDown(controller.dispose);
      controller.container
          .read(latticeSelectionProvider.notifier)
          .setSelection(const Selection(nodes: {'a'}, edges: {'e1'}));
      const viewport = ViewportValue(offset: Offset(5, 6), zoom: 2.0);
      final next = Document(
        nodes: {'z': _node('z')},
        edges: const {},
        viewport: viewport,
      );
      var notifications = 0;
      controller.addListener(() => notifications++);
      controller.load(next);
      expect(notifications, equals(1));
      expect(controller.document, equals(next));
      expect(
        controller.container.read(latticeSelectionProvider).isEmpty,
        isTrue,
      );
    });

    test('options setter does not notify', () {
      final controller = LatticeController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);
      controller.options = const LatticeOptions(maxZoom: 2.0);
      expect(notifications, equals(0));
      expect(controller.options.maxZoom, 2.0);
    });

    test('double dispose() does not throw', () {
      final controller = LatticeController(initialNodes: [_node('a')]);
      controller.dispose();
      expect(controller.dispose, returnsNormally);
    });
  });

  group('controller zoom bounds', () {
    test('zoomIn/zoomOut clamp to the default option bounds', () {
      final controller = LatticeController(initialNodes: [_node('a')]);
      addTearDown(controller.dispose);
      final camera = controller.container.read(latticeCameraProvider.notifier);

      camera.setViewport(const ViewportValue(zoom: 4.0));
      controller.zoomIn();
      expect(camera.viewport.zoom, closeTo(4.0, 1e-9));

      camera.setViewport(const ViewportValue(zoom: 0.05));
      controller.zoomOut();
      expect(camera.viewport.zoom, closeTo(0.05, 1e-9));
    });

    test('zoomIn honors a custom maxZoom', () {
      final controller = LatticeController(
        initialNodes: [_node('a')],
        options: const LatticeOptions(maxZoom: 1.5),
      );
      addTearDown(controller.dispose);
      final camera = controller.container.read(latticeCameraProvider.notifier);

      camera.setViewport(const ViewportValue(zoom: 1.2));
      controller.zoomIn();
      expect(camera.viewport.zoom, closeTo(1.5, 1e-9));
    });
  });

  group('hidden flags', () {
    test('tapAt ignores hidden nodes; selectAll skips hidden nodes/edges', () {
      final controller = LatticeController(
        initialNodes: [
          const Node(
            id: 'hidden',
            type: 'default',
            position: Offset(100, 100),
            hidden: true,
          ),
          _node('shown', const Offset(400, 300)),
        ],
        initialEdges: const [
          Edge(
            id: 'hiddenEdge',
            hidden: true,
            source: Endpoint(nodeId: 'shown'),
            target: Endpoint(nodeId: 'shown'),
          ),
          Edge(
            id: 'shownEdge',
            source: Endpoint(nodeId: 'shown'),
            target: Endpoint(nodeId: 'shown'),
          ),
        ],
      );
      addTearDown(controller.dispose);

      controller.tapAt(const Offset(150, 120));
      expect(
        controller.container.read(latticeSelectionProvider).isEmpty,
        isTrue,
      );

      controller.selectAll();
      final Selection selection = controller.container.read(
        latticeSelectionProvider,
      );
      expect(selection.nodes, equals(<String>{'shown'}));
      expect(selection.edges, equals(<String>{'shownEdge'}));
    });
  });

  group('node extents', () {
    test('drag clamps to a coordinate extent', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(60, 60), const Size(40, 40)).copyWith(
            extent: const CoordinateExtent(Rect.fromLTWH(0, 0, 200, 200)),
          ),
        ],
      );
      addTearDown(controller.dispose);

      controller.beginNodeDrag('a');
      controller.updateNodeDrag(const Offset(1000, 1000));
      controller.endNodeDrag();

      expect(
        controller.document.nodes['a']!.position,
        equals(const Offset(160, 160)),
      );
    });

    test('coordinate extents are parent-relative', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[
          _node('parent', const Offset(100, 100), const Size(300, 300)),
          _node('child', const Offset(120, 120), const Size(40, 40)).copyWith(
            parentId: 'parent',
            extent: const CoordinateExtent(Rect.fromLTWH(0, 0, 200, 200)),
          ),
        ],
      );
      addTearDown(controller.dispose);

      controller.beginNodeDrag('child');
      controller.updateNodeDrag(const Offset(1000, 1000));
      controller.endNodeDrag();

      // Position is parent-local, so the extent's (200,200) far corner
      // minus the 40px child size bounds the top-left at (160,160).
      expect(
        controller.document.nodes['child']!.position,
        equals(const Offset(160, 160)),
      );
    });

    test('parent extent clamps unless expandParent is set', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[
          _node('parent', const Offset(100, 100), const Size(300, 300)),
          _node(
            'child',
            const Offset(120, 120),
            const Size(40, 40),
          ).copyWith(parentId: 'parent', extent: const ParentExtent()),
          _node('growing', const Offset(20, 20), const Size(40, 40)).copyWith(
            parentId: 'parent',
            expandParent: true,
            extent: const ParentExtent(),
          ),
        ],
      );
      addTearDown(controller.dispose);

      controller.beginNodeDrag('child');
      controller.updateNodeDrag(const Offset(1000, 1000));
      controller.endNodeDrag();
      expect(
        controller.document.nodes['child']!.position,
        equals(const Offset(260, 260)),
      );

      controller.beginNodeDrag('growing');
      controller.updateNodeDrag(const Offset(1000, 0));
      controller.endNodeDrag();
      expect(
        controller.document.nodes['growing']!.position,
        equals(const Offset(1020, 20)),
      );
    });

    test('resize clamps the resulting rect to the extent', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero, const Size(40, 40)).copyWith(
            resizable: true,
            extent: const CoordinateExtent(Rect.fromLTWH(0, 0, 100, 100)),
          ),
        ],
      );
      addTearDown(controller.dispose);

      controller.beginResize('a', ResizeHandle.bottomRight);
      controller.updateResize(const Offset(1000, 1000));
      controller.endResize();

      final Node a = controller.document.nodes['a']!;
      expect(a.position, equals(Offset.zero));
      expect(a.size, equals(const Size(100, 100)));
    });
  });

  group('autoSize measurement', () {
    test('applyMeasuredSize writes size without a history entry', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[_node('a').copyWith(autoSize: true)],
      );
      addTearDown(controller.dispose);

      controller.applyMeasuredSize('a', const Size(120, 60));
      expect(controller.document.nodes['a']!.size, equals(const Size(120, 60)));
      expect(controller.canUndo, isFalse);
      controller.undo();
      expect(controller.document.nodes['a']!.size, equals(const Size(120, 60)));
    });

    test('applyMeasuredSize ignores non-autoSize nodes', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[_node('a')],
      );
      addTearDown(controller.dispose);

      controller.applyMeasuredSize('a', const Size(120, 60));
      expect(controller.document.nodes['a']!.size, equals(const Size(160, 44)));
      expect(controller.canUndo, isFalse);
    });

    test('applyMeasuredSize ignores autoSize nodes with children', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[
          _node('parent').copyWith(autoSize: true),
          _node(
            'child',
            const Offset(10, 10),
            const Size(40, 40),
          ).copyWith(parentId: 'parent'),
        ],
      );
      addTearDown(controller.dispose);

      controller.applyMeasuredSize('parent', const Size(300, 300));
      expect(
        controller.document.nodes['parent']!.size,
        equals(const Size(160, 44)),
      );
      expect(controller.canUndo, isFalse);
    });

    test('endResize clears autoSize on the resized node', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[
          _node('a').copyWith(autoSize: true, resizable: true),
        ],
      );
      addTearDown(controller.dispose);

      controller.beginResize('a', ResizeHandle.bottomRight);
      controller.updateResize(const Offset(40, 20));
      controller.endResize();

      final Node a = controller.document.nodes['a']!;
      expect(a.autoSize, isFalse);
      expect(a.size, equals(const Size(200, 64)));
    });
  });

  group('snapToGrid', () {
    LatticeController snapped(List<Node> nodes) {
      return LatticeController(
        initialNodes: nodes,
        options: const LatticeOptions(snapToGrid: true),
      );
    }

    test('drag snaps live positions to the default 15px grid', () {
      final LatticeController controller = snapped(<Node>[
        _node('a', const Offset(10, 10)),
      ]);
      addTearDown(controller.dispose);

      controller.beginNodeDrag('a');
      controller.updateNodeDrag(const Offset(20, 0));
      var drag = controller.container.read(latticeDragProvider);
      // Both axes snap: (30,10) lands on the nearest lines (30,15).
      expect(drag.livePositions['a'], equals(const Offset(30, 15)));

      // Accumulated (33,14) snaps to the nearest grid lines (30,15).
      controller.updateNodeDrag(const Offset(3, 4));
      drag = controller.container.read(latticeDragProvider);
      expect(drag.livePositions['a'], equals(const Offset(30, 15)));

      controller.endNodeDrag();
      expect(
        controller.document.nodes['a']!.position,
        equals(const Offset(30, 15)),
      );
      controller.undo();
      expect(
        controller.document.nodes['a']!.position,
        equals(const Offset(10, 10)),
      );
    });

    test('multi-drag shares one snap offset, preserving spacing', () {
      final LatticeController controller = snapped(<Node>[
        _node('a', const Offset(10, 10)),
        _node('b', const Offset(40, 10)),
      ]);
      addTearDown(controller.dispose);

      controller.select(<String>{'a', 'b'});
      controller.beginNodeDrag('a');
      controller.updateNodeDrag(const Offset(10, 0));

      // First target 20 snaps to 15 (offset -5); b moves by the same
      // offset: 40 + 10 - 5 = 45. Spacing stays 30; both y targets
      // (10) snap to 15.
      final DragState drag = controller.container.read(latticeDragProvider);
      expect(drag.livePositions['a'], equals(const Offset(15, 15)));
      expect(drag.livePositions['b'], equals(const Offset(45, 15)));
    });

    test('resize snaps the moving edges to the grid', () {
      final LatticeController controller = snapped(<Node>[
        _node(
          'a',
          const Offset(10, 10),
          const Size(160, 44),
        ).copyWith(resizable: true),
      ]);
      addTearDown(controller.dispose);

      controller.beginResize('a', ResizeHandle.bottomRight);
      controller.updateResize(const Offset(20, 20));
      controller.endResize();

      // Right edge 190 snaps to 195, bottom edge 74 to 75.
      final Node a = controller.document.nodes['a']!;
      expect(a.position, equals(const Offset(10, 10)));
      expect(a.size, equals(const Size(185, 65)));
    });
  });

  group('expandParent', () {
    test('dragging a child grows its parent as one undo step', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[
          _node('parent', Offset.zero, const Size(200, 200)),
          _node(
            'child',
            const Offset(120, 120),
            const Size(40, 40),
          ).copyWith(parentId: 'parent', expandParent: true),
        ],
      );
      addTearDown(controller.dispose);

      controller.beginNodeDrag('child');
      controller.updateNodeDrag(const Offset(300, 300));

      // Growth is live-only until the drag ends.
      final DragState drag = controller.container.read(latticeDragProvider);
      expect(drag.liveSizes['parent'], equals(const Size(460, 460)));
      expect(
        controller.document.nodes['parent']!.size,
        equals(const Size(200, 200)),
      );

      controller.endNodeDrag();
      expect(
        controller.document.nodes['parent']!.size,
        equals(const Size(460, 460)),
      );
      expect(
        controller.document.nodes['child']!.position,
        equals(const Offset(420, 420)),
      );

      controller.undo();
      expect(
        controller.document.nodes['parent']!.size,
        equals(const Size(200, 200)),
      );
      expect(
        controller.document.nodes['child']!.position,
        equals(const Offset(120, 120)),
      );
    });

    test('dragging past the top-left keeps the child under the cursor', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[
          _node('parent', const Offset(100, 100), const Size(200, 200)),
          _node(
            'child',
            const Offset(120, 120),
            const Size(40, 40),
          ).copyWith(parentId: 'parent', expandParent: true),
        ],
      );
      addTearDown(controller.dispose);

      controller.beginNodeDrag('child');
      controller.updateNodeDrag(const Offset(-200, -200));
      controller.endNodeDrag();

      // The child's absolute target was (20,20); the parent shifted its
      // top-left there and the child's relative position was compensated.
      expect(
        controller.document.nodes['parent']!.position,
        equals(const Offset(20, 20)),
      );
      expect(
        controller.document.nodes['parent']!.size,
        equals(const Size(280, 280)),
      );
      expect(controller.document.nodes['child']!.position, equals(Offset.zero));

      controller.undo();
      expect(
        controller.document.nodes['parent']!.position,
        equals(const Offset(100, 100)),
      );
      expect(
        controller.document.nodes['child']!.position,
        equals(const Offset(120, 120)),
      );
    });

    test('resizing a child grows its parent in the same undo step', () {
      final LatticeController controller = LatticeController(
        initialNodes: <Node>[
          _node('parent', Offset.zero, const Size(200, 200)),
          _node(
            'child',
            const Offset(100, 100),
            const Size(40, 40),
          ).copyWith(parentId: 'parent', resizable: true, expandParent: true),
        ],
      );
      addTearDown(controller.dispose);

      controller.beginResize('child', ResizeHandle.bottomRight);
      controller.updateResize(const Offset(200, 200));
      controller.endResize();

      expect(
        controller.document.nodes['parent']!.size,
        equals(const Size(340, 340)),
      );
      expect(
        controller.document.nodes['child']!.size,
        equals(const Size(240, 240)),
      );

      controller.undo();
      expect(
        controller.document.nodes['parent']!.size,
        equals(const Size(200, 200)),
      );
      expect(
        controller.document.nodes['child']!.size,
        equals(const Size(40, 40)),
      );
    });
  });
}
