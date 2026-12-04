import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(
    id: id,
    type: 'default',
    position: position,
    size: const Size(160, 44),
  );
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
  await tester.pumpAndSettle();
}

Map<String, NodeBuilder> _handleBuilder() {
  return <String, NodeBuilder>{
    'default': (BuildContext context, Node node, bool selected) {
      // Top-left marker: keeps clear of the synthesized top-center
      // connect handle, which wins presses inside its hit box.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          NodeDragHandle(
            child: const SizedBox(width: 40, height: 20, child: Text('move')),
          ),
          const Expanded(child: Text('body')),
        ],
      );
    },
  };
}

void main() {
  group('node drag handles', () {
    testWidgets('dragHandle nodes only move from inside the handle', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)).copyWith(dragHandle: true),
        ],
      );
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller, nodeBuilders: _handleBuilder());

      final Offset bodyPoint = tester.getCenter(find.text('body'));
      await tester.dragFrom(bodyPoint, const Offset(40, 40));
      await tester.pump();
      expect(
        controller.document.nodes['a']!.position,
        equals(const Offset(100, 100)),
      );

      final Offset handlePoint = tester.getCenter(find.text('move'));
      await tester.dragFrom(handlePoint, const Offset(40, 40));
      await tester.pump();
      expect(controller.document.nodes['a']!.position.dx, closeTo(140, 0.5));
      expect(controller.document.nodes['a']!.position.dy, closeTo(140, 0.5));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('dragHandle without a registered handle never moves', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)).copyWith(dragHandle: true),
        ],
      );
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      await tester.dragFrom(
        tester.getCenter(find.text('a')),
        const Offset(40, 40),
      );
      await tester.pump();
      expect(
        controller.document.nodes['a']!.position,
        equals(const Offset(100, 100)),
      );

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('nodes without dragHandle still drag from the body', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
      );
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller, nodeBuilders: _handleBuilder());

      await tester.dragFrom(
        tester.getCenter(find.text('body')),
        const Offset(40, 40),
      );
      await tester.pump();
      expect(controller.document.nodes['a']!.position.dx, closeTo(140, 0.5));

      await tester.pumpWidget(const SizedBox());
    });
  });
}
