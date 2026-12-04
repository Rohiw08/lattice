import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(id: id, type: 'default', position: position);
}

/// Node 'a' occupies flow rect (100,100)-(260,144); node 'b' sits at
/// (400,300)-(560,344). Default 800x600 test surface, identity camera.
LatticeController _seededController() {
  return LatticeController(
    initialNodes: [
      _node('a', const Offset(100, 100)),
      _node('b', const Offset(400, 300)),
    ],
  );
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

double _zoomOf(LatticeController controller) {
  return controller.container.read(latticeCameraProvider).getMaxScaleOnAxis();
}

Offset _translationOf(LatticeController controller) {
  final Matrix4 camera = controller.container.read(latticeCameraProvider);
  return Offset(camera.storage[12], camera.storage[13]);
}

/// Two touch pointers spread from [(300,450),(500,450)] to
/// [(200,450),(600,450)]: span doubles, centroid stays at (400,450).
Future<(TestPointer, TestPointer)> _spreadFingers(WidgetTester tester) async {
  final TestPointer first = TestPointer(1, PointerDeviceKind.touch);
  final TestPointer second = TestPointer(2, PointerDeviceKind.touch);
  await tester.sendEventToBinding(first.down(const Offset(300, 450)));
  await tester.sendEventToBinding(second.down(const Offset(500, 450)));
  await tester.sendEventToBinding(first.move(const Offset(200, 450)));
  await tester.sendEventToBinding(second.move(const Offset(600, 450)));
  return (first, second);
}

Future<void> _liftFingers(
  WidgetTester tester,
  TestPointer first,
  TestPointer second,
) async {
  await tester.sendEventToBinding(first.up());
  await tester.sendEventToBinding(second.up());
  // Flush the camera settle timer before teardown.
  await tester.pump(const Duration(milliseconds: 150));
}

void main() {
  group('gesture router + controller verbs', () {
    testWidgets('tap node selects it', (tester) async {
      final controller = _seededController();
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);
      expect(
        controller.container.read(latticeSelectionProvider).isEmpty,
        isTrue,
      );

      await tester.tapAt(const Offset(150, 120));
      await tester.pump();

      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a'}),
      );
    });

    testWidgets('tap empty pane clears with a single emission', (tester) async {
      final controller = _seededController();
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      await tester.tapAt(const Offset(150, 120));
      await tester.pump();
      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a'}),
      );

      var controllerNotes = 0;
      controller.addListener(() => controllerNotes++);
      var selectionEmissions = 0;
      controller.container.listen<Selection>(
        latticeSelectionProvider,
        (_, _) => selectionEmissions++,
      );

      await tester.tapAt(const Offset(700, 500));
      await tester.pump();

      expect(
        controller.container.read(latticeSelectionProvider).isEmpty,
        isTrue,
      );
      expect(selectionEmissions, equals(1));
      expect(controllerNotes, equals(0));

      // No-op when already empty: no further emissions.
      await tester.tapAt(const Offset(700, 500));
      await tester.pump();
      expect(selectionEmissions, equals(1));
      expect(controllerNotes, equals(0));
    });

    testWidgets('drag node 100px right: live then single-notify commit', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      var controllerNotes = 0;
      controller.addListener(() => controllerNotes++);

      final gesture = await tester.startGesture(const Offset(150, 120));
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();

      final drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(drag.livePositions['a'], equals(const Offset(200, 100)));

      await gesture.up();
      await tester.pump();

      expect(controller.container.read(latticeDragProvider).isActive, isFalse);
      expect(
        controller.container.read(latticeDocumentProvider).nodes['a']!.position,
        equals(const Offset(200, 100)),
      );
      expect(controllerNotes, equals(1));
    });

    testWidgets('pointer-up outside pane ends drag (no stuck state)', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final gesture = await tester.startGesture(const Offset(150, 120));
      await gesture.moveBy(const Offset(50, 0));
      await tester.pump();
      expect(controller.container.read(latticeDragProvider).isActive, isTrue);

      await gesture.moveTo(const Offset(-50, -50));
      await gesture.up();
      await tester.pump();

      expect(controller.container.read(latticeDragProvider).isActive, isFalse);
    });

    testWidgets('drag in small moves keeps pre-threshold travel (exact 10px)', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final gesture = await tester.startGesture(const Offset(150, 120));
      for (var i = 0; i < 5; i++) {
        await gesture.moveBy(const Offset(2, 0));
      }
      await tester.pump();

      final drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(drag.livePositions['a'], equals(const Offset(110, 100)));

      await gesture.up();
      await tester.pump();

      expect(
        controller.container.read(latticeDocumentProvider).nodes['a']!.position,
        equals(const Offset(110, 100)),
      );
    });

    testWidgets('shift+tap toggles nodes in place; empty space keeps it', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      await tester.tapAt(const Offset(150, 120));
      await tester.pump();
      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a'}),
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tapAt(const Offset(450, 320));
      await tester.pump();
      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a', 'b'}),
      );

      // Shift+tap empty space preserves the additive selection.
      await tester.tapAt(const Offset(700, 500));
      await tester.pump();
      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a', 'b'}),
      );

      // Shift+tap an already-selected node removes only that node.
      await tester.tapAt(const Offset(450, 320));
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a'}),
      );

      // Plain tap still replaces the selection.
      await tester.tapAt(const Offset(450, 320));
      await tester.pump();
      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'b'}),
      );
    });

    testWidgets('tap edge selects it; shift+tap toggles; hidden edge ignored', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: const <Node>[
          // 'custom' nodes have no explicit/default handles, so the edge
          // falls back to center-right (260,122) -> center-left (400,122):
          // a straight horizontal segment through (330,122).
          Node(id: 'a', type: 'custom', position: Offset(100, 100)),
          Node(id: 'b', type: 'custom', position: Offset(400, 100)),
        ],
        initialEdges: const <Edge>[
          Edge(
            id: 'e1',
            source: Endpoint(nodeId: 'a'),
            target: Endpoint(nodeId: 'b'),
          ),
          // Same path with a higher zIndex: hidden edges never win the hit.
          Edge(
            id: 'hidden',
            hidden: true,
            zIndex: 5,
            source: Endpoint(nodeId: 'a'),
            target: Endpoint(nodeId: 'b'),
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      await tester.tapAt(const Offset(330, 122));
      await tester.pump();
      Selection selection = controller.container.read(latticeSelectionProvider);
      expect(selection.edges, equals(<String>{'e1'}));
      expect(selection.nodes, isEmpty);

      // Shift+tap a node unions into the existing edge selection.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tapAt(const Offset(150, 120));
      await tester.pump();
      selection = controller.container.read(latticeSelectionProvider);
      expect(selection.nodes, equals(<String>{'a'}));
      expect(selection.edges, equals(<String>{'e1'}));

      // Shift+tap the selected edge toggles it back out.
      await tester.tapAt(const Offset(330, 122));
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      selection = controller.container.read(latticeSelectionProvider);
      expect(selection.nodes, equals(<String>{'a'}));
      expect(selection.edges, isEmpty);

      // Plain tap on the edge replaces the selection.
      await tester.tapAt(const Offset(330, 122));
      await tester.pump();
      selection = controller.container.read(latticeSelectionProvider);
      expect(selection.nodes, isEmpty);
      expect(selection.edges, equals(<String>{'e1'}));
    });

    testWidgets('wheel zooms about the cursor, clamps to option bounds', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      double zoom() =>
          controller.container.read(latticeCameraProvider).getMaxScaleOnAxis();

      expect(zoom(), closeTo(1.0, 1e-9));

      const Offset cursor = Offset(400, 300);
      final Offset flowBefore = controller.screenToFlow(cursor);

      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(cursor));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
      await tester.pump();

      expect(zoom(), greaterThan(1.0));
      // The flow point under the cursor must not move while zooming.
      final Offset flowAfter = controller.screenToFlow(cursor);
      expect(flowAfter.dx, closeTo(flowBefore.dx, 1e-6));
      expect(flowAfter.dy, closeTo(flowBefore.dy, 1e-6));

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.pump();
      expect(zoom(), closeTo(1.0, 1e-9));

      for (var i = 0; i < 20; i++) {
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -1000)));
      }
      await tester.pump();
      expect(zoom(), closeTo(controller.options.maxZoom, 1e-9));

      // Flush the camera settle timer before teardown.
      await tester.pump(const Duration(milliseconds: 150));
    });

    testWidgets('wheel zoom no-ops while locked or non-interactive', (
      tester,
    ) async {
      final locked = _seededController();
      addTearDown(locked.dispose);
      await _pumpCanvas(tester, locked);

      double zoomOf(LatticeController controller) =>
          controller.container.read(latticeCameraProvider).getMaxScaleOnAxis();

      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(400, 300)));

      locked.toggleLock();
      await tester.pump();
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
      await tester.pump();
      expect(zoomOf(locked), closeTo(1.0, 1e-9));

      final readOnly = LatticeController(
        initialNodes: [_node('a', const Offset(100, 100))],
        options: const LatticeOptions(interactive: false),
      );
      addTearDown(readOnly.dispose);
      await _pumpCanvas(tester, readOnly);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
      await tester.pump();
      expect(zoomOf(readOnly), closeTo(1.0, 1e-9));

      // Locked/read-only wheel input must not arm the settle timer.
      await tester.pump(const Duration(milliseconds: 150));
    });
  });

  group('two-finger touch gestures', () {
    testWidgets('spread zooms about the centroid', (tester) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final (TestPointer first, TestPointer second) = await _spreadFingers(
        tester,
      );
      await tester.pump();

      expect(_zoomOf(controller), closeTo(2.0, 1e-9));
      expect(_translationOf(controller).dx, closeTo(-400.0, 1e-6));
      expect(_translationOf(controller).dy, closeTo(-450.0, 1e-6));
      // The flow point under the centroid must not move while zooming.
      final Offset focal = controller.screenToFlow(const Offset(400, 450));
      expect(focal.dx, closeTo(400.0, 1e-6));
      expect(focal.dy, closeTo(450.0, 1e-6));

      await _liftFingers(tester, first, second);
    });

    testWidgets('two-finger drag pans by centroid movement, not per-finger '
        'deltas', (tester) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final TestPointer first = TestPointer(1, PointerDeviceKind.touch);
      final TestPointer second = TestPointer(2, PointerDeviceKind.touch);
      await tester.sendEventToBinding(first.down(const Offset(300, 450)));
      await tester.sendEventToBinding(second.down(const Offset(500, 450)));
      await tester.sendEventToBinding(first.move(const Offset(350, 470)));
      await tester.sendEventToBinding(second.move(const Offset(550, 470)));
      await tester.pump();

      // Span is unchanged, so the centroid is the only moving part.
      expect(_zoomOf(controller), closeTo(1.0, 1e-9));
      expect(_translationOf(controller).dx, closeTo(50.0, 1e-6));
      expect(_translationOf(controller).dy, closeTo(20.0, 1e-6));

      await _liftFingers(tester, first, second);
    });

    testWidgets('pinch zoom clamps to minZoom and maxZoom', (tester) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final TestPointer first = TestPointer(1, PointerDeviceKind.touch);
      final TestPointer second = TestPointer(2, PointerDeviceKind.touch);
      await tester.sendEventToBinding(first.down(const Offset(350, 450)));
      await tester.sendEventToBinding(second.down(const Offset(450, 450)));

      await tester.sendEventToBinding(first.move(const Offset(0, 450)));
      await tester.sendEventToBinding(second.move(const Offset(800, 450)));
      await tester.pump();
      expect(_zoomOf(controller), closeTo(controller.options.maxZoom, 1e-9));

      await tester.sendEventToBinding(first.move(const Offset(399, 450)));
      await tester.sendEventToBinding(second.move(const Offset(401, 450)));
      await tester.pump();
      expect(_zoomOf(controller), closeTo(controller.options.minZoom, 1e-9));

      await _liftFingers(tester, first, second);
    });

    testWidgets('pinchToZoom:false keeps two-finger pan without zoom', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
        options: const LatticeOptions(pinchToZoom: false),
      );
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final (TestPointer first, TestPointer second) = await _spreadFingers(
        tester,
      );
      await tester.pump();

      expect(_zoomOf(controller), closeTo(1.0, 1e-9));

      await _liftFingers(tester, first, second);
    });

    testWidgets('locked session ignores pinch', (tester) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      controller.toggleLock();
      await tester.pump();

      final (TestPointer first, TestPointer second) = await _spreadFingers(
        tester,
      );
      await tester.pump();

      expect(_zoomOf(controller), closeTo(1.0, 1e-9));
      expect(_translationOf(controller), equals(Offset.zero));

      await _liftFingers(tester, first, second);
    });

    testWidgets('a NoPan region suppresses pinch', (tester) async {
      final controller = LatticeController(
        initialNodes: const <Node>[
          Node(
            id: 'blocked',
            type: 'custom',
            position: Offset(100, 100),
            size: Size(200, 100),
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: LatticeCanvas(
            controller: controller,
            nodeBuilders: <String, NodeBuilder>{
              'custom': (context, node, selected) => Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 100,
                  height: 50,
                  child: NoPan(child: SizedBox.expand()),
                ),
              ),
            },
          ),
        ),
      );
      await tester.pump();

      final TestPointer first = TestPointer(1, PointerDeviceKind.touch);
      final TestPointer second = TestPointer(2, PointerDeviceKind.touch);
      await tester.sendEventToBinding(first.down(const Offset(130, 120)));
      await tester.sendEventToBinding(second.down(const Offset(180, 145)));
      await tester.sendEventToBinding(first.move(const Offset(110, 110)));
      await tester.sendEventToBinding(second.move(const Offset(195, 150)));
      await tester.pump();

      expect(_zoomOf(controller), closeTo(1.0, 1e-9));
      expect(_translationOf(controller), equals(Offset.zero));

      await _liftFingers(tester, first, second);
    });
  });

  group('controller drag/marquee verbs (no widgets)', () {
    test('beginNodeDrag selects an unselected node first', () {
      final controller = _seededController();
      addTearDown(controller.dispose);

      controller.beginNodeDrag('b');

      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'b'}),
      );
      final drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(drag.livePositions['b'], equals(const Offset(400, 300)));
    });

    test('updateNodeDrag scales screen delta by zoom', () {
      final controller = _seededController();
      addTearDown(controller.dispose);

      controller.container.read(latticeCameraProvider.notifier).zoomBy(2.0);
      controller.beginNodeDrag('a');
      controller.updateNodeDrag(const Offset(20, 0));

      expect(
        controller.container.read(latticeDragProvider).livePositions['a'],
        equals(const Offset(110, 100)),
      );
    });

    test('endNodeDrag with no move skips the commit (silent)', () {
      final controller = _seededController();
      addTearDown(controller.dispose);

      var notes = 0;
      controller.addListener(() => notes++);

      controller.beginNodeDrag('a');
      controller.endNodeDrag();

      expect(notes, equals(0));
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);
      expect(
        controller.container.read(latticeDocumentProvider).nodes['a']!.position,
        equals(const Offset(100, 100)),
      );
    });

    test('multi-selection drag moves top-level ids; nested child excluded', () {
      final controller = LatticeController(
        initialNodes: [
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
          const Node(
            id: 'child',
            type: 'default',
            position: Offset(10, 10),
            parentId: 'a',
            size: Size(80, 40),
          ),
        ],
      );
      addTearDown(controller.dispose);
      controller.select(<String>{'a', 'b', 'child'});

      var notes = 0;
      controller.addListener(() => notes++);

      controller.beginNodeDrag('a');
      expect(
        controller.container.read(latticeDragProvider).ids,
        equals(<String>{'a', 'b'}),
      );

      controller.updateNodeDrag(const Offset(20, 10));
      controller.endNodeDrag();

      expect(
        controller.document.nodes['a']!.position,
        equals(const Offset(120, 110)),
      );
      expect(
        controller.document.nodes['b']!.position,
        equals(const Offset(420, 310)),
      );
      // The child's own offset is unchanged: its absolute rect follows
      // the dragged parent.
      expect(
        controller.document.nodes['child']!.position,
        equals(const Offset(10, 10)),
      );
      expect(notes, equals(1));
      expect(controller.canUndo, isTrue);
    });

    test('marquee selects overlapping nodes; append unions', () {
      final controller = _seededController();
      addTearDown(controller.dispose);

      controller.beginMarquee(const Offset(0, 0));
      controller.updateMarquee(const Offset(300, 200));
      controller.endMarquee();

      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a'}),
      );
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);

      // Append unions with the existing selection.
      controller.container
          .read(latticeSelectionProvider.notifier)
          .setSelection(const Selection(nodes: {'b'}));
      controller.beginMarquee(const Offset(0, 0));
      controller.updateMarquee(const Offset(300, 200));
      controller.endMarquee(append: true);

      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a', 'b'}),
      );
    });
  });
}
