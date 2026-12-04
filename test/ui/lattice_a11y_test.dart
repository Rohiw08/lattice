import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(
  String id,
  Offset position, {
  Object? data,
  String? semanticsLabel,
  int zIndex = 0,
}) {
  return Node(
    id: id,
    type: 'custom',
    position: position,
    data: data,
    semanticsLabel: semanticsLabel,
    zIndex: zIndex,
  );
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
  await tester.pump();
}

/// Labels of the node-shell [Semantics] widgets in widget-tree order
/// (stack/traversal order), restricted to the seeded node labels.
List<String> _shellLabels(WidgetTester tester) {
  return <String>[
    for (final Semantics semantics in tester.widgetList<Semantics>(
      find.byType(Semantics),
    ))
      if (semantics.properties.label == 'Alpha' ||
          semantics.properties.label == 'Beta')
        semantics.properties.label!,
  ];
}

Semantics _shellByLabel(WidgetTester tester, String label) {
  return tester
      .widgetList<Semantics>(find.byType(Semantics))
      .firstWhere((Semantics semantics) => semantics.properties.label == label);
}

void main() {
  group('node shell semantics', () {
    testWidgets('labels resolve with fallbacks in z/stack order', (
      tester,
    ) async {
      final controller = LatticeController(
        initialNodes: [
          // data-as-string fallback; lower zIndex.
          _node('a', Offset.zero, data: 'Alpha'),
          // explicit semanticsLabel wins over data; higher zIndex.
          _node(
            'b',
            const Offset(300, 300),
            data: 'ignored',
            semanticsLabel: 'Beta',
            zIndex: 1,
          ),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      expect(_shellLabels(tester), equals(<String>['Alpha', 'Beta']));
      expect(tester.takeException(), isNull);
    });

    testWidgets('selected shell flags selected + button', (tester) async {
      final controller = LatticeController(
        initialNodes: [
          _node('a', Offset.zero, data: 'Alpha'),
          _node('b', const Offset(300, 300), semanticsLabel: 'Beta'),
        ],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      controller.select({'b'});
      await tester.pump();

      final Semantics selected = _shellByLabel(tester, 'Beta');
      expect(selected.properties.button, isTrue);
      expect(selected.properties.selected, isTrue);

      final Semantics unselected = _shellByLabel(tester, 'Alpha');
      expect(unselected.properties.button, isTrue);
      expect(unselected.properties.selected, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('id is the final label fallback', (tester) async {
      final controller = LatticeController(
        initialNodes: [_node('lonely', Offset.zero)],
      );
      addTearDown(controller.dispose);

      await _pumpCanvas(tester, controller);

      final List<String?> labels = <String?>[
        for (final Semantics semantics in tester.widgetList<Semantics>(
          find.byType(Semantics),
        ))
          semantics.properties.label,
      ];
      expect(labels, contains('lonely'));
      expect(tester.takeException(), isNull);
    });
  });

  group('LiveRegion', () {
    Future<void> pumpLiveRegion(
      WidgetTester tester,
      LatticeController controller,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: UncontrolledProviderScope(
            container: controller.container,
            child: const LiveRegion(),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('announces selection then clearing', (tester) async {
      LiveRegion.lastAnnouncedForTest = null;
      final controller = LatticeController(
        initialNodes: [_node('a', Offset.zero)],
      );
      addTearDown(controller.dispose);

      await pumpLiveRegion(tester, controller);
      expect(LiveRegion.lastAnnouncedForTest, isNull);

      controller.select({'a'});
      await tester.pump();
      expect(LiveRegion.lastAnnouncedForTest, '1 node selected');

      controller.select({'a', 'b'});
      await tester.pump();
      expect(LiveRegion.lastAnnouncedForTest, '2 nodes selected');

      controller.deselectAll();
      await tester.pump();
      expect(LiveRegion.lastAnnouncedForTest, 'Selection cleared');
      expect(tester.takeException(), isNull);
    });

    testWidgets('announces edge creation', (tester) async {
      LiveRegion.lastAnnouncedForTest = null;
      final controller = LatticeController(
        initialNodes: [
          _node('a', Offset.zero),
          _node('b', const Offset(300, 300)),
        ],
      );
      addTearDown(controller.dispose);

      await pumpLiveRegion(tester, controller);
      expect(LiveRegion.lastAnnouncedForTest, isNull);

      controller.addEdge(
        const Edge(
          id: 'e1',
          source: Endpoint(nodeId: 'a'),
          target: Endpoint(nodeId: 'b'),
        ),
      );
      await tester.pump();
      expect(LiveRegion.lastAnnouncedForTest, 'Edge created');
      expect(tester.takeException(), isNull);
    });
  });
}
