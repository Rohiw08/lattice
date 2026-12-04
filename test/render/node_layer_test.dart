import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(id: id, type: 'default', position: position);
}

List<Node> _gridNodes(int count, {int columns = 25, double gap = 300.0}) {
  return <Node>[
    for (int i = 0; i < count; i++)
      Node(
        id: 'n$i',
        type: 'default',
        position: Offset((i % columns) * gap, (i ~/ columns) * gap),
      ),
  ];
}

int _mountedCount(WidgetTester tester, int count) {
  var mounted = 0;
  for (int i = 0; i < count; i++) {
    if (find.byKey(ValueKey('n$i')).evaluate().isNotEmpty) mounted++;
  }
  return mounted;
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller, {
  Map<String, NodeBuilder> nodeBuilders = const {},
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(controller: controller, nodeBuilders: nodeBuilders),
    ),
  );
  await tester.pump();
}

void main() {
  group('LatticeNodeLayer culling', () {
    testWidgets('pane shows only the visible subset of 500 nodes', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _gridNodes(500));
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final mounted = _mountedCount(tester, 500);
      expect(mounted, greaterThan(0));
      expect(mounted, lessThan(500));
    });

    testWidgets('off-screen selected node stays mounted', (tester) async {
      final controller = LatticeController(initialNodes: _gridNodes(500));
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);
      expect(find.byKey(const ValueKey('n499')), findsNothing);

      controller.container
          .read(latticeSelectionProvider.notifier)
          .setSelection(const Selection(nodes: {'n499'}));
      await tester.pump();

      expect(find.byKey(const ValueKey('n499')), findsOneWidget);
    });

    testWidgets('removing a node leaves no stale shell', (tester) async {
      final nodes = _gridNodes(500);
      final controller = LatticeController(initialNodes: nodes);
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);
      expect(find.byKey(const ValueKey('n0')), findsOneWidget);

      controller.setNodes(nodes.where((node) => node.id != 'n0'));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const ValueKey('n0')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('first frame already culled, never the full 500', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _gridNodes(500));
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(home: LatticeCanvas(controller: controller)),
      );

      // Post-frame forced refresh runs inside pumpWidget: the provider
      // state is already culled before the next frame paints it.
      expect(
        controller.container.read(latticeCullProvider).length,
        lessThan(500),
      );

      await tester.pump();
      final mounted = _mountedCount(tester, 500);
      expect(mounted, greaterThan(0));
      expect(mounted, lessThan(500));
    });

    testWidgets('camera pans do not rebuild the node layer (2500 nodes)', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: _gridNodes(2500, columns: 50),
      );
      addTearDown(controller.dispose);

      var builds = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: LatticeCanvas(
            controller: controller,
            nodeBuilders: <String, NodeBuilder>{
              'default': (context, node, selected) {
                builds++;
                return const SizedBox();
              },
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(builds, greaterThan(0));

      final camera = controller.container.read(latticeCameraProvider.notifier);

      camera.panBy(const Offset(50, 0));
      await tester.pump();
      final buildsAfterPan1 = builds;
      final cullAfterPan1 = Set<String>.of(
        controller.container.read(latticeCullProvider),
      );
      expect(cullAfterPan1, isNotEmpty);
      expect(cullAfterPan1.length, lessThan(2500));

      for (var i = 1; i < 20; i++) {
        camera.panBy(const Offset(50, 0));
        await tester.pump();
      }

      expect(builds, equals(buildsAfterPan1));
      expect(
        controller.container.read(latticeCullProvider),
        equals(cullAfterPan1),
      );

      // Flush the camera settle timer so no fake-async timer is pending
      // at teardown. Assertions above already pinned the pan-flat behavior.
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
    });
  });

  group('LatticeNodeLayer shells', () {
    testWidgets('unrelated document/selection changes rebuild one body', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: [
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
      );
      addTearDown(controller.dispose);

      final builds = <String, int>{};
      await _pumpCanvas(
        tester,
        controller,
        nodeBuilders: <String, NodeBuilder>{
          'default': (context, node, selected) {
            builds[node.id] = (builds[node.id] ?? 0) + 1;
            return const SizedBox();
          },
        },
      );
      await tester.pump();

      final int aBefore = builds['a']!;
      final int bBefore = builds['b']!;

      // Moving b must not rebuild a's body.
      controller.moveNodes(<String, Offset>{'b': const Offset(420, 320)});
      await tester.pump();
      expect(builds['a'], equals(aBefore));
      expect(builds['b'], greaterThan(bBefore));

      // Selection is session-only: selecting a rebuilds only a's shell.
      final int bAfterMove = builds['b']!;
      controller.select(<String>{'a'});
      await tester.pump();
      expect(builds['a'], greaterThan(aBefore));
      expect(builds['b'], equals(bAfterMove));
      expect(tester.takeException(), isNull);
    });

    testWidgets('connectable:false node mounts no handles', (tester) async {
      final controller = LatticeController(
        initialNodes: [
          const Node(
            id: 'off',
            type: 'default',
            position: Offset(100, 100),
            connectable: false,
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      expect(find.byKey(const ValueKey<String>('off')), findsOneWidget);
      expect(find.byType(LatticeHandleWidget), findsNothing);
    });

    testWidgets('hidden node never mounts, even when selected', (tester) async {
      final controller = LatticeController(
        initialNodes: [
          _node('shown', const Offset(100, 100)),
          const Node(
            id: 'hidden',
            type: 'default',
            position: Offset(400, 300),
            hidden: true,
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);
      expect(find.byKey(const ValueKey<String>('shown')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('hidden')), findsNothing);

      controller.select(<String>{'hidden'});
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('hidden')), findsNothing);
    });

    testWidgets('node body fills the resolved node size', (tester) async {
      final controller = LatticeController(
        initialNodes: [
          const Node(
            id: 'sized',
            type: 'custom',
            position: Offset(100, 100),
            size: Size(200, 80),
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        nodeBuilders: <String, NodeBuilder>{
          'custom': (context, node, selected) =>
              SizedBox.expand(key: ValueKey<String>('body-${node.id}')),
        },
      );

      expect(
        tester.getSize(find.byKey(const ValueKey<String>('body-sized'))),
        equals(const Size(200, 80)),
      );
    });
  });

  group('NodeDragHandle registration', () {
    testWidgets('markers register node-local rects for nested nodes', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          const Node(
            id: 'parent',
            type: 'default',
            position: Offset(100, 100),
            size: Size(300, 300),
          ),
          const Node(
            id: 'child',
            type: 'custom',
            position: Offset(20, 30),
            parentId: 'parent',
            size: Size(160, 44),
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        nodeBuilders: <String, NodeBuilder>{
          'custom': (BuildContext context, Node node, bool selected) {
            return Align(
              alignment: Alignment.topLeft,
              child: NodeDragHandle(
                child: SizedBox(
                  width: 40,
                  height: 20,
                  key: ValueKey<String>('handle-${node.id}'),
                ),
              ),
            );
          },
        },
      );
      await tester.pump();

      // The marker paints at the child's absolute top-left plus (0,0),
      // but the registered rect is relative to the node's own shell.
      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('handle-child'))),
        equals(const Offset(120, 130)),
      );
      expect(
        controller.container.read(latticeDragHandlesProvider)['child'],
        equals(<Rect>{const Rect.fromLTWH(0, 0, 40, 20)}),
      );
    });
  });

  group('focusable nodes', () {
    testWidgets('focusable nodes join tab order and paint a ring', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(0, 120)).copyWith(focusable: false),
        ],
      );
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('lattice-focus-ring-a')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('lattice-focus-ring-b')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('focusable false never receives focus', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('b', Offset.zero).copyWith(focusable: false),
        ],
      );
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('lattice-focus-ring-b')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('autoSize measurement', () {
    testWidgets('shell measures the body and writes the size back', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          const Node(
            id: 'm',
            type: 'custom',
            position: Offset(100, 100),
            autoSize: true,
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        nodeBuilders: <String, NodeBuilder>{
          'custom': (context, node, selected) => const SizedBox(
            key: ValueKey<String>('body-m'),
            width: 120,
            height: 60,
          ),
        },
      );
      await tester.pump();

      expect(controller.document.nodes['m']!.size, equals(const Size(120, 60)));
      expect(
        tester.getSize(find.byKey(const ValueKey<String>('body-m'))),
        equals(const Size(120, 60)),
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey<String>('body-m'))),
        equals(const Offset(100, 100)),
      );
      expect(controller.canUndo, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('autoSize node with children keeps its explicit size', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          const Node(
            id: 'parent',
            type: 'custom',
            position: Offset(100, 100),
            size: Size(300, 300),
            autoSize: true,
          ),
          const Node(
            id: 'child',
            type: 'default',
            position: Offset(10, 10),
            parentId: 'parent',
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        nodeBuilders: <String, NodeBuilder>{
          'custom': (context, node, selected) => const SizedBox(
            key: ValueKey<String>('body-parent'),
            width: 120,
            height: 60,
          ),
        },
      );
      await tester.pump();

      expect(
        controller.document.nodes['parent']!.size,
        equals(const Size(300, 300)),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey<String>('body-parent'))),
        equals(const Size(300, 300)),
      );
    });
  });
}
