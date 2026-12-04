import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

const Color _red = Color(0xFFFF0000);
const Color _green = Color(0xFF00AA00);
const Color _blue = Color(0xFF0000FF);
const Color _gold = Color(0xFFFFD700);

Node _node(String id, [Offset position = Offset.zero, bool resizable = false]) {
  return Node(
    id: id,
    type: 'default',
    position: position,
    resizable: resizable,
  );
}

Edge _edge(String id, String source, String target) {
  return Edge(
    id: id,
    source: Endpoint(nodeId: source),
    target: Endpoint(nodeId: target),
  );
}

/// Records every callback fire with its argument for count/arg parity.
class _Recorder {
  final List<Node> addedNodes = <Node>[];
  final List<Node> removedNodes = <Node>[];
  final List<Edge> addedEdges = <Edge>[];
  final List<Edge> removedEdges = <Edge>[];
  final List<Selection> selections = <Selection>[];
  final List<ViewportValue> viewports = <ViewportValue>[];
  final List<Edge> connects = <Edge>[];
  final List<LatticeController> inits = <LatticeController>[];

  LatticeCallbacks get callbacks => LatticeCallbacks(
    onNodesAdded: addedNodes.addAll,
    onNodesRemoved: removedNodes.addAll,
    onEdgesAdded: addedEdges.addAll,
    onEdgesRemoved: removedEdges.addAll,
    onSelectionChange: selections.add,
    onViewportChange: viewports.add,
    onConnect: connects.add,
    onInit: inits.add,
  );

  int get total =>
      addedNodes.length +
      removedNodes.length +
      addedEdges.length +
      removedEdges.length +
      selections.length +
      viewports.length +
      connects.length +
      inits.length;

  /// Clears every recorded fire (keeps the recorder attached).
  void clear() {
    addedNodes.clear();
    removedNodes.clear();
    addedEdges.clear();
    removedEdges.clear();
    selections.clear();
    viewports.clear();
    connects.clear();
    inits.clear();
  }
}

bool _hasBodyColor(WidgetTester tester, Color color) {
  return tester.widgetList<Container>(find.byType(Container)).any((
    Container container,
  ) {
    final Decoration? decoration = container.decoration;
    return decoration is BoxDecoration && decoration.color == color;
  });
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller, {
  LatticeTheme? theme,
  LatticeCallbacks? callbacks,
  List<Widget> overlays = const <Widget>[],
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(
        controller: controller,
        theme: theme,
        callbacks: callbacks,
        overlays: overlays,
      ),
    ),
  );
  // Flush post-frame callbacks (pane-size publish + forced cull refresh).
  await tester.pump();
}

void main() {
  group('LatticeTheme value class', () {
    test('partial merge keeps base values for every unset component', () {
      final LatticeTheme base = LatticeTheme.light();
      final LatticeTheme merged = base.merge(
        LatticeTheme(
          node: const NodeStyle(
            background: _red,
            border: _green,
            selectedBorder: _blue,
          ),
        ),
      );

      expect(merged.node!.background, equals(_red));
      expect(merged.node!.border, equals(_green));
      expect(merged.node!.selectedBorder, equals(_blue));
      // Unset overlay components never reset the base.
      expect(merged.edge, equals(base.edge));
      expect(merged.handle, equals(base.handle));
      expect(merged.background, equals(base.background));
      expect(merged.minimap, equals(base.minimap));
      expect(merged.selection, equals(base.selection));
      expect(merged.connection, equals(base.connection));
      expect(merged.label, equals(base.label));

      // A second layer over the merged theme still keeps untouched fields.
      final LatticeTheme twice = merged.merge(
        LatticeTheme(edge: const EdgeStyle(color: _gold)),
      );
      expect(twice.node!.background, equals(_red));
      expect(twice.edge!.color, equals(_gold));
      expect(twice.edge!.selectedColor, equals(base.edge!.selectedColor));

      // Null overlay is a no-op.
      expect(base.merge(null), equals(base));
    });

    test('light and dark define every component; unset resolves to light', () {
      for (final LatticeTheme theme in <LatticeTheme>[
        LatticeTheme.light(),
        LatticeTheme.dark(),
      ]) {
        expect(theme.node, isNotNull);
        expect(theme.edge, isNotNull);
        expect(theme.handle, isNotNull);
        expect(theme.background, isNotNull);
        expect(theme.minimap, isNotNull);
        expect(theme.selection, isNotNull);
        expect(theme.connection, isNotNull);
        expect(theme.label, isNotNull);
      }
      expect(LatticeTheme.light() == LatticeTheme.dark(), isFalse);

      final LatticeTheme empty = const LatticeTheme();
      expect(
        empty.resolvedNode.background,
        equals(LatticeTheme.light().node!.background),
      );
      expect(
        empty.resolvedEdge.color,
        equals(LatticeTheme.light().edge!.color),
      );
      expect(
        empty.resolvedBackground.dotColor,
        equals(LatticeTheme.light().background!.dotColor),
      );
      expect(
        empty.resolvedLabel.background,
        equals(LatticeTheme.light().label!.background),
      );
    });

    test('edge label style merges partially and resolves to light', () {
      final LatticeTheme light = LatticeTheme.light();
      expect(light.label!.background, equals(const Color(0xFFFFFFFF)));
      expect(light.label!.border, equals(const Color(0xFFE5E7EB)));
      expect(light.label!.textStyle.color, equals(const Color(0xFF1A192B)));
      expect(light.label!.borderRadius, equals(4));
      expect(
        light.label!.padding,
        equals(const EdgeInsets.symmetric(horizontal: 6, vertical: 2)),
      );

      final LatticeTheme dark = LatticeTheme.dark();
      expect(dark.label!.background, equals(const Color(0xFF1E1E1E)));
      expect(dark.label!.border, equals(const Color(0xFF3C3C3C)));
      expect(dark.label!.textStyle.color, equals(const Color(0xFFF8F8F8)));

      const EdgeLabelStyle custom = EdgeLabelStyle(
        textStyle: TextStyle(color: _green),
        background: _red,
        border: _blue,
        borderRadius: 8,
      );
      final LatticeTheme merged = light.merge(
        const LatticeTheme(label: custom),
      );
      expect(merged.label, equals(custom));
      expect(merged.resolvedLabel, equals(custom));
      expect(merged.resolvedLabel.textStyle.color, equals(_green));
    });

    test('preset palettes follow conventional light/dark defaults', () {
      final LatticeTheme light = LatticeTheme.light();
      expect(light.node!.background, equals(const Color(0xFFFFFFFF)));
      expect(light.node!.border, equals(const Color(0xFF1A192B)));
      expect(light.node!.borderRadius, equals(3));
      expect(light.node!.selectedBorder, equals(const Color(0xFF1A192B)));
      expect(light.node!.selectedBorderWidth, equals(1.5));
      expect(light.edge!.color, equals(const Color(0xFFB1B1B7)));
      expect(light.edge!.width, equals(1));
      expect(light.edge!.selectedColor, equals(const Color(0xFF555555)));
      expect(light.handle!.fill, equals(const Color(0xFF1A192B)));
      expect(light.handle!.border, equals(const Color(0xFFFFFFFF)));
      expect(light.handle!.size, equals(6));
      expect(light.background!.dotColor, equals(const Color(0xFF91919A)));
      expect(light.background!.lineColor, equals(const Color(0xFFEEEEEE)));
      expect(light.minimap!.background, equals(const Color(0xFFFFFFFF)));
      expect(light.minimap!.node, equals(const Color(0xFFE2E2E2)));
      expect(light.selection!.stroke, equals(const Color(0xCC0059DC)));
      expect(light.connection!.color, equals(const Color(0xFFB1B1B7)));

      final LatticeTheme dark = LatticeTheme.dark();
      expect(dark.node!.background, equals(const Color(0xFF1E1E1E)));
      expect(dark.node!.border, equals(const Color(0xFF3C3C3C)));
      expect(dark.node!.borderRadius, equals(3));
      expect(dark.node!.selectedBorder, equals(const Color(0xFF999999)));
      expect(dark.node!.selectedBorderWidth, equals(1.5));
      expect(dark.edge!.color, equals(const Color(0xFF3E3E3E)));
      expect(dark.edge!.width, equals(1));
      expect(dark.edge!.selectedColor, equals(const Color(0xFF727272)));
      expect(dark.handle!.fill, equals(const Color(0xFFBEBEBE)));
      expect(dark.handle!.border, equals(const Color(0xFF1E1E1E)));
      expect(dark.handle!.size, equals(6));
      expect(dark.background!.dotColor, equals(const Color(0xFF555555)));
      expect(dark.background!.lineColor, equals(const Color(0xFF333333)));
      expect(dark.minimap!.background, equals(const Color(0xFF141414)));
      expect(dark.minimap!.node, equals(const Color(0xFF2B2B2B)));
      expect(dark.selection!.stroke, equals(const Color(0xCCC8C8DC)));
      expect(dark.connection!.color, equals(const Color(0xFFB1B1B7)));
    });

    test('component styles are value classes', () {
      expect(
        const NodeStyle(
          background: _red,
          border: _green,
          selectedBorder: _blue,
        ),
        equals(
          const NodeStyle(
            background: _red,
            border: _green,
            selectedBorder: _blue,
          ),
        ),
      );
      expect(
        const HandleStyle(fill: _red, border: _green),
        isNot(equals(const HandleStyle(fill: _green, border: _red))),
      );
      expect(
        const BackgroundStyle(
          dotColor: _red,
          lineColor: _green,
          dotRadius: 2,
        ).hashCode,
        equals(
          const BackgroundStyle(
            dotColor: _red,
            lineColor: _green,
            dotRadius: 2,
          ).hashCode,
        ),
      );
    });
  });

  group('theme reaches widgets', () {
    testWidgets('canvas theme paints the default node body', (tester) async {
      final controller = LatticeController(initialNodes: <Node>[_node('a')]);
      addTearDown(controller.dispose);

      const LatticeTheme theme = LatticeTheme(
        node: NodeStyle(
          background: _red,
          border: _green,
          selectedBorder: _blue,
        ),
      );
      await _pumpCanvas(tester, controller, theme: theme);

      expect(_hasBodyColor(tester, _red), isTrue);
      expect(_hasBodyColor(tester, Colors.white), isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('standalone node layer without a scope falls back to light', (
      tester,
    ) async {
      final controller = LatticeController(initialNodes: <Node>[_node('a')]);
      addTearDown(controller.dispose);
      // The layer is mounted without a canvas, so publish the pane size the
      // canvas would normally provide and force the first cull pass the
      // canvas would normally schedule.
      controller.container
          .read(latticePaneSizeProvider.notifier)
          .set(const Size(800, 600));

      await tester.pumpWidget(
        MaterialApp(
          home: UncontrolledProviderScope(
            container: controller.container,
            child: const SizedBox(
              width: 800,
              height: 600,
              child: LatticeNodeLayer(),
            ),
          ),
        ),
      );
      controller.container.read(latticeCullProvider.notifier).refresh();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(_hasBodyColor(tester, Colors.white), isTrue);
      expect(_hasBodyColor(tester, _red), isFalse);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('theme scope exposes the canvas theme and asks when missing', (
      tester,
    ) async {
      final controller = LatticeController();
      addTearDown(controller.dispose);

      LatticeTheme? seen;
      LatticeTheme? missing;
      await _pumpCanvas(
        tester,
        controller,
        theme: const LatticeTheme(),
        overlays: <Widget>[
          Builder(
            builder: (BuildContext context) {
              seen = LatticeThemeScope.of(context);
              missing = LatticeThemeScope.maybeOf(context);
              return const SizedBox();
            },
          ),
        ],
      );
      expect(seen, equals(const LatticeTheme()));
      expect(missing, equals(const LatticeTheme()));

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) {
              missing = LatticeThemeScope.maybeOf(context);
              LatticeThemeScope.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(missing, isNull);
      expect(tester.takeException(), isA<AssertionError>());
    });

    testWidgets('custom edge style from the theme reaches the painter', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a'), _node('b', const Offset(300, 0))],
        initialEdges: <Edge>[_edge('e1', 'a', 'b')],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        theme: const LatticeTheme(
          edge: EdgeStyle(color: _green, selectedColor: _gold),
        ),
      );

      final LatticeEdgePainter painter =
          tester
                  .widgetList<CustomPaint>(find.byType(CustomPaint))
                  .firstWhere(
                    (CustomPaint w) => w.painter is LatticeEdgePainter,
                  )
                  .painter!
              as LatticeEdgePainter;
      expect(painter.style.color, equals(_green));
      expect(painter.style.selectedColor, equals(_gold));

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('explicit edge layer style wins over the theme', (
      tester,
    ) async {
      final controller = LatticeController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: UncontrolledProviderScope(
            container: controller.container,
            child: const LatticeThemeScope(
              theme: LatticeTheme(edge: EdgeStyle(color: _green)),
              child: SizedBox.expand(
                child: LatticeEdgeLayer(style: EdgeStyle(color: _gold)),
              ),
            ),
          ),
        ),
      );

      final LatticeEdgePainter painter =
          tester
                  .widgetList<CustomPaint>(find.byType(CustomPaint))
                  .firstWhere(
                    (CustomPaint w) => w.painter is LatticeEdgePainter,
                  )
                  .painter!
              as LatticeEdgePainter;
      expect(painter.style.color, equals(_gold));
    });

    testWidgets('default label pill paints from the theme', (tester) async {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a'), _node('b', const Offset(300, 0))],
        initialEdges: <Edge>[_edge('e1', 'a', 'b').copyWith(label: 'yes')],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        theme: const LatticeTheme(
          label: EdgeLabelStyle(
            textStyle: TextStyle(color: _green),
            background: _red,
            border: _blue,
          ),
        ),
      );

      final Text text = tester.widget<Text>(find.text('yes'));
      expect(text.style?.color, equals(_green));
      final DecoratedBox box = tester.widget<DecoratedBox>(
        find
            .ancestor(of: find.text('yes'), matching: find.byType(DecoratedBox))
            .first,
      );
      final BoxDecoration decoration = box.decoration as BoxDecoration;
      expect(decoration.color, equals(_red));
      expect((decoration.border! as Border).top.color, equals(_blue));

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('handle dots and background neutrals come from the theme', (
      tester,
    ) async {
      const Node nodeWithHandle = Node(
        id: 'a',
        type: 'custom',
        position: Offset(100, 100),
        handles: <String, Handle>{
          'out': Handle(
            id: 'out',
            type: HandleType.source,
            position: Offset(77, 38),
          ),
        },
      );
      final controller = LatticeController(
        initialNodes: <Node>[nodeWithHandle],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(
        tester,
        controller,
        theme: const LatticeTheme(
          handle: HandleStyle(fill: _green, border: _gold, size: 12),
          background: BackgroundStyle(
            dotColor: _red,
            lineColor: _blue,
            dotRadius: 3,
          ),
        ),
        overlays: const <Widget>[Background()],
      );

      expect(_hasBodyColor(tester, _green), isTrue);

      final CustomPaint background = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .firstWhere((CustomPaint w) => w.painter is LatticeBackgroundPainter);
      final LatticeBackgroundPainter painter =
          background.painter! as LatticeBackgroundPainter;
      expect(painter.dotColor, equals(_red));
      expect(painter.lineColor, equals(_blue));
      expect(painter.dotRadius, equals(3));
      expect(painter.style, equals(BackgroundPattern.dots));

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });

  group('LatticeOptions additions', () {
    test('new fields round-trip through copyWith and equality', () {
      const LatticeOptions base = LatticeOptions();
      expect(base.resizeMinSize, equals(40));
      expect(base.resizeMaxSize, equals(2000));
      expect(base.interactive, isTrue);
      expect(base.fitViewOnInit, isFalse);
      expect(base.pinchToZoom, isTrue);

      final LatticeOptions tuned = base.copyWith(
        resizeMinSize: 80,
        resizeMaxSize: 900,
        interactive: false,
        fitViewOnInit: true,
        pinchToZoom: false,
      );
      expect(tuned.resizeMinSize, equals(80));
      expect(tuned.resizeMaxSize, equals(900));
      expect(tuned.interactive, isFalse);
      expect(tuned.fitViewOnInit, isTrue);
      expect(tuned.pinchToZoom, isFalse);
      expect(tuned, isNot(equals(base)));
      expect(
        tuned,
        equals(
          const LatticeOptions(
            resizeMinSize: 80,
            resizeMaxSize: 900,
            interactive: false,
            fitViewOnInit: true,
            pinchToZoom: false,
          ),
        ),
      );
    });

    testWidgets('resize clamps to options.resizeMinSize/resizeMaxSize', (
      tester,
    ) async {
      final controller = LatticeController(
        options: const LatticeOptions(resizeMinSize: 100, resizeMaxSize: 300),
        initialNodes: <Node>[_node('a', Offset.zero, true)],
      );
      addTearDown(controller.dispose);

      controller.beginResize('a', ResizeHandle.bottomRight);
      controller.updateResize(const Offset(1000, 1000));
      controller.endResize();

      expect(
        controller.document.nodes['a']!.size,
        equals(const Size(300, 300)),
      );

      controller.beginResize('a', ResizeHandle.bottomRight);
      controller.updateResize(const Offset(-1000, -1000));
      controller.endResize();

      expect(
        controller.document.nodes['a']!.size,
        equals(const Size(100, 100)),
      );
    });

    testWidgets('fitViewOnInit fits content after the first layout', (
      tester,
    ) async {
      final controller = LatticeController(
        options: const LatticeOptions(fitViewOnInit: true),
        initialNodes: <Node>[
          _node('a', const Offset(200, 150)),
          _node('b', const Offset(400, 300)),
        ],
      );
      addTearDown(controller.dispose);

      final Matrix4 before = controller.container.read(latticeCameraProvider);
      await _pumpCanvas(tester, controller);
      await tester.pump();

      final Matrix4 after = controller.container.read(latticeCameraProvider);
      expect(after, isNot(equals(before)));
      expect(ViewportValue.fromMatrix(after).zoom, greaterThan(0));
      // The document viewport is untouched: fit writes the camera only.
      expect(controller.document.viewport, equals(const ViewportValue()));

      // Flush the camera settle timer so no fake-async timer is pending
      // at teardown.
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('fitViewOnInit never runs when a defaultViewport is set', (
      tester,
    ) async {
      final controller = LatticeController(
        options: const LatticeOptions(
          fitViewOnInit: true,
          defaultViewport: ViewportValue(offset: Offset(11, 22), zoom: 2),
        ),
        initialNodes: <Node>[_node('a', const Offset(300, 200))],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);
      await tester.pump();

      // A defaultViewport is adopted as the camera at mount, so
      // fitViewOnInit is skipped.
      expect(
        controller.container.read(latticeCameraProvider),
        equals(const ViewportValue(offset: Offset(11, 22), zoom: 2).toMatrix()),
      );
      expect(
        controller.document.viewport,
        equals(const ViewportValue(offset: Offset(11, 22), zoom: 2)),
      );

      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('interactive:false blocks drags and camera verbs, keeps taps', (
      tester,
    ) async {
      final controller = LatticeController(
        options: const LatticeOptions(interactive: false),
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
      );
      addTearDown(controller.dispose);

      final _Recorder recorder = _Recorder();
      controller.attachCallbacks(recorder.callbacks);

      await _pumpCanvas(tester, controller);

      final Matrix4 cameraBefore = controller.container.read(
        latticeCameraProvider,
      );
      controller.zoomIn();
      controller.zoomOut();
      controller.fitView();
      expect(
        controller.container.read(latticeCameraProvider),
        equals(cameraBefore),
      );

      final gesture = await tester.startGesture(const Offset(150, 120));
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);
      await gesture.up();
      await tester.pump();

      expect(
        controller.document.nodes['a']!.position,
        equals(const Offset(100, 100)),
      );
      // Nothing fired for the blocked drag (the canvas' onInit is the only
      // fire allowed for a controller whose callbacks were pre-attached).
      expect(recorder.addedNodes, isEmpty);
      expect(recorder.removedNodes, isEmpty);
      expect(recorder.addedEdges, isEmpty);
      expect(recorder.removedEdges, isEmpty);
      expect(recorder.selections, isEmpty);
      expect(recorder.viewports, isEmpty);
      expect(recorder.connects, isEmpty);

      await tester.tapAt(const Offset(150, 120));
      await tester.pump();
      expect(
        controller.container.read(latticeSelectionProvider).nodes,
        equals(<String>{'a'}),
      );
      expect(recorder.selections, hasLength(1));

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });

  group('LatticeCallbacks', () {
    test('add/remove verbs fire once with the committed objects', () {
      final controller = LatticeController();
      final _Recorder recorder = _Recorder();
      controller.attachCallbacks(recorder.callbacks);
      addTearDown(controller.dispose);

      var notifications = 0;
      controller.addListener(() => notifications++);

      final Node a = _node('a');
      controller.addNode(a);
      expect(recorder.addedNodes, equals(<Node>[a]));
      expect(notifications, equals(1));

      // No-op verb (equal document): no notify, no callback.
      controller.addNode(a);
      expect(recorder.addedNodes, hasLength(1));
      expect(notifications, equals(1));

      final Edge e = _edge('e1', 'a', 'a');
      controller.addEdge(e);
      expect(recorder.addedEdges, equals(<Edge>[e]));
      expect(notifications, equals(2));

      controller.removeNodes(<String>{'a'});
      expect(recorder.removedNodes, equals(<Node>[a]));
      expect(notifications, equals(3));
      // No-op remove: no callback.
      controller.removeNodes(<String>{'a'});
      expect(recorder.removedNodes, hasLength(1));

      controller.addEdge(e);
      controller.removeEdges(<String>{'e1'});
      expect(recorder.removedEdges, equals(<Edge>[e]));

      // deleteElements reports the cascade-removed objects.
      final Node parent = _node('p');
      final Node child = _node('c').copyWith(parentId: 'p');
      controller.addNode(parent);
      controller.addNode(child);
      controller.addEdge(_edge('e2', 'p', 'c'));
      recorder.addedNodes.clear();
      recorder.addedEdges.clear();
      recorder.removedNodes.clear();
      recorder.removedEdges.clear();
      controller.deleteElements(nodeIds: <String>{'p'});
      expect(
        recorder.removedNodes.map((Node n) => n.id).toSet(),
        equals(<String>{'p', 'c'}),
      );
      expect(
        recorder.removedEdges.map((Edge edge) => edge.id),
        equals(<String>['e2']),
      );
    });

    test('selection verbs fire once per actual change and never twice', () {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a'), _node('b')],
      );
      final _Recorder recorder = _Recorder();
      controller.attachCallbacks(recorder.callbacks);
      addTearDown(controller.dispose);

      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.select(<String>{'a'});
      expect(recorder.selections, hasLength(1));
      expect(recorder.selections.single.nodes, equals(<String>{'a'}));

      controller.select(<String>{'a'});
      expect(recorder.selections, hasLength(1));

      controller.selectAll();
      expect(recorder.selections, hasLength(2));
      expect(recorder.selections.last.nodes, equals(<String>{'a', 'b'}));

      controller.deselectAll();
      expect(recorder.selections, hasLength(3));
      expect(recorder.selections.last.isEmpty, isTrue);

      controller.deselectAll();
      expect(recorder.selections, hasLength(3));

      // Selection is session-only: controller listeners never fired.
      expect(notifications, equals(0));
    });

    test('taps and marquees route through the selection callback', () {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
      );
      final _Recorder recorder = _Recorder();
      controller.attachCallbacks(recorder.callbacks);
      addTearDown(controller.dispose);

      controller.tapAt(const Offset(150, 120));
      expect(recorder.selections, hasLength(1));
      expect(recorder.selections.single.nodes, equals(<String>{'a'}));

      controller.tapAt(const Offset(700, 500));
      expect(recorder.selections, hasLength(2));
      expect(recorder.selections.last.isEmpty, isTrue);

      controller.beginMarquee(const Offset(0, 0));
      controller.updateMarquee(const Offset(400, 400));
      controller.endMarquee();
      expect(recorder.selections, hasLength(3));
      expect(recorder.selections.last.nodes, equals(<String>{'a'}));
    });

    test('connect fires onEdgesAdded then onConnect exactly once', () {
      final controller = LatticeController(
        initialNodes: <Node>[
          const Node(
            id: 'a',
            type: 'custom',
            position: Offset(100, 100),
            handles: <String, Handle>{
              'out': Handle(
                id: 'out',
                type: HandleType.source,
                position: Offset(77, 38),
              ),
            },
          ),
          const Node(
            id: 'b',
            type: 'custom',
            position: Offset(400, 300),
            handles: <String, Handle>{
              'in': Handle(
                id: 'in',
                type: HandleType.target,
                position: Offset(77, -3),
              ),
            },
          ),
        ],
      );
      final _Recorder recorder = _Recorder();
      controller.attachCallbacks(recorder.callbacks);
      addTearDown(controller.dispose);

      controller.beginConnect(const Endpoint(nodeId: 'a', handleId: 'out'));
      controller.endConnect(const Endpoint(nodeId: 'b', handleId: 'in'));

      expect(recorder.addedEdges, hasLength(1));
      expect(recorder.connects, hasLength(1));
      expect(recorder.connects.single, same(recorder.addedEdges.single));
      expect(recorder.addedEdges.single.id, startsWith('edge_'));

      // Cancel/invalid sessions fire nothing.
      controller.beginConnect(const Endpoint(nodeId: 'a', handleId: 'out'));
      controller.endConnect(null);
      expect(recorder.connects, hasLength(1));
      expect(recorder.addedEdges, hasLength(1));
    });

    test('viewport callback fires on saveViewport only', () {
      final controller = LatticeController();
      final _Recorder recorder = _Recorder();
      controller.attachCallbacks(recorder.callbacks);
      addTearDown(controller.dispose);

      final LatticeCameraController camera = controller.container.read(
        latticeCameraProvider.notifier,
      );
      camera.panBy(const Offset(30, 40));
      camera.zoomBy(1.5);
      expect(recorder.viewports, isEmpty);

      controller.saveViewport();
      expect(recorder.viewports, hasLength(1));
      expect(recorder.viewports.single, equals(camera.viewport));
      expect(controller.document.viewport, equals(camera.viewport));

      // No document change: no callback.
      controller.saveViewport();
      expect(recorder.viewports, hasLength(1));
    });

    test('session-only ticks and move commits fire no callbacks', () {
      final controller = LatticeController(
        initialNodes: <Node>[_node('a', const Offset(100, 100))],
      );
      final _Recorder recorder = _Recorder();
      controller.attachCallbacks(recorder.callbacks);
      addTearDown(controller.dispose);

      var notifications = 0;
      controller.addListener(() => notifications++);

      // Seed the selection so drag start does not auto-select (which IS a
      // selection change) and inflate the count.
      controller.select(<String>{'a'});
      recorder.clear();

      controller.beginNodeDrag('a');
      controller.updateNodeDrag(const Offset(50, 0));
      expect(recorder.total, equals(0));

      controller.endNodeDrag();
      // The move committed (one document notification) but no hook covers
      // moves: LatticeCallbacks has no changed/moved callback.
      expect(notifications, equals(1));
      expect(recorder.total, equals(0));
    });

    testWidgets('canvas attaches callbacks and fires onInit once post-frame', (
      tester,
    ) async {
      final controller = LatticeController();
      addTearDown(controller.dispose);

      final _Recorder recorder = _Recorder();
      await _pumpCanvas(tester, controller, callbacks: recorder.callbacks);
      await tester.pump();

      expect(recorder.inits, hasLength(1));
      expect(recorder.inits.single, same(controller));

      await tester.pump();
      expect(recorder.inits, hasLength(1));

      controller.addNode(_node('a'));
      expect(recorder.addedNodes, hasLength(1));
      expect(recorder.total, equals(2));

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
