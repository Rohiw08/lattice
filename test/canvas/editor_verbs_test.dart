import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id) => Node(id: id, type: 'default', position: Offset.zero);

LatticeController _abc() {
  return LatticeController(
    initialNodes: <Node>[_node('a'), _node('b'), _node('c')],
  );
}

List<String> _order(LatticeController controller) {
  final List<Node> nodes = controller.document.nodes.values.toList()
    ..sort((Node x, Node y) {
      final int z = x.zIndex.compareTo(y.zIndex);
      return z != 0 ? z : x.id.compareTo(y.id);
    });
  return <String>[for (final Node node in nodes) node.id];
}

void main() {
  group('setNodesHidden', () {
    test('hides nodes as one undoable step', () {
      final controller = _abc();
      addTearDown(controller.dispose);
      var notes = 0;
      controller.addListener(() => notes++);

      controller.setNodesHidden(<String>{'a', 'b'}, hidden: true);

      expect(controller.document.nodes['a']!.hidden, isTrue);
      expect(controller.document.nodes['b']!.hidden, isTrue);
      expect(controller.document.nodes['c']!.hidden, isNull);
      expect(notes, equals(1));
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.document.nodes['a']!.hidden, isNull);
      expect(controller.document.nodes['b']!.hidden, isNull);
      expect(controller.canUndo, isFalse);
    });

    test('shows hidden nodes again', () {
      final controller = LatticeController(
        initialNodes: <Node>[
          Node(
            id: 'a',
            type: 'default',
            position: const Offset(0, 0),
            hidden: true,
          ),
        ],
      );
      addTearDown(controller.dispose);

      controller.setNodesHidden(<String>{'a'}, hidden: false);

      expect(controller.document.nodes['a']!.hidden, isFalse);
      expect(controller.canUndo, isTrue);
    });

    test('already-matching, unknown, and empty ids are silent no-ops', () {
      final controller = _abc();
      addTearDown(controller.dispose);
      controller.setNodesHidden(<String>{'a'}, hidden: true);
      var notes = 0;
      controller.addListener(() => notes++);

      controller.setNodesHidden(<String>{'a'}, hidden: true);
      controller.setNodesHidden(<String>{'missing'}, hidden: true);
      controller.setNodesHidden(<String>{}, hidden: true);

      expect(notes, isZero);
      expect(controller.canUndo, isTrue); // only the first call's entry
    });
  });

  group('z-order verbs', () {
    test('bringNodesToFront raises ids above everyone', () {
      final controller = _abc();
      addTearDown(controller.dispose);
      var notes = 0;
      controller.addListener(() => notes++);

      controller.bringNodesToFront(<String>{'a'});

      expect(_order(controller), <String>['b', 'c', 'a']);
      expect(controller.document.nodes['a']!.zIndex, equals(2));
      expect(controller.document.nodes['b']!.zIndex, equals(0));
      expect(controller.document.nodes['c']!.zIndex, equals(1));
      expect(notes, equals(1));
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(_order(controller), <String>['a', 'b', 'c']);
      expect(controller.document.nodes['a']!.zIndex, isZero);
    });

    test('sendNodesToBack lowers ids below everyone', () {
      final controller = _abc();
      addTearDown(controller.dispose);

      controller.sendNodesToBack(<String>{'c'});

      expect(_order(controller), <String>['c', 'a', 'b']);
    });

    test('bringNodesForward steps one slot; groups move as a block', () {
      final controller = _abc();
      addTearDown(controller.dispose);

      controller.bringNodesForward(<String>{'a'});
      expect(_order(controller), <String>['b', 'a', 'c']);

      // Reset, then move a block of two up past the node above it.
      controller.undo();
      controller.bringNodesForward(<String>{'a', 'b'});
      expect(_order(controller), <String>['c', 'a', 'b']);
    });

    test('sendNodesBackward steps one slot; groups move as a block', () {
      final controller = _abc();
      addTearDown(controller.dispose);

      controller.sendNodesBackward(<String>{'c'});
      expect(_order(controller), <String>['a', 'c', 'b']);

      controller.undo();
      controller.sendNodesBackward(<String>{'b', 'c'});
      expect(_order(controller), <String>['b', 'c', 'a']);
    });

    test('already-at-edge and empty sets are silent no-ops', () {
      final controller = _abc();
      addTearDown(controller.dispose);
      var notes = 0;
      controller.addListener(() => notes++);

      controller.bringNodesForward(<String>{'c'});
      controller.sendNodesBackward(<String>{'a'});
      controller.bringNodesToFront(<String>{});
      controller.bringNodesForward(<String>{'missing'});

      expect(notes, isZero);
      expect(controller.canUndo, isFalse);
    });

    test('moved ids keep their relative order', () {
      final controller = _abc();
      addTearDown(controller.dispose);

      controller.bringNodesToFront(<String>{'a', 'c'});
      expect(_order(controller), <String>['b', 'a', 'c']);
    });
  });
}
