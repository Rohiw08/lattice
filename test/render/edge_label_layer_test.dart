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

Map<String, EdgeLabelBuilder> _labels() {
  return <String, EdgeLabelBuilder>{
    'default': (BuildContext context, Edge edge) => Text('label-${edge.id}'),
  };
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller, {
  Map<String, EdgeLabelBuilder>? labelBuilders,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(
        controller: controller,
        labelBuilders: labelBuilders ?? _labels(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Positioned _labelPosition(WidgetTester tester, String text) {
  return tester.widget<Positioned>(
    find.ancestor(of: find.text(text), matching: find.byType(Positioned)).first,
  );
}

void main() {
  group('LatticeEdgeLabelLayer', () {
    testWidgets('labeled visible edge shows its label text', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b')],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      expect(find.text('label-e1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('off-screen labeled edge mounts nothing', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
          _node('d', const Offset(5000, 5000)),
          _node('e', const Offset(5300, 5000)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b'), _edge('e3', 'd', 'e')],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      expect(find.text('label-e1'), findsOneWidget);
      expect(find.text('label-e3'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('moving an endpoint moves the label', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b')],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      // Default ports: a.centerRight (160,22), b.centerLeft (300,22).
      final Positioned before = _labelPosition(tester, 'label-e1');
      expect(before.left, equals(230.0));
      expect(before.top, equals(22.0));

      controller.moveNodes(<String, Offset>{'b': const Offset(500, 0)});
      await tester.pump();
      await tester.pump();

      final Positioned after = _labelPosition(tester, 'label-e1');
      expect(find.text('label-e1'), findsOneWidget);
      expect(after.left, equals(330.0));
      expect(after.top, equals(22.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders a default pill for edge.label without a builder', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
        initialEdges: <Edge>[_edge('e', 'a', 'b').copyWith(label: 'yes')],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        labelBuilders: const <String, EdgeLabelBuilder>{},
      );

      expect(find.text('yes'), findsOneWidget);
      final Positioned positioned = _labelPosition(tester, 'yes');
      expect(positioned.left, equals(230.0));
      expect(positioned.top, equals(22.0));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a type builder wins over edge.label', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
        initialEdges: <Edge>[_edge('e', 'a', 'b').copyWith(label: 'yes')],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        labelBuilders: <String, EdgeLabelBuilder>{
          'default': (BuildContext context, Edge edge) => const Text('custom'),
        },
      );

      expect(find.text('custom'), findsOneWidget);
      expect(find.text('yes'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
