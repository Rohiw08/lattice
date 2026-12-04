import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(id: id, type: 'default', position: position);
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  LatticeController controller, {
  ConnectionLineBuilder? connectionLineBuilder,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: LatticeCanvas(
        controller: controller,
        connectionLineBuilder: connectionLineBuilder,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

LatticeInteractionPainter _overlayPainter(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byWidgetPredicate(
      (Widget w) => w is CustomPaint && w.painter is LatticeInteractionPainter,
    ),
  );
  return paint.painter! as LatticeInteractionPainter;
}

void main() {
  group('connection line builder', () {
    testWidgets('builder replaces the painted preview during a drag', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
      );
      addTearDown(controller.dispose);
      ConnectionLine? seen;

      await _pumpCanvas(
        tester,
        controller,
        connectionLineBuilder: (BuildContext context, ConnectionLine line) {
          seen = line;
          return const SizedBox(
            key: ValueKey<String>('customConnLine'),
            width: 4,
            height: 4,
          );
        },
      );

      // a's bottom source handle center is (180, 144) at identity zoom.
      final TestGesture gesture = await tester.startGesture(
        const Offset(180, 146),
      );
      await gesture.moveTo(const Offset(300, 200));
      await tester.pump();

      expect(find.byKey(const ValueKey<String>('customConnLine')), findsOne);
      expect(seen, isNotNull);
      expect(seen!.start, offsetMoreOrLessEquals(const Offset(180, 144)));
      expect(seen!.end, offsetMoreOrLessEquals(const Offset(300, 200)));
      // The painter must not double-draw the default preview behind the
      // builder.
      expect(_overlayPainter(tester).paintConnection, isFalse);

      await gesture.up();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('customConnLine')),
        findsNothing,
      );
    });

    testWidgets('default preview paints when no builder is given', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: <Node>[
          _node('a', const Offset(100, 100)),
          _node('b', const Offset(400, 300)),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final TestGesture gesture = await tester.startGesture(
        const Offset(180, 146),
      );
      await gesture.moveTo(const Offset(300, 200));
      await tester.pump();

      final LatticeInteractionPainter painter = _overlayPainter(tester);
      expect(painter.paintConnection, isTrue);
      expect(painter.connectionStart, isNotNull);
      expect(painter.connectionEnd, isNotNull);

      await gesture.up();
      await tester.pump();
    });

    testWidgets('builder line exposes the flow-space path and bounds', (
      tester,
    ) async {
      final ConnectionLine line = ConnectionLine(
        start: Offset.zero,
        end: const Offset(200, 100),
      );
      final Rect bounds = line.bounds;
      // Rect.contains excludes the right/bottom edges, so inflate slightly
      // before asserting both endpoints are covered.
      expect(bounds.inflate(0.5).contains(line.start), isTrue);
      expect(bounds.inflate(0.5).contains(line.end), isTrue);
      expect(line.path.getBounds(), bounds);
    });
  });
}
