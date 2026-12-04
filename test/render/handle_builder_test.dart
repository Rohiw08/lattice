import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(
  String id,
  Offset position, {
  bool? connectable,
  String type = 'default',
}) {
  return Node(id: id, type: type, position: position, connectable: connectable);
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller, {
  HandleBuilder? handleBuilder,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(controller: controller, handleBuilder: handleBuilder),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  group('custom handle builder', () {
    testWidgets('builder replaces the default dot for every handle', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(400, 0)),
        ],
      );
      addTearDown(controller.dispose);
      final List<String> built = <String>[];

      await _pumpCanvas(
        tester,
        controller,
        handleBuilder: (BuildContext context, Node node, Handle handle) {
          built.add('${node.id}:${handle.id}');
          return Text('handle-${node.id}-${handle.id}');
        },
      );

      expect(find.byType(LatticeHandleWidget), findsNothing);
      expect(find.text('handle-a-source'), findsOneWidget);
      expect(find.text('handle-a-target'), findsOneWidget);
      expect(find.text('handle-b-source'), findsOneWidget);
      expect(find.text('handle-b-target'), findsOneWidget);
      expect(built, containsAll(<String>['a:source', 'b:target']));
    });

    testWidgets('connect still works from a custom handle visual', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        handleBuilder: (BuildContext context, Node node, Handle handle) =>
            const SizedBox(width: 6, height: 6),
      );

      // a's bottom source handle sits at (180, 146); b's top target at
      // (480, 300) — same geometry the router always hit-tests.
      final TestGesture gesture = await tester.startGesture(
        const Offset(180, 146),
      );
      await gesture.moveTo(const Offset(480, 300));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(controller.document.edges, hasLength(1));
    });

    testWidgets('connectable:false nodes mount no custom handles', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', Offset.zero, connectable: false)],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        handleBuilder: (BuildContext context, Node node, Handle handle) =>
            Text('handle-${handle.id}'),
      );

      expect(find.textContaining('handle-'), findsNothing);
    });
  });
}
