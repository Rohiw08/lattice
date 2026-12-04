import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, {bool? hidden}) =>
    Node(id: id, type: 'default', position: Offset.zero, hidden: hidden);

Edge _edge(String id, String from, String to) => Edge(
  id: id,
  source: Endpoint(nodeId: from),
  target: Endpoint(nodeId: to),
);

void main() {
  group('orphanNodes', () {
    test('reports nodes with no incident edges, visibility-independent', () {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a'),
          _node('b'),
          _node('c'),
          _node('d', hidden: true),
          _node('e', hidden: true),
          _node('f'),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b'), _edge('e2', 'e', 'c')],
      );
      addTearDown(controller.dispose);

      expect(controller.orphanNodes, <String>{'d', 'f'});
    });

    test('empty document has no orphans', () {
      final controller = LatticeController();
      addTearDown(controller.dispose);

      expect(controller.orphanNodes, isEmpty);
    });
  });

  group('deleteAllConnectionsForNode', () {
    test('removes incident edges as one undoable step', () {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a'), _node('b'), _node('c')],
        initialEdges: <Edge>[
          _edge('e1', 'a', 'b'),
          _edge('e2', 'c', 'a'),
          _edge('e3', 'b', 'c'),
        ],
      );
      addTearDown(controller.dispose);
      final List<List<Edge>> removedBatches = <List<Edge>>[];
      controller.attachCallbacks(
        LatticeCallbacks(onEdgesRemoved: removedBatches.add),
      );

      final int count = controller.deleteAllConnectionsForNode('a');

      expect(count, equals(2));
      expect(controller.document.edges.keys, <String>{'e3'});
      expect(removedBatches, hasLength(1));
      expect(removedBatches.single.map((Edge e) => e.id).toSet(), <String>{
        'e1',
        'e2',
      });
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.document.edges.keys.toSet(), <String>{
        'e1',
        'e2',
        'e3',
      });
      expect(controller.canUndo, isFalse);
    });

    test('unknown node or edge-free node is a silent no-op', () {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a'), _node('b')],
        initialEdges: <Edge>[_edge('e1', 'a', 'b')],
      );
      addTearDown(controller.dispose);
      var notes = 0;
      controller.addListener(() => notes++);

      expect(controller.deleteAllConnectionsForNode('missing'), isZero);
      expect(controller.deleteAllConnectionsForNode('a'), equals(1));
      final int afterFirst = notes;
      expect(controller.deleteAllConnectionsForNode('b'), isZero);
      expect(notes, equals(afterFirst));
      expect(controller.document.edges, isEmpty);
    });
  });

  group('cycles', () {
    test('acyclic graph reports no cycles', () {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a'), _node('b'), _node('c')],
        initialEdges: <Edge>[_edge('e1', 'a', 'b'), _edge('e2', 'b', 'c')],
      );
      addTearDown(controller.dispose);

      expect(controller.hasCycles, isFalse);
      expect(controller.findCycles(), isEmpty);
    });

    test('finds a three-node cycle', () {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a'), _node('b'), _node('c')],
        initialEdges: <Edge>[
          _edge('e1', 'a', 'b'),
          _edge('e2', 'b', 'c'),
          _edge('e3', 'c', 'a'),
        ],
      );
      addTearDown(controller.dispose);

      expect(controller.hasCycles, isTrue);
      final List<Set<String>> cycles = controller.findCycles();
      expect(cycles, hasLength(1));
      expect(cycles.single, <String>{'a', 'b', 'c'});
    });

    test('finds independent cycles including a self-loop', () {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a'),
          _node('b'),
          _node('c'),
          _node('d'),
          _node('e'),
          _node('f'),
          _node('g'),
        ],
        initialEdges: <Edge>[
          _edge('e1', 'a', 'b'),
          _edge('e2', 'b', 'a'),
          _edge('e3', 'c', 'd'),
          _edge('e4', 'd', 'e'),
          _edge('e5', 'e', 'c'),
          _edge('e6', 'f', 'f'),
          _edge('e7', 'd', 'g'), // acyclic tail into a cycle
          _edge('e8', 'g', 'a'),
        ],
      );
      addTearDown(controller.dispose);

      final List<Set<String>> cycles = controller.findCycles();
      expect(cycles, <Set<String>>[
        <String>{'a', 'b'},
        <String>{'c', 'd', 'e'},
        <String>{'f'},
      ]);
    });

    test('hidden nodes still participate in cycle detection', () {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a'), _node('b', hidden: true)],
        initialEdges: <Edge>[_edge('e1', 'a', 'b'), _edge('e2', 'b', 'a')],
      );
      addTearDown(controller.dispose);

      expect(controller.findCycles(), <Set<String>>[
        <String>{'a', 'b'},
      ]);
    });
  });
}
