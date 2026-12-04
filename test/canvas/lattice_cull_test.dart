import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(id: id, type: 'default', position: position);
}

void main() {
  testWidgets('cull resolves on pane publish, camera settle, and structure', (
    WidgetTester tester,
  ) async {
    final LatticeController controller = LatticeController(
      initialNodes: <Node>[
        _node('a', Offset.zero),
        _node('b', const Offset(2000, 0)),
      ],
    );
    addTearDown(controller.dispose);

    Widget app({required double width, required double height}) {
      return MaterialApp(
        home: Center(
          child: SizedBox(
            width: width,
            height: height,
            child: LatticeCanvas(controller: controller),
          ),
        ),
      );
    }

    await tester.pumpWidget(app(width: 800, height: 600));
    await tester.pump();

    Set<String> cull() =>
        Set<String>.of(controller.container.read(latticeCullProvider));

    expect(cull(), contains('a'));
    expect(cull(), isNot(contains('b')));

    final LatticeCameraController camera = controller.container.read(
      latticeCameraProvider.notifier,
    );
    final Set<String> beforePan = cull();
    camera.panBy(const Offset(-2000, 0));
    await tester.pump();

    // Pan ticks do not re-run the query.
    expect(cull(), equals(beforePan));

    // Settling the camera re-runs it.
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(cull(), contains('b'));
    expect(cull(), isNot(contains('a')));

    // Structural change inside the current view re-runs it.
    controller.addNode(_node('c', const Offset(2100, 0)));
    controller.addNode(_node('d', const Offset(2750, 0)));
    await tester.pump();
    expect(cull(), contains('c'));
    expect(cull(), contains('d'));

    // Pane resize re-runs it; 'd' leaves the narrower view.
    await tester.pumpWidget(app(width: 400, height: 300));
    await tester.pump();
    await tester.pump();
    expect(cull(), isNot(contains('d')));
  });
}
