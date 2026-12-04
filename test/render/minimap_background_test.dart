import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

List<Node> _gridNodes(int count, {int columns = 50, double gap = 300.0}) {
  return <Node>[
    for (int i = 0; i < count; i++)
      Node(
        id: 'n$i',
        type: 'default',
        position: Offset((i % columns) * gap, (i ~/ columns) * gap),
      ),
  ];
}

Future<void> _pumpCanvasWithOverlays(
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
}

void main() {
  group('Minimap + Background', () {
    testWidgets('minimap renders with 2500 nodes and mounts zero node shells', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _gridNodes(2500));
      addTearDown(controller.dispose);

      await _pumpCanvasWithOverlays(tester, controller, const <Widget>[
        Minimap(),
      ]);

      expect(find.byType(Minimap), findsOneWidget);
      // The minimap paints rects only: no node shell widgets in its subtree.
      expect(
        find.descendant(
          of: find.byType(Minimap),
          matching: find.byKey(const ValueKey<String>('n0')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(Minimap),
          matching: find.byKey(const ValueKey<String>('n2499')),
        ),
        findsNothing,
      );
    });

    testWidgets('camera ticks do not rebuild the minimap node painter', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _gridNodes(2));
      addTearDown(controller.dispose);

      await _pumpCanvasWithOverlays(tester, controller, const <Widget>[
        Minimap(),
      ]);

      final CustomPaint before = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('minimapNodes')),
      );
      controller.container
          .read(latticeCameraProvider.notifier)
          .panBy(const Offset(10, 10));
      await tester.pump();

      final CustomPaint after = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('minimapNodes')),
      );
      expect(identical(before.painter, after.painter), isTrue);

      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
    });

    testWidgets('minimap paints a keyed viewport rect', (tester) async {
      final controller = LatticeController(initialNodes: _gridNodes(10));
      addTearDown(controller.dispose);

      await _pumpCanvasWithOverlays(tester, controller, const <Widget>[
        Minimap(),
      ]);

      expect(
        find.byKey(const ValueKey<String>('minimapViewport')),
        findsOneWidget,
      );
    });

    testWidgets('minimap per-node color callbacks paint fills and strokes', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          Node(id: 'in', type: 'input', position: Offset.zero),
          Node(id: 'out', type: 'output', position: const Offset(500, 0)),
        ],
      );
      addTearDown(controller.dispose);

      const Color inputFill = Color(0xFF0041D0);
      const Color outputFill = Color(0xFF0059DC);
      const Color stroke = Color(0xFF1A192B);
      await _pumpCanvasWithOverlays(tester, controller, <Widget>[
        Minimap(
          size: 100,
          nodeColor: (Node node) =>
              node.type == 'input' ? inputFill : outputFill,
          nodeStrokeColor: (Node node) => stroke,
        ),
      ]);

      expect(
        find.byKey(const ValueKey<String>('minimapNodes')),
        paints
          ..rect(color: const Color(0xFFFFFFFF))
          ..rect(color: inputFill, style: PaintingStyle.fill)
          ..rect(color: stroke, style: PaintingStyle.stroke, strokeWidth: 2.0)
          ..rect(color: outputFill, style: PaintingStyle.fill)
          ..rect(color: stroke, style: PaintingStyle.stroke, strokeWidth: 2.0),
      );
    });

    testWidgets('drag on minimap changes the camera', (tester) async {
      final controller = LatticeController(initialNodes: _gridNodes(100));
      addTearDown(controller.dispose);

      await _pumpCanvasWithOverlays(tester, controller, const <Widget>[
        Minimap(),
      ]);

      final ViewportValue before = controller.container
          .read(latticeCameraProvider.notifier)
          .viewport;

      await tester.drag(find.byType(Minimap), const Offset(20, 20));
      await tester.pump();

      final ViewportValue after = controller.container
          .read(latticeCameraProvider.notifier)
          .viewport;
      expect(after.offset, isNot(equals(before.offset)));

      // Flush the camera settle timer so no fake-async timer is pending
      // at teardown.
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
    });

    testWidgets('onViewportChange fires on drag end; null-safe without it', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _gridNodes(100));
      addTearDown(controller.dispose);

      ViewportValue? seen;
      await _pumpCanvasWithOverlays(tester, controller, <Widget>[
        Minimap(onViewportChange: (ViewportValue v) => seen = v),
      ]);

      await tester.drag(find.byType(Minimap), const Offset(-15, 10));
      await tester.pump();

      expect(seen, isNotNull);
      expect(
        seen,
        equals(
          controller.container.read(latticeCameraProvider.notifier).viewport,
        ),
      );

      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
    });

    testWidgets('locked minimap drag is swallowed, callback not fired', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _gridNodes(100));
      addTearDown(controller.dispose);

      var viewportChanges = 0;
      await _pumpCanvasWithOverlays(tester, controller, <Widget>[
        Minimap(onViewportChange: (ViewportValue _) => viewportChanges++),
      ]);

      final camera = controller.container.read(latticeCameraProvider.notifier);
      final ViewportValue before = camera.viewport;

      controller.toggleLock();
      await tester.pump();
      await tester.drag(find.byType(Minimap), const Offset(30, 30));
      await tester.pump();

      expect(camera.viewport, equals(before));
      expect(viewportChanges, equals(0));
    });

    testWidgets('background renders dots and emits zero document notifications '
        'during 20 camera pans', (tester) async {
      final controller = LatticeController(initialNodes: _gridNodes(100));
      addTearDown(controller.dispose);

      await _pumpCanvasWithOverlays(tester, controller, const <Widget>[
        Background(),
      ]);

      expect(find.byType(Background), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Background),
          matching: find.byType(CustomPaint),
        ),
        findsWidgets,
      );

      var notifications = 0;
      controller.addListener(() => notifications++);

      final camera = controller.container.read(latticeCameraProvider.notifier);
      for (var i = 0; i < 20; i++) {
        camera.panBy(const Offset(50, 0));
        await tester.pump();
      }
      expect(notifications, equals(0));

      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
    });
  });

  group('LatticeBackgroundPainter cross', () {
    test('paints an axis-aligned cross per grid intersection', () {
      final _RecordingCanvas canvas = _RecordingCanvas();
      LatticeBackgroundPainter(
        matrix: Matrix4.identity(),
        style: BackgroundPattern.cross,
        gap: 24,
        dotColor: const Color(0xFF91919A),
        lineColor: const Color(0xFFEEEEEE),
        dotRadius: 1.0,
      ).paint(canvas, const Size(100, 100));

      // Identity camera at gap 24: intersections at 0,24,48,72,96 on both
      // axes -> 25 crosses -> 50 strokes of 6px (arm 3 per side).
      expect(canvas.lines, hasLength(50));
      for (final (Offset a, Offset b) in canvas.lines) {
        final Offset delta = b - a;
        final bool axisAligned = delta.dx == 0 || delta.dy == 0;
        expect(axisAligned, isTrue);
        expect(delta.distance, closeTo(6, 0.001));
      }
    });

    test('none and dots paint no lines', () {
      final _RecordingCanvas none = _RecordingCanvas();
      LatticeBackgroundPainter(
        matrix: Matrix4.identity(),
        style: BackgroundPattern.none,
        gap: 24,
        dotColor: const Color(0xFF91919A),
        lineColor: const Color(0xFFEEEEEE),
        dotRadius: 1.0,
      ).paint(none, const Size(100, 100));
      expect(none.lines, isEmpty);

      final _RecordingCanvas dots = _RecordingCanvas();
      LatticeBackgroundPainter(
        matrix: Matrix4.identity(),
        style: BackgroundPattern.dots,
        gap: 24,
        dotColor: const Color(0xFF91919A),
        lineColor: const Color(0xFFEEEEEE),
        dotRadius: 1.0,
      ).paint(dots, const Size(100, 100));
      expect(dots.lines, isEmpty);
    });

    test('repaints when the pattern changes to cross', () {
      final LatticeBackgroundPainter a = LatticeBackgroundPainter(
        matrix: Matrix4.identity(),
        style: BackgroundPattern.dots,
        gap: 24,
        dotColor: const Color(0xFF91919A),
        lineColor: const Color(0xFFEEEEEE),
        dotRadius: 1.0,
      );
      final LatticeBackgroundPainter b = LatticeBackgroundPainter(
        matrix: Matrix4.identity(),
        style: BackgroundPattern.cross,
        gap: 24,
        dotColor: const Color(0xFF91919A),
        lineColor: const Color(0xFFEEEEEE),
        dotRadius: 1.0,
      );
      expect(b.shouldRepaint(a), isTrue);
      expect(a.shouldRepaint(b), isTrue);
    });
  });

  group('Background overrides', () {
    LatticeBackgroundPainter painterOf(WidgetTester tester) {
      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byWidgetPredicate(
          (Widget w) =>
              w is CustomPaint && w.painter is LatticeBackgroundPainter,
        ),
      );
      return paint.painter! as LatticeBackgroundPainter;
    }

    testWidgets('per-instance colors and radius win over the theme', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: _gridNodes(1));
      addTearDown(controller.dispose);
      await _pumpCanvasWithOverlays(tester, controller, <Widget>[
        const Background(
          dotColor: Color(0xFF112233),
          lineColor: Color(0xFF445566),
          dotRadius: 3,
        ),
      ]);

      final LatticeBackgroundPainter painter = painterOf(tester);
      expect(painter.dotColor.toARGB32(), 0xFF112233);
      expect(painter.lineColor.toARGB32(), 0xFF445566);
      expect(painter.dotRadius, 3);
    });

    testWidgets('unset overrides fall back to the theme', (tester) async {
      final controller = LatticeController(initialNodes: _gridNodes(1));
      addTearDown(controller.dispose);
      await _pumpCanvasWithOverlays(tester, controller, <Widget>[
        const Background(),
      ]);

      final BackgroundStyle theme = LatticeTheme.light().resolvedBackground;
      final LatticeBackgroundPainter painter = painterOf(tester);
      expect(painter.dotColor, theme.dotColor);
      expect(painter.lineColor, theme.lineColor);
      expect(painter.dotRadius, theme.dotRadius);
    });
  });
}

/// Records [Canvas.drawLine] calls; every other canvas call is a no-op.
class _RecordingCanvas implements Canvas {
  final List<(Offset, Offset)> lines = <(Offset, Offset)>[];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add((p1, p2));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
