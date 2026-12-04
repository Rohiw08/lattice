import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

const _nodeSize = Size(160, 44);

// Node 'a' at (100,100): source handle 'out' centered at node-local
// (80,41) => flow/screen (180,141). Node 'b' at (400,300): target
// handle 'in' centered at node-local (80,0) => flow/screen (480,300).
// Identity camera on the default 800x600 test surface, so flow == screen.
const _sourceHandleScreen = Offset(180, 141);
const _targetHandleScreen = Offset(480, 300);

List<Node> _connectNodes() {
  return const <Node>[
    Node(
      id: 'a',
      type: 'custom',
      position: Offset(100, 100),
      size: _nodeSize,
      handles: <String, Handle>{
        'out': Handle(
          id: 'out',
          type: HandleType.source,
          position: Offset(77, 38),
        ),
      },
    ),
    Node(
      id: 'b',
      type: 'custom',
      position: Offset(400, 300),
      size: _nodeSize,
      handles: <String, Handle>{
        'in': Handle(
          id: 'in',
          type: HandleType.target,
          position: Offset(77, -3),
        ),
      },
    ),
  ];
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller,
) async {
  await tester.pumpWidget(
    MaterialApp(home: LatticeCanvas(controller: controller)),
  );
  // Flush post-frame callbacks (pane-size publish + forced cull refresh).
  await tester.pump();
}

void main() {
  group('connect flow', () {
    testWidgets(
      'press-drag-release from source handle to target handle creates edge',
      (tester) async {
        final controller = LatticeController(initialNodes: _connectNodes());
        addTearDown(controller.dispose);

        await _pumpCanvas(tester, controller);

        // Handles mount even with the default node builder.
        expect(find.byType(LatticeHandleWidget), findsNWidgets(2));

        final gesture = await tester.startGesture(_sourceHandleScreen);
        await gesture.moveTo(_targetHandleScreen);
        await tester.pump();

        final drag = controller.container.read(latticeDragProvider);
        expect(drag.isActive, isTrue);
        expect(drag.from, equals(const Endpoint(nodeId: 'a', handleId: 'out')));

        await gesture.up();
        await tester.pump();

        expect(
          controller.container.read(latticeDragProvider).isActive,
          isFalse,
        );
        final edges = controller.document.edges;
        expect(edges, hasLength(1));
        final edge = edges.values.single;
        expect(edge.id.startsWith('edge_'), isTrue);
        expect(
          edge.source,
          equals(const Endpoint(nodeId: 'a', handleId: 'out')),
        );
        expect(
          edge.target,
          equals(const Endpoint(nodeId: 'b', handleId: 'in')),
        );
        // Exactly one history entry for the valid connect.
        expect(controller.canUndo, isTrue);
      },
    );

    testWidgets('dropping on empty pane creates nothing, no history', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _connectNodes());
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);
      expect(controller.canUndo, isFalse);

      final gesture = await tester.startGesture(_sourceHandleScreen);
      await gesture.moveTo(const Offset(700, 500));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(controller.document.edges, isEmpty);
      expect(controller.canUndo, isFalse);
    });

    testWidgets('bottom source handle is hittable outside the node body', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: [
          // Default 160x44 node: source handle center sits on the bottom
          // edge at (180,144), so (180,146) is 2px outside the body.
          const Node(id: 'a', type: 'default', position: Offset(100, 100)),
          const Node(id: 'b', type: 'default', position: Offset(400, 300)),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      expect(
        controller.handleAtScreen(const Offset(180, 146)),
        equals(const Endpoint(nodeId: 'a', handleId: 'source')),
      );

      final gesture = await tester.startGesture(const Offset(180, 146));
      await gesture.moveTo(const Offset(480, 300));
      await tester.pump();

      final drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(
        drag.from,
        equals(const Endpoint(nodeId: 'a', handleId: 'source')),
      );

      await gesture.up();
      await tester.pump();

      final edges = controller.document.edges.values.toList();
      expect(edges, hasLength(1));
      expect(
        edges.single.source,
        equals(const Endpoint(nodeId: 'a', handleId: 'source')),
      );
      expect(
        edges.single.target,
        equals(const Endpoint(nodeId: 'b', handleId: 'target')),
      );
    });

    testWidgets('connectable:false hides handles and blocks connects', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: [
          const Node(
            id: 'a',
            type: 'default',
            position: Offset(100, 100),
            connectable: false,
          ),
          const Node(id: 'b', type: 'default', position: Offset(400, 300)),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      // Only b's synthesized source+target handles mount.
      expect(find.byType(LatticeHandleWidget), findsNWidgets(2));
      expect(controller.handleAtScreen(const Offset(180, 146)), isNull);

      final gesture = await tester.startGesture(const Offset(180, 146));
      await gesture.moveTo(const Offset(200, 500));
      await tester.pump();

      final drag = controller.container.read(latticeDragProvider);
      expect(drag.from, isNull);

      await gesture.up();
      await tester.pump();

      expect(controller.document.edges, isEmpty);
      expect(
        controller.container.read(latticeSelectionProvider).isEmpty,
        isTrue,
      );
    });

    testWidgets('connect moves emit zero document notifications', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _connectNodes());
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      var notes = 0;
      controller.addListener(() => notes++);

      final gesture = await tester.startGesture(_sourceHandleScreen);
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(const Offset(5, 5));
      }
      await tester.pump();

      expect(notes, equals(0));
      expect(controller.container.read(latticeDragProvider).isActive, isTrue);

      // (280,241) lands on the empty pane: silent cancel, still no notify.
      await gesture.up();
      await tester.pump();

      expect(controller.document.edges, isEmpty);
      expect(notes, equals(0));
    });
  });
}
