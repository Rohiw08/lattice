import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _resizableNode() {
  return const Node(
    id: 'a',
    type: 'default',
    position: Offset(100, 100),
    size: Size(160, 44),
    resizable: true,
  );
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller, {
  LatticeTheme? theme,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(controller: controller, theme: theme),
    ),
  );
  await tester.pump();
}

Future<void> _selectNode(WidgetTester tester) async {
  await tester.tapAt(const Offset(150, 120));
  await tester.pump();
}

void main() {
  group('resize handle style', () {
    testWidgets('theme square size and paint reach the overlay', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: [_resizableNode()]);
      addTearDown(controller.dispose);
      await _pumpCanvas(
        tester,
        controller,
        theme: LatticeTheme.light().merge(
          const LatticeTheme(
            resizeHandle: ResizeHandleStyle(
              fill: Color(0xFFFF0000),
              border: Color(0xFF00FF00),
              borderWidth: 2,
              size: 20,
            ),
          ),
        ),
      );
      await _selectNode(tester);

      final Finder topLeft = find.byKey(
        const ValueKey<String>('lattice-resize-topLeft'),
      );
      expect(tester.getSize(topLeft), const Size(20, 20));
      final Container container = tester.widget<Container>(topLeft);
      final BoxDecoration decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, const Color(0xFFFF0000));
      final BoxBorder border = decoration.border!;
      expect(border.top.color, const Color(0xFF00FF00));
      expect(border.top.width, 2.0);
    });

    testWidgets('larger squares extend the resize grab area', (tester) async {
      final controller = LatticeController(initialNodes: [_resizableNode()]);
      addTearDown(controller.dispose);
      await _pumpCanvas(
        tester,
        controller,
        theme: LatticeTheme.light().merge(
          const LatticeTheme(resizeHandle: ResizeHandleStyle(size: 20)),
        ),
      );
      await _selectNode(tester);

      // (108,108) sits inside the 20px top-left square (90..110) but
      // outside the default 10px square and inside the node body.
      final gesture = await tester.startGesture(const Offset(108, 108));
      await gesture.moveBy(const Offset(-20, -20));
      await tester.pump();

      final DragState drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(drag.livePositions['a'], equals(const Offset(80, 80)));
      expect(drag.liveSizes['a'], equals(const Size(180, 64)));

      await gesture.up();
      await tester.pump();
      expect(controller.document.nodes['a']!.size, equals(const Size(180, 64)));
      expect(
        controller.document.nodes['a']!.position,
        equals(const Offset(80, 80)),
      );
    });

    testWidgets('default squares leave that corner to node drags', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: [_resizableNode()]);
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);
      await _selectNode(tester);

      final gesture = await tester.startGesture(const Offset(108, 108));
      await gesture.moveBy(const Offset(10, 10));
      await tester.pump();

      final DragState drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(drag.liveSizes, isEmpty);
      expect(drag.livePositions['a'], equals(const Offset(110, 110)));

      await gesture.up();
      await tester.pump();
    });
  });
}
