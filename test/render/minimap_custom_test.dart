import 'package:flutter/gestures.dart';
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

void main() {
  group('Minimap customization', () {
    testWidgets('nodeBuilder replaces the painted node rects', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        Minimap(
          nodeBuilder: (BuildContext context, Node node) =>
              Text('mini-${node.id}'),
        ),
      ]);

      expect(find.text('mini-a'), findsOneWidget);
      expect(find.text('mini-b'), findsOneWidget);
      // The painter keeps the surface fill but drops the node rects so
      // the widgets own the node visuals.
      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('minimapNodes')),
      );
      final _RectCounter counter = _RectCounter();
      paint.painter!.paint(counter, const Size.square(180));
      expect(counter.rects, 1);
    });

    testWidgets('default minimap paints one rect per node', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, const <Widget>[Minimap()]);

      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('minimapNodes')),
      );
      final _RectCounter counter = _RectCounter();
      paint.painter!.paint(counter, const Size.square(180));
      expect(counter.rects, 3); // surface + two nodes
    });

    testWidgets('mask fills outside the viewport with the override color', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const Minimap(maskColor: Color(0xAA112233)),
      ]);

      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('minimapViewport')),
      );
      final _ShapeRecorder recorder = _ShapeRecorder();
      paint.painter!.paint(recorder, const Size.square(180));
      // The mask paints as four clamped bands around the viewport rect;
      // the outline stays a stroked rect in the viewport color.
      final List<Rect> maskDraws = recorder.rects
          .where(((Rect, Paint) draw) => draw.$2.color.toARGB32() == 0xAA112233)
          .map(((Rect, Paint) draw) => draw.$1)
          .toList();
      expect(maskDraws, hasLength(4));
      expect(
        recorder.rects
            .where(
              ((Rect, Paint) draw) => draw.$2.style == PaintingStyle.stroke,
            )
            .length,
        1,
      );
    });

    testWidgets('wheel zooms the camera and panning centers on drag', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, const <Widget>[Minimap()]);

      final Offset center = tester.getCenter(find.byType(Minimap));
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(center);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -1)));
      await tester.pump();

      final LatticeCameraController camera = controller.container.read(
        latticeCameraProvider.notifier,
      );
      expect(camera.viewport.zoom, greaterThan(1.0));

      final Offset panned = camera.viewport.offset;
      await tester.dragFrom(center, const Offset(20, 0));
      await tester.pump();
      expect(camera.viewport.offset, isNot(panned));

      // Flush the camera settle timer so no fake-async timer is pending
      // at teardown.
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
    });

    testWidgets('pannable:false and zoomable:false ignore input', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', Offset.zero)],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, <Widget>[
        const Minimap(pannable: false, zoomable: false),
      ]);

      final Offset center = tester.getCenter(find.byType(Minimap));
      await tester.dragFrom(center, const Offset(20, 0));
      await tester.pump();

      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(center);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -1)));
      await tester.pump();

      final LatticeCameraController camera = controller.container.read(
        latticeCameraProvider.notifier,
      );
      expect(camera.viewport.offset, Offset.zero);
      expect(camera.viewport.zoom, 1.0);
    });

    testWidgets('onNodeTap fires for the node under the pointer', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', Offset.zero)],
      );
      addTearDown(controller.dispose);
      String? tapped;

      await _pump(tester, controller, <Widget>[
        Minimap(onNodeTap: (Node node) => tapped = node.id),
      ]);

      // A single node fills the minimap width; the square's center lands
      // inside its rect.
      await tester.tap(find.byType(Minimap));
      await tester.pump();
      expect(tapped, 'a');
    });

    testWidgets('a tap on a node without onNodeTap still centers', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', Offset.zero)],
      );
      addTearDown(controller.dispose);

      await _pump(tester, controller, const <Widget>[Minimap()]);
      final LatticeCameraController camera = controller.container.read(
        latticeCameraProvider.notifier,
      );
      expect(camera.viewport.offset, Offset.zero);

      await tester.tap(find.byType(Minimap));
      await tester.pump();

      expect(camera.viewport.offset, isNot(Offset.zero));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
    });
  });
}

class _RectCounter implements Canvas {
  int rects = 0;

  @override
  void drawRect(Rect rect, Paint paint) => rects++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ShapeRecorder implements Canvas {
  final List<(Rect, Paint)> rects = <(Rect, Paint)>[];
  final List<(Path, Color)> paths = <(Path, Color)>[];

  @override
  void drawRect(Rect rect, Paint paint) => rects.add((rect, paint));

  @override
  void drawPath(Path path, Paint paint) => paths.add((path, paint.color));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
