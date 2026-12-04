import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller,
) async {
  await tester.pumpWidget(
    MaterialApp(home: LatticeCanvas(controller: controller)),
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
  group('LatticeEdgeLayer', () {
    testWidgets('painter receives only visible edges', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
          _node('c', const Offset(600, 0)),
          _node('d', const Offset(5000, 5000)),
          _node('e', const Offset(5300, 5000)),
        ],
        initialEdges: <Edge>[
          _edge('e1', 'a', 'b'),
          _edge('e2', 'b', 'c'),
          _edge('e3', 'd', 'e'),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final LatticeEdgePainter painter = _edgePainter(tester);
      expect(painter.paths.keys, containsAll(<String>['e1', 'e2']));
      expect(painter.paths.keys, isNot(contains('e3')));
    });

    testWidgets('painter builds marker paths at both ends', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
        initialEdges: <Edge>[
          _edge('e', 'a', 'b').copyWith(
            markerStart: EdgeMarker.arrow,
            markerEnd: EdgeMarker.arrowClosed,
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final LatticeEdgePainter painter = _edgePainter(tester);
      final ({Path? start, Path? end}) markers = painter.markers['e']!;
      expect(markers.start, isNotNull);
      expect(markers.end, isNotNull);
      expect(markers.start!.getBounds().isEmpty, isFalse);
      expect(markers.end!.getBounds().isEmpty, isFalse);
    });

    testWidgets('animated edges paint in the animated painter only', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
        ],
        initialEdges: <Edge>[_edge('e', 'a', 'b').copyWith(animated: true)],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final LatticeEdgePainter staticPainter = _edgePainter(tester);
      expect(staticPainter.paths.containsKey('e'), isFalse);

      final LatticeAnimatedEdgePainter animatedPainter =
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey<String>('edgeLayerAnimated')),
                  )
                  .painter!
              as LatticeAnimatedEdgePainter;
      expect(animatedPainter.paths.containsKey('e'), isTrue);

      // The dash ticker repeats forever; never pumpAndSettle here.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('moving an unrelated node does not bump paint version', (
      tester,
    ) async {
      final Node a = _node('a', Offset.zero);
      final Node b = _node('b', const Offset(300, 0));
      final Node u = _node('u', const Offset(50, 400));
      final controller = LatticeController(
        initialNodes: <Node>[a, b, u],
        initialEdges: <Edge>[_edge('e1', 'a', 'b')],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final int before = controller.container.read(
        latticeEdgePaintVersionProvider,
      );
      controller.setNodes(<Node>[
        a,
        b,
        u.copyWith(position: const Offset(60, 410)),
      ]);
      await tester.pump();
      await tester.pump();

      final int after = controller.container.read(
        latticeEdgePaintVersionProvider,
      );
      expect(after, equals(before));
    });

    testWidgets(
      'edge with missing endpoint paints nothing and throws nothing',
      (tester) async {
        final controller = LatticeController(
          initialNodes: <Node>[
            _node('a', Offset.zero),
            _node('b', const Offset(300, 0)),
          ],
          initialEdges: <Edge>[
            _edge('e1', 'a', 'b'),
            _edge('eBad', 'a', 'missing'),
          ],
        );
        addTearDown(controller.dispose);

        await _pumpCanvas(tester, controller);

        expect(tester.takeException(), isNull);
        final LatticeEdgePainter painter = _edgePainter(tester);
        expect(painter.paths.keys, contains('e1'));
        expect(painter.paths.keys, isNot(contains('eBad')));
      },
    );

    testWidgets('equal-contents rebuild keeps the painter skippable', (
      tester,
    ) async {
      final Node a = _node('a', Offset.zero);
      final Node b = _node('b', const Offset(300, 0));
      final controller = LatticeController(
        initialNodes: <Node>[a, b],
        initialEdges: <Edge>[_edge('e1', 'a', 'b')],
      );
      addTearDown(controller.dispose);

      // Pump the edge layer in isolation (no node layer / Stack sibling):
      // with siblings, a Stack repaint would repaint the new delegate
      // anyway and mask the discarded-delegate behavior this pins.
      await tester.pumpWidget(
        MaterialApp(
          home: UncontrolledProviderScope(
            container: controller.container,
            child: const LatticeEdgeLayer(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final LatticeEdgePainter before = _edgePainter(tester);
      expect(before.paths.keys, contains('e1'));

      // Document write that is a no-op for the edge layer: adding an
      // edgeless node rebuilds the layer with equal painter contents, so
      // shouldRepaint is false and the new delegate never paints.
      // (A byte-equal setNodes write would not rebuild at all: Riverpod
      // dedupes == documents.)
      controller.setNodes(<Node>[a, b, _node('u', const Offset(50, 400))]);
      await tester.pump();
      await tester.pump();

      final LatticeEdgePainter after = _edgePainter(tester);
      expect(identical(after, before), isFalse);
      expect(after.shouldRepaint(before), isFalse);
      expect(after.paths.keys, contains('e1'));
    });
  });

  group('LatticeEdgeLayer paint batching', () {
    testWidgets('default edges paint as one batched path', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
          _node('c', const Offset(600, 0)),
          _node('d', const Offset(900, 0)),
        ],
        initialEdges: <Edge>[
          _edge('e1', 'a', 'b'),
          _edge('e2', 'b', 'c'),
          _edge('e3', 'c', 'd'),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final LatticeEdgePainter painter = _edgePainter(tester);
      final _CountingCanvas canvas = _CountingCanvas();
      painter.paint(canvas, const Size(800, 600));
      expect(painter.paths.keys, hasLength(3));
      expect(canvas.drawPathCalls, 1);
    });

    testWidgets('dashed edges paint individually beside the batch', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
          _node('c', const Offset(600, 0)),
        ],
        initialEdges: <Edge>[
          _edge('e1', 'a', 'b'),
          _edge('e2', 'b', 'c'),
          _edge('dash', 'a', 'c').copyWith(dash: const <double>[6, 2]),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final LatticeEdgePainter painter = _edgePainter(tester);
      final _CountingCanvas canvas = _CountingCanvas();
      painter.paint(canvas, const Size(800, 600));
      expect(canvas.drawPathCalls, 2);
    });

    testWidgets('selected edges batch apart from the default stroke', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
          _node('c', const Offset(600, 0)),
        ],
        initialEdges: <Edge>[_edge('e1', 'a', 'b'), _edge('e2', 'b', 'c')],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);
      controller.select(const <String>{}, const <String>{'e1'});
      await tester.pump();
      await tester.pump();

      final LatticeEdgePainter painter = _edgePainter(tester);
      final _CountingCanvas canvas = _CountingCanvas();
      painter.paint(canvas, const Size(800, 600));
      expect(canvas.drawPathCalls, 2);
    });

    testWidgets('dashed split is cached across paints and equal rebuilds', (
      tester,
    ) async {
      final Node a = _node('a', Offset.zero);
      final Node b = _node('b', const Offset(300, 0));
      final controller = LatticeController(
        initialNodes: <Node>[a, b],
        initialEdges: <Edge>[
          _edge('dash', 'a', 'b').copyWith(dash: const <double>[6, 2]),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final LatticeEdgePainter first = _edgePainter(tester);
      final _PathListCanvas firstPaint = _PathListCanvas();
      first.paint(firstPaint, const Size(800, 600));
      expect(firstPaint.paths, hasLength(1));
      final Path dashed = firstPaint.paths.single;

      // Camera-tick repaint on the same delegate must not re-split.
      final _PathListCanvas secondPaint = _PathListCanvas();
      first.paint(secondPaint, const Size(800, 600));
      expect(identical(secondPaint.paths.single, dashed), isTrue);

      // An equal rebuild (unrelated node added) reuses the cached split.
      controller.setNodes(<Node>[a, b, _node('u', const Offset(50, 400))]);
      await tester.pump();
      await tester.pump();

      final LatticeEdgePainter rebuilt = _edgePainter(tester);
      final _PathListCanvas rebuiltPaint = _PathListCanvas();
      rebuilt.paint(rebuiltPaint, const Size(800, 600));
      expect(identical(rebuiltPaint.paths.single, dashed), isTrue);
    });
  });

  group('LatticeEdgeLayer per-edge styles', () {
    testWidgets('painter receives resolved strokes', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
          _node('c', const Offset(0, 300)),
          _node('d', const Offset(300, 300)),
        ],
        initialEdges: <Edge>[
          _edge('plain', 'a', 'b'),
          _edge('styled', 'c', 'd').copyWith(
            color: const Color(0xFFFF0000),
            width: 3,
            dash: const <double>[6, 2],
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final EdgeStyle theme = LatticeTheme.light().resolvedEdge;
      final LatticeEdgePainter painter = _edgePainter(tester);
      final LatticeEdgeStroke plain = painter.strokes['plain']!;
      expect(plain.color, theme.color);
      expect(plain.width, theme.width);
      expect(plain.dash, isNull);
      final LatticeEdgeStroke styled = painter.strokes['styled']!;
      expect(styled.color, const Color(0xFFFF0000));
      expect(styled.width, 3);
      expect(styled.dash, const <double>[6, 2]);
    });

    testWidgets('selection recolors default edges, not styled ones', (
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
          _edge('plain', 'a', 'b'),
          _edge('styled', 'c', 'd').copyWith(color: const Color(0xFF00AA00)),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);
      controller.select(const <String>{}, const <String>{'plain', 'styled'});
      await tester.pump();
      await tester.pump();

      final EdgeStyle theme = LatticeTheme.light().resolvedEdge;
      final LatticeEdgePainter painter = _edgePainter(tester);
      expect(painter.strokes['plain']!.color, theme.selectedColor);
      expect(painter.strokes['plain']!.width, theme.selectedWidth);
      expect(painter.strokes['styled']!.color, const Color(0xFF00AA00));
    });

    testWidgets('markers scale with the per-edge width', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
          _node('c', const Offset(0, 300)),
          _node('d', const Offset(300, 300)),
        ],
        initialEdges: <Edge>[
          _edge('narrow', 'a', 'b').copyWith(markerEnd: EdgeMarker.arrowClosed),
          _edge(
            'wide',
            'c',
            'd',
          ).copyWith(markerEnd: EdgeMarker.arrowClosed, width: 6),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final LatticeEdgePainter painter = _edgePainter(tester);
      final Rect narrow = painter.markers['narrow']!.end!.getBounds();
      final Rect wide = painter.markers['wide']!.end!.getBounds();
      expect(wide.height, greaterThan(narrow.height));
    });

    testWidgets('marker color overrides the stroke, open arrows too', (
      tester,
    ) async {
      const Color markerColor = Color(0xFF123456);
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', Offset.zero),
          _node('b', const Offset(300, 0)),
          _node('c', const Offset(0, 300)),
          _node('d', const Offset(300, 300)),
        ],
        initialEdges: <Edge>[
          _edge('tinted', 'a', 'b').copyWith(
            color: const Color(0xFFFF0000),
            markerEnd: EdgeMarker.arrowClosed,
            markerColor: markerColor,
          ),
          _edge(
            'open',
            'c',
            'd',
          ).copyWith(markerEnd: EdgeMarker.arrow, markerColor: markerColor),
          _edge('plain', 'a', 'd').copyWith(markerEnd: EdgeMarker.arrowClosed),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final LatticeEdgePainter painter = _edgePainter(tester);
      final _PathColorCanvas canvas = _PathColorCanvas();
      painter.paint(canvas, const Size(800, 600));

      // Draw order: every stroked path first, then the marker paths, so
      // the two tinted markers carry [markerColor] and the untinted one
      // falls back to the theme stroke color. Paint stores channels as
      // float32, so compare ARGB ints, not Color instances.
      final List<Color> colors = canvas.colors;
      expect(
        colors.where((Color c) => c.toARGB32() == markerColor.toARGB32()),
        hasLength(2),
      );
      expect(
        colors.last.toARGB32(),
        LatticeTheme.light().resolvedEdge.color.toARGB32(),
      );
    });
  });
}

class _PathColorCanvas implements Canvas {
  final List<Color> colors = <Color>[];

  @override
  void drawPath(Path path, Paint paint) => colors.add(paint.color);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CountingCanvas implements Canvas {
  int drawPathCalls = 0;

  @override
  void drawPath(Path path, Paint paint) => drawPathCalls++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _PathListCanvas implements Canvas {
  final List<Path> paths = <Path>[];

  @override
  void drawPath(Path path, Paint paint) => paths.add(path);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
