import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

const Endpoint _aOut = Endpoint(nodeId: 'a', handleId: 'out');

Node _lockedNode(String id) => Node(
  id: id,
  type: 'custom',
  position: const Offset(100, 100),
  resizable: true,
  locked: true,
  handles: const <String, Handle>{
    'out': Handle(id: 'out', type: HandleType.source, position: Offset(77, 38)),
  },
);

Node _freeNode(String id) => Node(
  id: id,
  type: 'custom',
  position: const Offset(100, 100),
  resizable: true,
  handles: const <String, Handle>{
    'out': Handle(id: 'out', type: HandleType.source, position: Offset(77, 38)),
  },
);

void main() {
  group('Node.locked', () {
    test('round-trips through JSON', () {
      final locked = _lockedNode('a');
      final decoded = Node.fromJson(locked.toJson());

      expect(decoded, equals(locked));
      expect(decoded.locked, isTrue);
      expect(locked.toJson()['locked'], isTrue);
      expect(_freeNode('a').toJson()['locked'], isNull);
    });

    test('copyWith sets and clears the flag', () {
      final locked = _freeNode('a').copyWith(locked: true);
      expect(locked.locked, isTrue);
      expect(locked.copyWith(locked: null).locked, isNull);
    });

    test('locked nodes cannot start drags, free nodes can', () {
      final controller = LatticeController(
        initialNodes: <Node>[_lockedNode('a'), _freeNode('b')],
      );
      addTearDown(controller.dispose);

      controller.beginNodeDrag('a');
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);

      controller.beginNodeDrag('b');
      expect(controller.container.read(latticeDragProvider).isActive, isTrue);
    });

    test('locked nodes stay selectable', () {
      final controller = LatticeController(
        initialNodes: <Node>[_lockedNode('a')],
      );
      addTearDown(controller.dispose);

      controller.select(<String>{'a'});
      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        contains('a'),
      );
    });

    test('locked nodes cannot start connections', () {
      final controller = LatticeController(
        initialNodes: <Node>[_lockedNode('a'), _freeNode('b')],
      );
      addTearDown(controller.dispose);

      controller.beginConnect(_aOut);
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);

      controller.beginConnect(const Endpoint(nodeId: 'b', handleId: 'out'));
      expect(controller.container.read(latticeDragProvider).isActive, isTrue);
    });

    test('locked handles are not connect targets', () {
      final controller = LatticeController(
        initialNodes: <Node>[_lockedNode('a'), _freeNode('b')],
      );
      addTearDown(controller.dispose);

      // Both nodes overlap at (100,100) with identical handles; the
      // global probe must skip locked 'a' and resolve to free 'b'.
      expect(
        controller.handleAtScreen(const Offset(180, 141)),
        equals(const Endpoint(nodeId: 'b', handleId: 'out')),
      );
      expect(
        controller.handleAtScreenForNode('a', const Offset(180, 141)),
        isNull,
      );
      expect(
        controller.handleAtScreenForNode('b', const Offset(180, 141)),
        equals(const Endpoint(nodeId: 'b', handleId: 'out')),
      );
    });

    test('locked nodes cannot start resizes', () {
      final controller = LatticeController(
        initialNodes: <Node>[_lockedNode('a'), _freeNode('b')],
      );
      addTearDown(controller.dispose);

      controller.beginResize('a', ResizeHandle.topLeft);
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);

      controller.beginResize('b', ResizeHandle.topLeft);
      expect(controller.container.read(latticeDragProvider).isActive, isTrue);
    });

    test('locked nodes survive deleteElements', () {
      final controller = LatticeController(
        initialNodes: <Node>[_lockedNode('a'), _freeNode('b')],
      );
      addTearDown(controller.dispose);

      final DeletedElements deleted = controller.deleteElements(
        nodeIds: <String>{'a', 'b'},
      );

      expect(controller.document.nodes.keys, <String>['a']);
      expect(deleted.nodes.map((Node node) => node.id), equals(<String>['b']));
    });
  });
}
