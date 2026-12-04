import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

/// Node 'a' spans flow rect (100,100)-(300,200); its body leads with a
/// 100x50 input region at (100,100)-(200,150) wrapped by the blocker
/// under test.
LatticeController _controller() {
  return LatticeController(
    initialNodes: <Node>[
      const Node(
        id: 'a',
        type: 'custom',
        position: Offset(100, 100),
        size: Size(200, 100),
      ),
    ],
  );
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller,
  Widget Function(BuildContext, Node, bool) builder,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(
        controller: controller,
        nodeBuilders: <String, NodeBuilder>{'custom': builder},
      ),
    ),
  );
  await tester.pump();
}

Widget _leadingRegion(Widget region) {
  return Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 100, height: 50, child: region),
  );
}

void main() {
  group('NoWheel', () {
    testWidgets('wheel over the region does not zoom; elsewhere it zooms', (
      tester,
    ) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await _pumpCanvas(
        tester,
        controller,
        (context, node, selected) =>
            _leadingRegion(const NoWheel(child: SizedBox.expand())),
      );

      double zoom() =>
          controller.container.read(latticeCameraProvider).getMaxScaleOnAxis();
      expect(zoom(), closeTo(1.0, 1e-9));

      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(150, 125)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
      await tester.pump();
      expect(zoom(), closeTo(1.0, 1e-9));

      await tester.sendEventToBinding(pointer.hover(const Offset(600, 500)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
      await tester.pump();
      expect(zoom(), greaterThan(1.0));

      // Flush the camera settle timer before teardown.
      await tester.pump(const Duration(milliseconds: 150));
    });
  });

  group('NoPan', () {
    testWidgets('secondary drag over the region does not pan; elsewhere pans', (
      tester,
    ) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await _pumpCanvas(
        tester,
        controller,
        (context, node, selected) =>
            _leadingRegion(const NoPan(child: SizedBox.expand())),
      );

      Matrix4 camera() => controller.container.read(latticeCameraProvider);

      Future<void> secondaryDragAt(Offset start, Offset delta) async {
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.addPointer(location: start);
        await gesture.down(start);
        await tester.pump();
        await gesture.moveBy(delta);
        await tester.pump();
        await gesture.up();
        await gesture.removePointer();
        await tester.pump();
      }

      final Matrix4 before = camera();
      await secondaryDragAt(const Offset(150, 125), const Offset(80, 40));
      expect(camera(), equals(before));

      await secondaryDragAt(const Offset(600, 450), const Offset(80, 40));
      final translation = camera().getTranslation();
      expect(translation.x, closeTo(80.0, 1e-9));
      expect(translation.y, closeTo(40.0, 1e-9));

      await tester.pump(const Duration(milliseconds: 150));
    });
  });

  group('NoDrag', () {
    testWidgets('drag from the region does not move the node; taps select', (
      tester,
    ) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await _pumpCanvas(
        tester,
        controller,
        (context, node, selected) =>
            _leadingRegion(const NoDrag(child: SizedBox.expand())),
      );

      await tester.tapAt(const Offset(150, 125));
      await tester.pump();
      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a'}),
      );

      final blocked = await tester.startGesture(const Offset(150, 125));
      await blocked.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);
      await blocked.up();
      await tester.pump();
      expect(
        controller.container.read(latticeDocumentProvider).nodes['a']!.position,
        equals(const Offset(100, 100)),
      );

      // The same node drags from body area outside the blocked region.
      final free = await tester.startGesture(const Offset(250, 180));
      await free.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(controller.container.read(latticeDragProvider).isActive, isTrue);
      await free.up();
      await tester.pump();
      expect(
        controller.container.read(latticeDocumentProvider).nodes['a']!.position,
        equals(const Offset(160, 100)),
      );
    });
  });
}
