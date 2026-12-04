import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(id: id, type: 'default', position: position);
}

Edge _edge(
  String id,
  String source,
  String target, {
  String type = 'default',
  String? label,
}) {
  return Edge(
    id: id,
    source: Endpoint(nodeId: source),
    target: Endpoint(nodeId: target),
    type: type,
    label: label,
  );
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller, {
  Map<String, EdgeBuilder> edgeBuilders = const {},
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(controller: controller, edgeBuilders: edgeBuilders),
    ),
  );
  await tester.pump();
  await tester.pump();
}

LatticeEdgePainter _edgePainter(WidgetTester tester) {
  final List<CustomPaint> paints = tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .where((CustomPaint w) => w.painter is LatticeEdgePainter)
      .toList();
  expect(paints, hasLength(1));
  return paints.single.painter! as LatticeEdgePainter;
}

void main() {
  group('custom edge builders', () {
    testWidgets('builder receives resolved local geometry', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b', type: 'custom')],
      );
      addTearDown(controller.dispose);
      EdgeGeometry? geometry;

      await _pumpCanvas(
        tester,
        controller,
        edgeBuilders: <String, EdgeBuilder>{
          'custom': (BuildContext context, Edge edge, EdgeGeometry resolved) {
            geometry = resolved;
            return const Text('custom-edge');
          },
        },
      );

      expect(find.text('custom-edge'), findsOneWidget);
      // Default 160x44 nodes resolve bottom-center -> top-center ports:
      // a's bottom center is flow (80, 44), b's top center is (380, 0).
      // The bezier control hull of that pair spans flow
      // (80, -120) .. (380, 164), so the widget mounts at that top-left
      // and every anchor is edge-local.
      expect(geometry!.sourceAnchor, const Offset(0, 164));
      expect(geometry!.targetAnchor, const Offset(300, 120));
      expect(geometry!.sourceNormal, const Offset(0, 1));
      expect(geometry!.targetNormal, const Offset(0, -1));
      expect(geometry!.bounds.topLeft, const Offset(80, -120));
      expect(geometry!.size, const Size(300, 284));
      final Rect localBounds = geometry!.path.getBounds();
      expect(localBounds.topLeft.dx, closeTo(0, 0.001));
      expect(localBounds.topLeft.dy, closeTo(0, 0.001));
      expect(localBounds.bottomRight.dx, closeTo(300, 0.001));
      expect(localBounds.bottomRight.dy, closeTo(284, 0.001));
      // The widget is positioned at the edge bounds.
      final Offset widgetTopLeft = tester.getTopLeft(find.text('custom-edge'));
      expect(widgetTopLeft.dx, closeTo(80, 0.001));
      expect(widgetTopLeft.dy, closeTo(-120, 0.001));
    });

    testWidgets('built types skip the painter, default types keep it', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
          _node('c', const Offset(0, 300)),
          _node('d', const Offset(300, 300)),
        ],
        initialEdges: <Edge>[
          _edge('custom1', 'a', 'b', type: 'custom'),
          _edge('plain1', 'c', 'd'),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        edgeBuilders: <String, EdgeBuilder>{
          'custom': (BuildContext context, Edge edge, EdgeGeometry geometry) =>
              Text('built-${edge.id}'),
        },
      );

      final LatticeEdgePainter painter = _edgePainter(tester);
      expect(painter.paths.containsKey('custom1'), isFalse);
      expect(painter.strokes.containsKey('custom1'), isFalse);
      expect(painter.paths.containsKey('plain1'), isTrue);
      expect(find.text('built-custom1'), findsOneWidget);
    });

    testWidgets('built types own their labels', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
        initialEdges: <Edge>[
          _edge('e1', 'a', 'b', type: 'custom', label: 'plain-label'),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        edgeBuilders: <String, EdgeBuilder>{
          'custom': (BuildContext context, Edge edge, EdgeGeometry geometry) =>
              const Text('custom-body'),
        },
      );

      expect(find.text('custom-body'), findsOneWidget);
      expect(find.text('plain-label'), findsNothing);
    });

    testWidgets('culled custom edges unmount and stop building', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(5000, 5000)),
          _node('b', const Offset(5300, 5000)),
        ],
        initialEdges: <Edge>[_edge('far', 'a', 'b', type: 'custom')],
      );
      addTearDown(controller.dispose);
      int builds = 0;

      await _pumpCanvas(
        tester,
        controller,
        edgeBuilders: <String, EdgeBuilder>{
          'custom': (BuildContext context, Edge edge, EdgeGeometry geometry) {
            builds++;
            return const Text('far-edge');
          },
        },
      );

      // The first frame has no pane size yet, so the layer mounts the
      // builder once; after the size publishes, the far edge culls out.
      expect(find.text('far-edge'), findsNothing);
      final int settledBuilds = builds;
      await tester.pump();
      await tester.pump();
      expect(builds, settledBuilds);
    });

    testWidgets('builder rebuilds when the edge geometry changes', (
      tester,
    ) async {
      final Node a = _node('a', Offset.zero);
      final Node b = _node('b', const Offset(300, 0));
      final controller = LatticeController(
        initialNodes: <Node>[a, b],
        initialEdges: <Edge>[_edge('e1', 'a', 'b', type: 'custom')],
      );
      addTearDown(controller.dispose);
      final List<Offset> flowTargets = <Offset>[];

      await _pumpCanvas(
        tester,
        controller,
        edgeBuilders: <String, EdgeBuilder>{
          'custom': (BuildContext context, Edge edge, EdgeGeometry geometry) {
            flowTargets.add(geometry.bounds.topLeft + geometry.targetAnchor);
            return const SizedBox.shrink();
          },
        },
      );
      expect(flowTargets, isNotEmpty);
      expect(flowTargets.last, const Offset(380, 0));

      controller.setNodes(<Node>[
        a,
        b.copyWith(position: const Offset(500, 0)),
      ]);
      await tester.pump();
      await tester.pump();

      expect(flowTargets.last, const Offset(580, 0));
    });
  });
}
