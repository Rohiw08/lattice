import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

/// Nodes a(100,100,200x100), b(400,300,100x100), c(700,100,100x50), and a
/// hidden h(900,300,50x50). Edges e1(a→b), e2(b→c), hidden e3(a→c), and
/// non-selectable e4(c→a).
LatticeController _seeded() {
  return LatticeController(
    initialNodes: const <Node>[
      Node(
        id: 'a',
        type: 'process',
        position: Offset(100, 100),
        size: Size(200, 100),
      ),
      Node(
        id: 'b',
        type: 'process',
        position: Offset(400, 300),
        size: Size(100, 100),
      ),
      Node(
        id: 'c',
        type: 'decision',
        position: Offset(700, 100),
        size: Size(100, 50),
      ),
      Node(
        id: 'h',
        type: 'process',
        position: Offset(900, 300),
        size: Size(50, 50),
        hidden: true,
      ),
    ],
    initialEdges: const <Edge>[
      Edge(
        id: 'e1',
        source: Endpoint(nodeId: 'a'),
        target: Endpoint(nodeId: 'b'),
      ),
      Edge(
        id: 'e2',
        source: Endpoint(nodeId: 'b'),
        target: Endpoint(nodeId: 'c'),
      ),
      Edge(
        id: 'e3',
        source: Endpoint(nodeId: 'a'),
        target: Endpoint(nodeId: 'c'),
        hidden: true,
      ),
      Edge(
        id: 'e4',
        source: Endpoint(nodeId: 'c'),
        target: Endpoint(nodeId: 'a'),
        selectable: false,
      ),
    ],
  );
}

void _publishPane(
  LatticeController controller, [
  Size size = const Size(800, 600),
]) {
  controller.container.read(latticePaneSizeProvider.notifier).set(size);
}

ViewportValue _viewport(LatticeController controller) {
  return controller.container.read(latticeCameraProvider.notifier).viewport;
}

Selection _selection(LatticeController controller) {
  return controller.container.read(latticeSelectionProvider);
}

void main() {
  group('selection verbs', () {
    test('toggle verbs flip membership and ignore unknown ids', () {
      final controller = _seeded();
      addTearDown(controller.dispose);

      expect(controller.isNodeSelected('a'), isFalse);
      controller.toggleNodeSelection('a');
      expect(controller.isNodeSelected('a'), isTrue);
      expect(_selection(controller).nodes, <String>{'a'});
      controller.toggleNodeSelection('a');
      expect(controller.isNodeSelected('a'), isFalse);

      controller.toggleEdgeSelection('e1');
      expect(controller.isEdgeSelected('e1'), isTrue);
      expect(_selection(controller).edges, <String>{'e1'});

      controller.toggleNodeSelection('missing');
      controller.toggleEdgeSelection('missing');
      expect(_selection(controller).nodes, isEmpty);
      expect(_selection(controller).edges, <String>{'e1'});
    });

    test('invertSelection complements visible, selectable elements', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      controller.select(<String>{'a'}, <String>{'e1'});

      controller.invertSelection();

      // h, e3 are hidden; e4 is not selectable.
      expect(_selection(controller).nodes, <String>{'b', 'c'});
      expect(_selection(controller).edges, <String>{'e2'});
    });

    test('selectAllConnections keeps only visible, selectable edges', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      controller.select(<String>{'a'});

      controller.selectAllConnections();

      expect(_selection(controller).nodes, isEmpty);
      expect(_selection(controller).edges, <String>{'e1', 'e2'});
    });

    test('selectByType replaces the selection with matching nodes', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      controller.select(<String>{'c'}, <String>{'e1'});

      controller.selectByType('process');

      expect(_selection(controller).nodes, <String>{'a', 'b'});
      expect(_selection(controller).edges, isEmpty);
    });

    test('selectNodesWhere sees only visible, selectable nodes', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      final Set<String> visited = <String>{};

      controller.selectNodesWhere((Node node) {
        visited.add(node.id);
        return node.id != 'b';
      });

      expect(visited, <String>{'a', 'b', 'c'});
      expect(_selection(controller).nodes, <String>{'a', 'c'});
    });
  });

  group('camera verbs', () {
    test('centerOnNode centers the node and keeps or sets zoom', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      _publishPane(controller);

      // Node a spans (100,100)-(300,200): center (200,150).
      controller.centerOnNode('a');
      expect(_viewport(controller).offset, const Offset(200, 150));
      expect(_viewport(controller).zoom, 1.0);

      // Node b center (450,350); pane center (400,300).
      controller.centerOnNode('b', zoom: 2);
      expect(_viewport(controller).zoom, 2.0);
      expect(_viewport(controller).offset, const Offset(-500, -400));

      final ViewportValue before = _viewport(controller);
      controller.centerOnNode('missing');
      controller.centerOnNode('h');
      expect(_viewport(controller), before);
    });

    test('centerOnSelection includes endpoint nodes of selected edges', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      _publishPane(controller);
      controller.select(<String>{'a'}, <String>{'e2'});

      // Union of a, b, c spans (100,100)-(800,400): center (450,250).
      controller.centerOnSelection();
      expect(_viewport(controller).offset, const Offset(-50, 50));
      expect(_viewport(controller).zoom, 1.0);

      controller.deselectAll();
      final ViewportValue before = _viewport(controller);
      controller.centerOnSelection();
      expect(_viewport(controller), before);
    });

    test('fitSelectedNodes frames the selection with fitView rules', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      _publishPane(controller);
      controller.select(<String>{'a'});

      // Node a is 200x100 in an 800x600 pane: zoom 4 hits the options cap.
      controller.fitSelectedNodes(padding: 0, maxZoom: 5);
      expect(_viewport(controller).zoom, 4.0);
      expect(_viewport(controller).offset, const Offset(-400, -300));

      controller.deselectAll();
      final ViewportValue before = _viewport(controller);
      controller.fitSelectedNodes();
      expect(_viewport(controller), before);
    });

    test('resetViewport restores the identity camera', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      _publishPane(controller);

      controller.centerOnNode('b', zoom: 2);
      controller.resetViewport();

      expect(_viewport(controller), const ViewportValue());
    });

    test('camera verbs no-op while locked', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      _publishPane(controller);
      controller.centerOnNode('a');
      controller.toggleLock();

      final ViewportValue before = _viewport(controller);
      controller.centerOnNode('b', zoom: 2);
      controller.centerOnSelection();
      controller.fitSelectedNodes(padding: 0, maxZoom: 5);
      controller.resetViewport();
      expect(_viewport(controller), before);

      controller.toggleLock();
    });
  });

  group('viewport queries', () {
    test('visibleFlowBounds tracks the camera and is null before layout', () {
      final controller = _seeded();
      addTearDown(controller.dispose);

      expect(controller.visibleFlowBounds, isNull);
      expect(controller.isPointVisible(const Offset(0, 0)), isFalse);

      _publishPane(controller);
      expect(controller.visibleFlowBounds, const Rect.fromLTRB(0, 0, 800, 600));

      controller.container
          .read(latticeCameraProvider.notifier)
          .setViewport(const ViewportValue(offset: Offset(-100, -50), zoom: 2));
      expect(
        controller.visibleFlowBounds,
        const Rect.fromLTRB(50, 25, 450, 325),
      );
    });

    test('isPointVisible and isRectVisible reflect the visible bounds', () {
      final controller = _seeded();
      addTearDown(controller.dispose);
      _publishPane(controller);

      expect(controller.isPointVisible(const Offset(400, 300)), isTrue);
      expect(controller.isPointVisible(const Offset(-1, 300)), isFalse);
      expect(
        controller.isRectVisible(const Rect.fromLTWH(700, 500, 200, 200)),
        isTrue,
      );
      expect(
        controller.isRectVisible(const Rect.fromLTWH(900, 700, 100, 100)),
        isFalse,
      );
    });

    test('nodesInRect returns visible overlapping nodes only', () {
      final controller = _seeded();
      addTearDown(controller.dispose);

      expect(
        controller.nodesInRect(const Rect.fromLTRB(0, 0, 850, 250)),
        <String>{'a', 'c'},
      );
      expect(
        controller.nodesInRect(const Rect.fromLTRB(0, 0, 1000, 400)),
        <String>{'a', 'b', 'c'},
      );
      expect(
        controller.nodesInRect(const Rect.fromLTRB(890, 290, 960, 360)),
        isEmpty,
      );
    });

    test('nodeAt picks the topmost node, breaking zIndex ties by id', () {
      final controller = LatticeController(
        initialNodes: const <Node>[
          Node(
            id: 'o1',
            type: 'default',
            position: Offset(0, 0),
            size: Size(100, 100),
          ),
          Node(
            id: 'o2',
            type: 'default',
            position: Offset(50, 50),
            size: Size(100, 100),
            zIndex: 2,
          ),
          Node(
            id: 'o3',
            type: 'default',
            position: Offset(60, 60),
            size: Size(100, 100),
            zIndex: 2,
          ),
        ],
      );
      addTearDown(controller.dispose);

      expect(controller.nodeAt(const Offset(10, 10)), 'o1');
      expect(controller.nodeAt(const Offset(60, 60)), 'o2');
      expect(controller.nodeAt(const Offset(500, 500)), isNull);
    });

    test('edgesInBounds and edgeAt follow the painted path', () {
      final controller = LatticeController(
        initialNodes: const <Node>[
          Node(
            id: 'l',
            type: 'default',
            position: Offset(0, 0),
            size: Size(100, 50),
          ),
          Node(
            id: 'r',
            type: 'default',
            position: Offset(300, 0),
            size: Size(100, 50),
          ),
        ],
        initialEdges: const <Edge>[
          Edge(
            id: 's1',
            type: 'straight',
            selectable: false,
            source: Endpoint(nodeId: 'l'),
            target: Endpoint(nodeId: 'r'),
          ),
          Edge(
            id: 's2',
            type: 'straight',
            hidden: true,
            zIndex: 9,
            source: Endpoint(nodeId: 'l'),
            target: Endpoint(nodeId: 'r'),
          ),
        ],
      );
      addTearDown(controller.dispose);

      // The straight edge runs along y = 25 (node vertical centers).
      expect(controller.edgeAt(const Offset(200, 25)), 's1');
      expect(controller.edgeAt(const Offset(200, 100)), isNull);
      expect(controller.edgeAt(const Offset(200, 100), tolerance: 100), 's1');
      expect(
        controller.edgesInBounds(const Rect.fromLTRB(180, 10, 220, 40)),
        <String>{'s1'},
      );
      expect(
        controller.edgesInBounds(const Rect.fromLTRB(0, 200, 50, 260)),
        isEmpty,
      );
    });
  });
}
