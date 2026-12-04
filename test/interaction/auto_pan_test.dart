import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

/// Node 'a' at (100,100) (default 160x44 body), node 'b' at (400,300).
/// On the 800x600 test surface the auto-pan bands sit at x > 760 and
/// y > 560, with identity camera, so flow == screen.
Node _node(String id, Offset position) {
  return Node(id: id, type: 'default', position: position);
}

LatticeController _controller({
  LatticeOptions options = const LatticeOptions(),
}) {
  return LatticeController(
    initialNodes: <Node>[
      _node('a', const Offset(100, 100)),
      _node('b', const Offset(400, 300)),
    ],
    options: options,
  );
}

/// Group at (500,0) with a `ParentExtent` child at its right edge: the
/// child's allowed area reaches the pane's right band, so dragging it
/// into the corner pins it before the ticker pans.
LatticeController _clampedController({double groupHeight = 600}) {
  return LatticeController(
    initialNodes: <Node>[
      Node(
        id: 'group',
        type: 'default',
        position: const Offset(500, 0),
        size: Size(300, groupHeight),
        zIndex: -1,
      ),
      Node(
        id: 'kid',
        type: 'default',
        position: const Offset(200, 10),
        size: const Size(80, 40),
        parentId: 'group',
        extent: const ParentExtent(),
      ),
    ],
  );
}

/// Node 'a' with a source handle at screen (180,141); no target handles.
List<Node> _connectNodes() {
  return const <Node>[
    Node(
      id: 'a',
      type: 'custom',
      position: Offset(100, 100),
      size: Size(160, 44),
      handles: <String, Handle>{
        'out': Handle(
          id: 'out',
          type: HandleType.source,
          position: Offset(77, 38),
        ),
      },
    ),
    Node(
      id: 'b',
      type: 'custom',
      position: Offset(400, 300),
      size: Size(160, 44),
      handles: <String, Handle>{
        'in': Handle(
          id: 'in',
          type: HandleType.target,
          position: Offset(77, -3),
        ),
      },
    ),
  ];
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

Offset _cameraTranslation(LatticeController controller) {
  final translation = controller.container
      .read(latticeCameraProvider)
      .getTranslation();
  return Offset(translation.x, translation.y);
}

/// Runs the ticker's clock-establishing frame, then six 60fps frames worth
/// of panning.
Future<void> _panFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Flushes the camera's 100ms settle timer armed by the last pan tick.
Future<void> _flushSettle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 150));
}

void main() {
  group('auto-pan', () {
    testWidgets('node drag in the right band pans and anchors the node', (
      tester,
    ) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final gesture = await tester.startGesture(const Offset(150, 120));
      await gesture.moveTo(const Offset(780, 120));
      await _panFrames(tester);

      // Cursor 20px into the 40px band: half speed (7.5px/frame, six
      // frames), so the camera moves -45px and the node shifts +45 flow
      // units — the drag anchor keeps its 50px offset inside the node.
      expect(_cameraTranslation(controller).dx, closeTo(-45.0, 1e-6));
      expect(_cameraTranslation(controller).dy, closeTo(0.0, 1e-6));
      final DragState drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(drag.livePositions['a']!.dx, closeTo(775.0, 1e-4));
      expect(drag.livePositions['a']!.dy, closeTo(100.0, 1e-6));
      expect(
        drag.livePositions['a']!.dx + _cameraTranslation(controller).dx,
        closeTo(730.0, 1e-4),
      );

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));

      // The ticker stopped on pointer-up: the camera holds and the live
      // position committed.
      expect(_cameraTranslation(controller).dx, closeTo(-45.0, 1e-6));
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);
      expect(
        controller.container.read(latticeDocumentProvider).nodes['a']!.position,
        offsetMoreOrLessEquals(const Offset(775, 100), epsilon: 1e-4),
      );

      await _flushSettle(tester);
    });

    testWidgets('pinned drag holds the camera still', (tester) async {
      final controller = _clampedController();
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final gesture = await tester.startGesture(const Offset(740, 30));
      await gesture.moveTo(const Offset(780, 590));
      await _panFrames(tester);

      // Both axes are pinned at the parent's corner, so the corner band
      // must not pan: the node would only slide out from under the
      // cursor instead of following it.
      expect(_cameraTranslation(controller), Offset.zero);
      final DragState drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(
        drag.livePositions['kid'],
        offsetMoreOrLessEquals(const Offset(220, 560), epsilon: 1e-4),
      );

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));
      await _flushSettle(tester);
    });

    testWidgets('a free axis keeps panning while the pinned axis holds', (
      tester,
    ) async {
      final controller = _clampedController(groupHeight: 800);
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final gesture = await tester.startGesture(const Offset(740, 30));
      await gesture.moveTo(const Offset(780, 570));
      await _panFrames(tester);

      // x is pinned at the parent's right edge (no pan); y has headroom
      // in the taller parent, so six 60fps frames at 10px band depth
      // move the camera -3.75px each.
      final translation = _cameraTranslation(controller);
      expect(translation.dx, closeTo(0.0, 1e-6));
      expect(translation.dy, closeTo(-22.5, 1e-6));
      final DragState drag = controller.container.read(latticeDragProvider);
      expect(drag.livePositions['kid']!.dx, closeTo(220.0, 1e-4));
      expect(drag.livePositions['kid']!.dy, closeTo(572.5, 1e-4));

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));
      await _flushSettle(tester);
    });

    testWidgets('autoPanOnNodeDrag false leaves the camera fixed', (
      tester,
    ) async {
      final controller = _controller(
        options: const LatticeOptions(autoPanOnNodeDrag: false),
      );
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final gesture = await tester.startGesture(const Offset(150, 120));
      await gesture.moveTo(const Offset(780, 120));
      await _panFrames(tester);

      expect(_cameraTranslation(controller), equals(Offset.zero));
      expect(
        controller.container.read(latticeDragProvider).livePositions['a']!.dx,
        closeTo(730.0, 1e-6),
      );

      await gesture.up();
      await tester.pump();
    });

    testWidgets('autoPanEdgePadding widens the auto-pan band', (tester) async {
      final controller = _controller(
        options: const LatticeOptions(autoPanEdgePadding: 80),
      );
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final gesture = await tester.startGesture(const Offset(150, 120));
      await gesture.moveTo(const Offset(780, 120));
      await _panFrames(tester);

      // Cursor 60px into the 80px band: 3/4 speed (11.25px/frame, six
      // frames), where the default 40px band would give half speed.
      expect(_cameraTranslation(controller).dx, closeTo(-67.5, 1e-6));
      expect(_cameraTranslation(controller).dy, closeTo(0.0, 1e-6));

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_cameraTranslation(controller).dx, closeTo(-67.5, 1e-6));

      await _flushSettle(tester);
    });

    testWidgets('marquee in the right band pans and tracks the pointer', (
      tester,
    ) async {
      final controller = _controller();
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final gesture = await tester.startGesture(const Offset(600, 500));
      await gesture.moveTo(const Offset(790, 500));
      await _panFrames(tester);

      // 30px into the band: 3/4 speed (11.25px/frame, six frames).
      expect(_cameraTranslation(controller).dx, closeTo(-67.5, 1e-6));
      final DragState drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(drag.rect!.left, closeTo(600.0, 1e-6));
      expect(drag.rect!.top, closeTo(500.0, 1e-6));
      // The free corner is re-projected under the stationary pointer.
      expect(drag.rect!.right, closeTo(857.5, 1e-4));
      expect(drag.rect!.bottom, closeTo(500.0, 1e-6));

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_cameraTranslation(controller).dx, closeTo(-67.5, 1e-6));
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);

      await _flushSettle(tester);
    });

    testWidgets('connect in the right band pans and tracks the pointer', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _connectNodes());
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final gesture = await tester.startGesture(const Offset(180, 141));
      await gesture.moveTo(const Offset(790, 300));
      await _panFrames(tester);

      expect(_cameraTranslation(controller).dx, closeTo(-67.5, 1e-6));
      final DragState drag = controller.container.read(latticeDragProvider);
      expect(drag.isActive, isTrue);
      expect(drag.liveEnd!.dx, closeTo(857.5, 1e-4));
      expect(drag.liveEnd!.dy, closeTo(300.0, 1e-6));

      await gesture.up();
      await tester.pump();
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);

      await _flushSettle(tester);
    });

    testWidgets('autoPanOnSelection/autoPanOnConnect opt-outs hold', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: _connectNodes(),
        options: const LatticeOptions(
          autoPanOnSelection: false,
          autoPanOnConnect: false,
        ),
      );
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      final marquee = await tester.startGesture(const Offset(600, 500));
      await marquee.moveTo(const Offset(790, 500));
      await _panFrames(tester);
      expect(_cameraTranslation(controller), equals(Offset.zero));
      await marquee.up();
      await tester.pump();

      final connect = await tester.startGesture(const Offset(180, 141));
      await connect.moveTo(const Offset(790, 300));
      await _panFrames(tester);
      expect(_cameraTranslation(controller), equals(Offset.zero));
      await connect.up();
      await tester.pump();
    });
  });
}
