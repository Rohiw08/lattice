import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

/// Node 'a' occupies flow rect (100,100)-(260,144); node 'b' sits at
/// (400,300)-(560,344). Default 800x600 surface, identity camera, app
/// origin at (0,0), so screen == flow and local == global positions.
Node _node(String id, Offset position, {bool resizable = false}) {
  return Node(
    id: id,
    type: 'default',
    position: position,
    resizable: resizable,
  );
}

LatticeController _seededController({
  bool resizable = false,
  List<Edge> edges = const <Edge>[],
}) {
  return LatticeController(
    initialNodes: <Node>[
      _node('a', const Offset(100, 100), resizable: resizable),
      _node('b', const Offset(400, 300)),
    ],
    initialEdges: edges,
  );
}

Edge _abEdge({String id = 'e', bool? selectable}) {
  return Edge(
    id: id,
    source: const Endpoint(nodeId: 'a'),
    target: const Endpoint(nodeId: 'b'),
    selectable: selectable,
  );
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller, {
  LatticeCallbacks? callbacks,
  LatticeTheme? theme,
  Map<String, NodeBuilder> nodeBuilders = const <String, NodeBuilder>{},
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(
        controller: controller,
        callbacks: callbacks,
        theme: theme,
        nodeBuilders: nodeBuilders,
      ),
    ),
  );
  // Flush post-frame callbacks (pane-size publish + forced cull refresh).
  await tester.pump();
}

MouseCursor _cursor(WidgetTester tester) {
  return tester
      .widget<MouseRegion>(
        find.byKey(const ValueKey<String>('latticeCursorRegion')),
      )
      .cursor;
}

/// Moves a fresh mouse pointer to [position] and pumps the cursor rebuild.
Future<TestPointer> _hover(WidgetTester tester, Offset position) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(position));
  await tester.pump();
  return pointer;
}

/// A mouse press+release or drag with the secondary button.
Future<void> _secondaryClick(
  WidgetTester tester,
  Offset position, {
  Offset delta = Offset.zero,
}) async {
  final TestGesture gesture = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await gesture.addPointer(location: position);
  await gesture.down(position);
  if (delta != Offset.zero) await gesture.moveTo(position + delta);
  await gesture.up();
  await tester.pump();
  await gesture.removePointer();
}

void main() {
  group('double tap', () {
    testWidgets(
      'second tap on the same node fires after the selection update',
      (tester) async {
        final controller = _seededController();
        addTearDown(controller.dispose);
        final List<String> order = <String>[];
        final List<TapDetails> doubles = <TapDetails>[];
        controller.container.listen<Selection>(
          latticeSelectionProvider,
          (_, _) => order.add('selection'),
        );
        await _pumpCanvas(
          tester,
          controller,
          callbacks: LatticeCallbacks(
            onDoubleTap: (TapDetails details) {
              order.add('doubleTap');
              doubles.add(details);
            },
          ),
        );

        await tester.tapAt(const Offset(480, 320));
        await tester.pump();
        // Single taps stay immediate: selection lands before the window closes.
        expect(
          controller.container.read(latticeSelectionProvider).nodes,
          equals(<String>{'b'}),
        );
        expect(doubles, isEmpty);

        await tester.tapAt(const Offset(480, 320));
        await tester.pump();

        expect(doubles, hasLength(1));
        expect(order, equals(<String>['selection', 'doubleTap']));
        final TapDetails details = doubles.single;
        expect(details.target, TapTarget.node);
        expect(details.nodeId, equals('b'));
        expect(details.handleId, isNull);
        expect(details.edgeId, isNull);
        expect(details.globalPosition, equals(const Offset(480, 320)));
        expect(details.localPosition, equals(const Offset(480, 320)));
        expect(details.flowPosition, equals(const Offset(480, 320)));
      },
    );

    testWidgets('taps beyond the 20px slop or 300ms window never pair', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      final List<TapDetails> doubles = <TapDetails>[];
      await _pumpCanvas(
        tester,
        controller,
        callbacks: LatticeCallbacks(onDoubleTap: doubles.add),
      );

      // Both taps hit node 'a' but are 140px apart.
      await tester.tapAt(const Offset(110, 110));
      await tester.pump();
      await tester.tapAt(const Offset(250, 140));
      await tester.pump();
      expect(doubles, isEmpty);

      // Same spot, but the pair window expired.
      await tester.pump(const Duration(milliseconds: 301));
      await tester.tapAt(const Offset(150, 120));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 301));
      await tester.tapAt(const Offset(150, 120));
      await tester.pump();
      expect(doubles, isEmpty);
    });

    testWidgets('double tap on the pane reports the pane target', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      final List<TapDetails> doubles = <TapDetails>[];
      await _pumpCanvas(
        tester,
        controller,
        callbacks: LatticeCallbacks(onDoubleTap: doubles.add),
      );

      await tester.tapAt(const Offset(700, 500));
      await tester.pump();
      await tester.tapAt(const Offset(700, 500));
      await tester.pump();

      expect(doubles, hasLength(1));
      expect(doubles.single.target, TapTarget.pane);
      expect(doubles.single.nodeId, isNull);
      expect(doubles.single.edgeId, isNull);
      expect(doubles.single.handleId, isNull);
    });

    testWidgets('double tap on an edge reports the edge target', (
      tester,
    ) async {
      final controller = _seededController(edges: <Edge>[_abEdge()]);
      addTearDown(controller.dispose);
      final List<TapDetails> doubles = <TapDetails>[];
      await _pumpCanvas(
        tester,
        controller,
        callbacks: LatticeCallbacks(onDoubleTap: doubles.add),
      );

      // Midpoint of the default bezier between the right/left anchors.
      await tester.tapAt(const Offset(330, 222));
      await tester.pump();
      await tester.tapAt(const Offset(330, 222));
      await tester.pump();

      expect(doubles, hasLength(1));
      expect(doubles.single.target, TapTarget.edge);
      expect(doubles.single.edgeId, equals('e'));
      expect(
        controller.container.read(latticeSelectionProvider).edges,
        equals(<String>{'e'}),
      );
    });
  });

  group('context menu', () {
    testWidgets(
      'secondary click on a node fires once on release, no selection',
      (tester) async {
        final controller = _seededController();
        addTearDown(controller.dispose);
        final List<TapDetails> menus = <TapDetails>[];
        await _pumpCanvas(
          tester,
          controller,
          callbacks: LatticeCallbacks(onContextMenu: menus.add),
        );

        final TestGesture gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.addPointer(location: const Offset(150, 120));
        await gesture.down(const Offset(150, 120));
        await tester.pump();
        expect(menus, isEmpty);

        await gesture.up();
        await tester.pump();
        await gesture.removePointer();

        expect(menus, hasLength(1));
        final TapDetails details = menus.single;
        expect(details.target, TapTarget.node);
        expect(details.nodeId, equals('a'));
        expect(details.globalPosition, equals(const Offset(150, 120)));
        expect(details.flowPosition, equals(const Offset(150, 120)));
        expect(
          controller.container.read(latticeSelectionProvider).isEmpty,
          isTrue,
        );
      },
    );

    testWidgets('secondary drag pans and never fires', (tester) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      final List<TapDetails> menus = <TapDetails>[];
      await _pumpCanvas(
        tester,
        controller,
        callbacks: LatticeCallbacks(onContextMenu: menus.add),
      );

      await _secondaryClick(
        tester,
        const Offset(400, 300),
        delta: const Offset(50, 30),
      );

      final Matrix4 camera = controller.container.read(latticeCameraProvider);
      expect(camera.storage[12], closeTo(50, 1e-9));
      expect(camera.storage[13], closeTo(30, 1e-9));
      expect(menus, isEmpty);
      await tester.pump(const Duration(milliseconds: 150));
    });

    testWidgets('secondary click on the pane reports the pane target', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      final List<TapDetails> menus = <TapDetails>[];
      await _pumpCanvas(
        tester,
        controller,
        callbacks: LatticeCallbacks(onContextMenu: menus.add),
      );

      await _secondaryClick(tester, const Offset(700, 500));

      expect(menus, hasLength(1));
      expect(menus.single.target, TapTarget.pane);
      expect(menus.single.nodeId, isNull);
    });

    testWidgets('secondary click on a handle reports the handle', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      final List<TapDetails> menus = <TapDetails>[];
      await _pumpCanvas(
        tester,
        controller,
        callbacks: LatticeCallbacks(onContextMenu: menus.add),
      );

      await _secondaryClick(tester, const Offset(180, 147));

      expect(menus, hasLength(1));
      expect(menus.single.target, TapTarget.handle);
      expect(menus.single.nodeId, equals('a'));
      expect(menus.single.handleId, equals('source'));
    });

    testWidgets('secondary click targets an unselectable edge', (tester) async {
      final controller = _seededController(
        edges: <Edge>[_abEdge(selectable: false)],
      );
      addTearDown(controller.dispose);
      final List<TapDetails> menus = <TapDetails>[];
      await _pumpCanvas(
        tester,
        controller,
        callbacks: LatticeCallbacks(onContextMenu: menus.add),
      );

      await _secondaryClick(tester, const Offset(330, 222));

      expect(menus, hasLength(1));
      expect(menus.single.target, TapTarget.edge);
      expect(menus.single.edgeId, equals('e'));
      // Selection taps keep skipping it.
      expect(
        controller.container.read(latticeSelectionProvider).isEmpty,
        isTrue,
      );
    });

    testWidgets('pan-blocked region swallows the secondary click', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      final List<TapDetails> menus = <TapDetails>[];
      await _pumpCanvas(
        tester,
        controller,
        callbacks: LatticeCallbacks(onContextMenu: menus.add),
        nodeBuilders: <String, NodeBuilder>{
          'default': (BuildContext context, Node node, bool selected) {
            return Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 100,
                height: 50,
                child: NoPan(child: SizedBox.expand()),
              ),
            );
          },
        },
      );

      await _secondaryClick(tester, const Offset(150, 125));
      expect(menus, isEmpty);
      expect(
        controller.container.read(latticeCameraProvider).storage[12],
        closeTo(0, 1e-9),
      );

      // A click over a node outside the region still fires. The builder
      // applies to every node, so click 'b' past its own leading region.
      await _secondaryClick(tester, const Offset(540, 330));
      expect(menus, hasLength(1));
      expect(menus.single.nodeId, equals('b'));
    });
  });

  group('cursor', () {
    testWidgets('default cursors: basic over pane, move over a node', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      expect(_cursor(tester), SystemMouseCursors.basic);

      await _hover(tester, const Offset(150, 120));
      expect(_cursor(tester), SystemMouseCursors.move);

      await _hover(tester, const Offset(700, 500));
      expect(_cursor(tester), SystemMouseCursors.basic);
    });

    testWidgets('theme cursors override each state', (tester) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      await _pumpCanvas(
        tester,
        controller,
        theme: const LatticeTheme(
          cursor: CursorStyle(
            canvas: SystemMouseCursors.click,
            node: SystemMouseCursors.grab,
          ),
        ),
      );

      expect(_cursor(tester), SystemMouseCursors.click);
      await _hover(tester, const Offset(150, 120));
      expect(_cursor(tester), SystemMouseCursors.grab);
    });

    testWidgets('locked sessions show the forbidden cursor', (tester) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      controller.toggleLock();
      await _pumpCanvas(tester, controller);

      expect(_cursor(tester), SystemMouseCursors.forbidden);
    });

    testWidgets('hovering a connection handle shows the handle cursor', (
      tester,
    ) async {
      final controller = _seededController();
      addTearDown(controller.dispose);
      await _pumpCanvas(tester, controller);

      await _hover(tester, const Offset(180, 147));
      expect(_cursor(tester), SystemMouseCursors.precise);
    });

    testWidgets('hovering a resize handle shows the directional cursor', (
      tester,
    ) async {
      final controller = _seededController(resizable: true);
      addTearDown(controller.dispose);
      controller.select(const <String>{'a'});
      await _pumpCanvas(tester, controller);

      // Right-middle handle of the (100,100)-(260,144) selection.
      await _hover(tester, const Offset(260, 122));
      expect(_cursor(tester), SystemMouseCursors.resizeLeftRight);

      await _hover(tester, const Offset(180, 100));
      expect(_cursor(tester), SystemMouseCursors.resizeUpDown);
    });

    testWidgets('active gestures switch the cursor while pressed', (
      tester,
    ) async {
      final controller = _seededController(resizable: true);
      addTearDown(controller.dispose);
      controller.select(const <String>{'a'});
      await _pumpCanvas(tester, controller);

      // Secondary press on empty space: panning.
      final TestGesture pan = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await pan.addPointer(location: const Offset(700, 500));
      await pan.down(const Offset(700, 500));
      await tester.pump();
      expect(_cursor(tester), SystemMouseCursors.grabbing);
      await pan.up();
      await tester.pump();
      await pan.removePointer();
      expect(_cursor(tester), SystemMouseCursors.basic);

      // Primary press on a handle: connecting. Node 'b' keeps the press
      // clear of the selected node's resize handles.
      final TestGesture connect = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await connect.addPointer(location: const Offset(480, 347));
      await connect.down(const Offset(480, 347));
      await tester.pump();
      expect(_cursor(tester), SystemMouseCursors.precise);
      await connect.up();
      await tester.pump();
      await connect.removePointer();

      // Primary press on the resize border: resizing.
      final TestGesture resize = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await resize.addPointer(location: const Offset(260, 122));
      await resize.down(const Offset(260, 122));
      await tester.pump();
      expect(_cursor(tester), SystemMouseCursors.resizeLeftRight);
      await resize.up();
      await tester.pump();
      await resize.removePointer();

      await tester.pump(const Duration(milliseconds: 150));
    });
  });
}
