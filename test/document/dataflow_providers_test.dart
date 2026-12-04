import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position, {Object? data}) {
  return Node(id: id, type: 'custom', position: position, data: data);
}

void main() {
  group('dataflow providers', () {
    test('connections provider reflects an added edge', () {
      final controller = LatticeController(
        initialNodes: [
          _node('a', Offset.zero),
          _node('b', const Offset(300, 300)),
        ],
      );
      addTearDown(controller.dispose);

      var target = controller.container.read(
        latticeNodeConnectionsProvider('b'),
      );
      expect(target.incoming, isEmpty);
      expect(target.outgoing, isEmpty);

      controller.addEdge(
        const Edge(
          id: 'e1',
          source: Endpoint(nodeId: 'a'),
          target: Endpoint(nodeId: 'b'),
        ),
      );

      target = controller.container.read(latticeNodeConnectionsProvider('b'));
      expect(target.incoming, equals(<String>{'e1'}));
      expect(target.outgoing, isEmpty);

      final source = controller.container.read(
        latticeNodeConnectionsProvider('a'),
      );
      expect(source.outgoing, equals(<String>{'e1'}));
      expect(source.incoming, isEmpty);
    });

    test('node data provider tracks updateNodeData', () {
      final controller = LatticeController(
        initialNodes: [_node('a', Offset.zero, data: 'old')],
      );
      addTearDown(controller.dispose);

      expect(
        controller.container.read(latticeNodeDataProvider('a')),
        equals('old'),
      );
      expect(
        controller.container.read(latticeNodeDataProvider('missing')),
        isNull,
      );

      controller.updateNodeData('a', 'new');
      expect(
        controller.container.read(latticeNodeDataProvider('a')),
        equals('new'),
      );
    });
  });

  group('updateNodeData', () {
    test('replaces data with one history entry; undo restores', () {
      final controller = LatticeController(
        initialNodes: [_node('a', Offset.zero, data: 'old')],
      );
      addTearDown(controller.dispose);

      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.updateNodeData('a', 'new');
      expect(controller.document.nodes['a']!.data, equals('new'));
      expect(notifications, equals(1));

      controller.undo();
      expect(controller.document.nodes['a']!.data, equals('old'));
    });

    test('unknown id is a silent no-op', () {
      final controller = LatticeController(
        initialNodes: [_node('a', Offset.zero, data: 'old')],
      );
      addTearDown(controller.dispose);

      var notifications = 0;
      controller.addListener(() => notifications++);
      expect(controller.canUndo, isFalse);

      controller.updateNodeData('missing', 'new');
      expect(controller.document.nodes['a']!.data, equals('old'));
      expect(notifications, equals(0));
      expect(controller.canUndo, isFalse);
    });
  });
}
