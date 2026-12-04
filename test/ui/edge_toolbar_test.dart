import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(id: id, type: 'default', position: position);
}

Edge _edge(String id, String source, String target) {
  return Edge(
    id: id,
    source: Endpoint(nodeId: source),
    target: Endpoint(nodeId: target),
  );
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

void main() {
  group('EdgeToolbar', () {
    testWidgets('hidden without selection; top-center anchor on the midpoint', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b')],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const EdgeToolbar(child: Text('tb')),
      ]);
      expect(find.text('tb'), findsNothing);

      controller.select(const <String>{}, const <String>{'e1'});
      await tester.pump();

      expect(find.text('tb'), findsOneWidget);
      // Default handles: a's source (180,144), b's target (480,300);
      // midpoint (330,222). Top + center puts the toolbar bottom 10px
      // above it, centered on x.
      final Rect rect = tester.getRect(find.text('tb'));
      expect(rect.center.dx, closeTo(330, 0.001));
      expect(rect.bottom, closeTo(212, 0.001));
    });

    testWidgets('explicit edgeId shows without selection', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b')],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const EdgeToolbar(edgeId: 'e1', child: Text('tb')),
      ]);

      final Rect rect = tester.getRect(find.text('tb'));
      expect(rect.center.dx, closeTo(330, 0.001));
      expect(rect.bottom, closeTo(212, 0.001));
    });

    testWidgets('edgeIds anchor on the union of the midpoints', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
          _node('c', const Offset(700, 100)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b'), _edge('e2', 'b', 'c')],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const EdgeToolbar(edgeIds: <String>{'e1', 'e2'}, child: Text('tb')),
      ]);

      // Midpoints (330,222) and (630,222): union center (480,222).
      final Rect rect = tester.getRect(find.text('tb'));
      expect(rect.center.dx, closeTo(480, 0.001));
      expect(rect.bottom, closeTo(212, 0.001));
    });

    testWidgets('tracks live drag geometry of the endpoint nodes', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b')],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const EdgeToolbar(edgeId: 'e1', child: Text('tb')),
      ]);

      controller.container
          .read(latticeDragProvider.notifier)
          .set(
            const DragState.node(
              ids: <String>{'a'},
              livePositions: <String, Offset>{'a': Offset(120, 100)},
            ),
          );
      await tester.pump();

      // Source anchor shifts +20 on x, so the midpoint shifts +10.
      final Rect rect = tester.getRect(find.text('tb'));
      expect(rect.center.dx, closeTo(340, 0.001));
    });

    testWidgets('an edge with a missing endpoint anchors nothing', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
        initialEdges: <Edge>[_edge('eBad', 'a', 'missing')],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const EdgeToolbar(edgeId: 'eBad', child: Text('tb')),
      ]);

      expect(find.text('tb'), findsNothing);
    });

    testWidgets('bottom-start position honors offset; isVisible false hides', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b'), _edge('e2', 'a', 'b')],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const EdgeToolbar(
          edgeId: 'e1',
          position: ToolbarPosition.bottom,
          align: ToolbarAlign.start,
          offset: 4,
          child: Text('below'),
        ),
        const EdgeToolbar(
          edgeId: 'e2',
          isVisible: false,
          child: Text('hidden'),
        ),
      ]);

      // Zero-size anchor at (330,222): bottom + start puts the left edge
      // at the midpoint x and the top 4px below it.
      final Rect below = tester.getRect(find.text('below'));
      expect(below.left, closeTo(330, 0.001));
      expect(below.top, closeTo(226, 0.001));
      expect(find.text('hidden'), findsNothing);
    });
  });
}
