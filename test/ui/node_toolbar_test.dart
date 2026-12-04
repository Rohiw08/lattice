import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(id: id, type: 'default', position: position);
}

Future<void> _pump(
  WidgetTester tester,
  LatticeController controller,
  List<Widget> overlays,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(controller: controller, overlays: overlays),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _flushCameraSettle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump();
}

void main() {
  group('NodeToolbar', () {
    testWidgets('hidden without selection; top-center anchor when selected', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const NodeToolbar(child: Text('tb')),
      ]);
      expect(find.text('tb'), findsNothing);

      controller.select(const <String>{'a'}, const <String>{});
      await tester.pump();

      expect(find.text('tb'), findsOneWidget);
      // Node 'a' spans (100,100)-(260,144); top + center align puts the
      // toolbar bottom 10px above the node top, centered on its width.
      final Rect rect = tester.getRect(find.text('tb'));
      expect(rect.center.dx, closeTo(180, 0.001));
      expect(rect.bottom, closeTo(90, 0.001));
    });

    testWidgets('explicit nodeId shows without selection and tracks pan', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const NodeToolbar(nodeId: 'a', child: Text('tb')),
      ]);
      expect(find.text('tb'), findsOneWidget);

      controller.container
          .read(latticeCameraProvider.notifier)
          .panBy(const Offset(50, 20));
      await tester.pump();

      final Rect rect = tester.getRect(find.text('tb'));
      expect(rect.center.dx, closeTo(230, 0.001));
      expect(rect.bottom, closeTo(110, 0.001));

      await _flushCameraSettle(tester);
    });

    testWidgets('bottom-start and right-start positions honor offset', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const NodeToolbar(
          nodeId: 'a',
          position: ToolbarPosition.bottom,
          align: ToolbarAlign.start,
          offset: 6,
          child: Text('below'),
        ),
        const NodeToolbar(
          nodeId: 'a',
          position: ToolbarPosition.right,
          align: ToolbarAlign.start,
          offset: 6,
          child: Text('right'),
        ),
      ]);

      final Rect below = tester.getRect(find.text('below'));
      expect(below.left, closeTo(100, 0.001));
      expect(below.top, closeTo(150, 0.001));

      final Rect right = tester.getRect(find.text('right'));
      expect(right.left, closeTo(266, 0.001));
      expect(right.top, closeTo(100, 0.001));
    });

    testWidgets('nodeIds anchor on the union; explicit ids beat selection', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const NodeToolbar(nodeId: 'a', child: Text('single')),
        const NodeToolbar(nodeIds: <String>{'a', 'b'}, child: Text('both')),
      ]);
      controller.select(const <String>{'b'}, const <String>{});
      await tester.pump();

      // Union (100,100)-(560,344): top-center over its full width.
      final Rect both = tester.getRect(find.text('both'));
      expect(both.center.dx, closeTo(330, 0.001));
      expect(both.bottom, closeTo(90, 0.001));

      final Rect single = tester.getRect(find.text('single'));
      expect(single.center.dx, closeTo(180, 0.001));
    });

    testWidgets('tracks live drag positions from the drag session', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const NodeToolbar(nodeId: 'a', child: Text('tb')),
      ]);

      controller.container
          .read(latticeDragProvider.notifier)
          .set(
            const DragState.node(
              ids: <String>{'a'},
              livePositions: <String, Offset>{'a': Offset(200, 150)},
            ),
          );
      await tester.pump();

      Rect rect = tester.getRect(find.text('tb'));
      expect(rect.center.dx, closeTo(280, 0.001));
      expect(rect.bottom, closeTo(140, 0.001));

      controller.container
          .read(latticeDragProvider.notifier)
          .set(const DragState.idle());
      await tester.pump();

      rect = tester.getRect(find.text('tb'));
      expect(rect.center.dx, closeTo(180, 0.001));
    });

    testWidgets('isVisible false hides a selected node toolbar', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const NodeToolbar(isVisible: false, child: Text('tb')),
      ]);
      controller.select(const <String>{'a'}, const <String>{});
      await tester.pump();

      expect(find.text('tb'), findsNothing);
    });

    testWidgets('taps land on the child; empty areas fall through to canvas', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
      );
      addTearDown(controller.dispose);
      var taps = 0;

      await _pump(tester, controller, <Widget>[
        NodeToolbar(
          nodeId: 'a',
          child: GestureDetector(
            onTap: () => taps++,
            child: const SizedBox(
              key: ValueKey<String>('tbBox'),
              width: 40,
              height: 20,
              child: ColoredBox(color: Color(0xFFCC0000)),
            ),
          ),
        ),
        const NodeToolbar(child: Text('tb')),
      ]);

      await tester.tap(find.byKey(const ValueKey<String>('tbBox')));
      await tester.pump();
      expect(taps, 1);

      // A left drag on the empty overlay area must reach the canvas and
      // arm a marquee; crossing node 'a' then selects it, which makes the
      // selection-driven toolbar appear (the overlay is hit-transparent
      // outside its children).
      expect(find.text('tb'), findsNothing);
      await tester.dragFrom(const Offset(600, 500), const Offset(-550, -450));
      await tester.pump();
      await tester.pump();

      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        contains('a'),
      );
      expect(find.text('tb'), findsOneWidget);
    });
  });
}
