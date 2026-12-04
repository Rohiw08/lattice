import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

const Endpoint _aOut = Endpoint(nodeId: 'a', handleId: 'out');
const Endpoint _bIn = Endpoint(nodeId: 'b', handleId: 'in');
const Endpoint _cIn = Endpoint(nodeId: 'c', handleId: 'in');

List<Node> _nodes() {
  return const <Node>[
    Node(
      id: 'a',
      type: 'custom',
      position: Offset(100, 100),
      handles: <String, Handle>{
        'out': Handle(
          id: 'out',
          type: HandleType.source,
          position: Offset(80, 22),
        ),
      },
    ),
    Node(
      id: 'b',
      type: 'custom',
      position: Offset(400, 100),
      handles: <String, Handle>{
        'in': Handle(
          id: 'in',
          type: HandleType.target,
          position: Offset(0, 22),
        ),
      },
    ),
    Node(
      id: 'c',
      type: 'custom',
      position: Offset(400, 300),
      handles: <String, Handle>{
        'in': Handle(
          id: 'in',
          type: HandleType.target,
          position: Offset(0, 22),
        ),
      },
    ),
  ];
}

Edge _abEdge() => const Edge(id: 'e1', source: _aOut, target: _bIn);

LatticeController _controller({
  String? Function(Document document, Endpoint source, Endpoint target)?
  validator,
  List<Edge> initialEdges = const <Edge>[],
  List<ConnectionRejected>? rejections,
}) {
  final controller = LatticeController(
    initialNodes: _nodes(),
    initialEdges: initialEdges,
    options: LatticeOptions(connectionValidator: validator),
  );
  if (rejections != null) {
    controller.attachCallbacks(
      LatticeCallbacks(onConnectionRejected: rejections.add),
    );
  }
  return controller;
}

void main() {
  group('connection validator', () {
    test('denial blocks the edge and reports the reason once', () {
      final List<List<Endpoint>> calls = <List<Endpoint>>[];
      final List<ConnectionRejected> rejections = <ConnectionRejected>[];
      final controller = _controller(
        validator: (document, source, target) {
          calls.add(<Endpoint>[source, target]);
          return 'loops are not allowed';
        },
        rejections: rejections,
      );
      addTearDown(controller.dispose);

      controller.beginConnect(_aOut);
      controller.endConnect(_bIn);

      expect(controller.document.edges, isEmpty);
      expect(controller.canUndo, isFalse);
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);
      expect(calls, hasLength(1));
      expect(rejections, hasLength(1));
      final ConnectionRejected rejection = rejections.single;
      expect(rejection.source, equals(_aOut));
      expect(rejection.target, equals(_bIn));
      expect(rejection.reason, 'loops are not allowed');
    });

    test('null return keeps the normal connect path', () {
      final List<ConnectionRejected> rejections = <ConnectionRejected>[];
      var calls = 0;
      final controller = _controller(
        validator: (document, source, target) {
          calls++;
          return null;
        },
        rejections: rejections,
      );
      addTearDown(controller.dispose);

      controller.beginConnect(_aOut);
      controller.endConnect(_bIn);

      expect(calls, equals(1));
      expect(rejections, isEmpty);
      expect(controller.document.edges, hasLength(1));
      final Edge edge = controller.document.edges.values.single;
      expect(edge.source, equals(_aOut));
      expect(edge.target, equals(_bIn));
      expect(controller.canUndo, isTrue);
    });

    test('structural failures never reach the validator', () {
      final List<ConnectionRejected> rejections = <ConnectionRejected>[];
      var calls = 0;
      final controller = _controller(
        validator: (document, source, target) {
          calls++;
          return 'denied';
        },
        initialEdges: <Edge>[_abEdge()],
        rejections: rejections,
      );
      addTearDown(controller.dispose);

      // Exact duplicate of the existing edge: structural rule (8) fails.
      controller.beginConnect(_aOut);
      controller.endConnect(_bIn);

      expect(calls, isZero);
      expect(rejections, isEmpty);
      expect(controller.document.edges, hasLength(1));
    });

    test('orientation swap resolves before the validator is consulted', () {
      final List<List<Endpoint>> calls = <List<Endpoint>>[];
      final List<ConnectionRejected> rejections = <ConnectionRejected>[];
      final controller = _controller(
        validator: (document, source, target) {
          calls.add(<Endpoint>[source, target]);
          return 'nope';
        },
        rejections: rejections,
      );
      addTearDown(controller.dispose);

      // Dragged from the target handle onto the source handle: only the
      // swapped orientation (a/out -> b/in) is structurally valid, so the
      // validator must see (and reject) that resolved orientation.
      controller.beginConnect(_bIn);
      controller.endConnect(_aOut);

      expect(calls, hasLength(1));
      expect(calls.single, <Endpoint>[_aOut, _bIn]);
      expect(rejections, hasLength(1));
      expect(rejections.single.source, equals(_aOut));
      expect(rejections.single.target, equals(_bIn));
      expect(rejections.single.reason, 'nope');
      expect(controller.document.edges, isEmpty);
    });

    test('swapped orientation that is allowed still connects', () {
      final controller = _controller(
        validator: (document, source, target) => null,
      );
      addTearDown(controller.dispose);

      controller.beginConnect(_bIn);
      controller.endConnect(_aOut);

      final Edge edge = controller.document.edges.values.single;
      expect(edge.source, equals(_aOut));
      expect(edge.target, equals(_bIn));
    });

    test('session-only ticks never call the validator', () {
      var calls = 0;
      final controller = _controller(
        validator: (document, source, target) {
          calls++;
          return null;
        },
      );
      addTearDown(controller.dispose);

      controller.beginConnect(_aOut);
      controller.updateConnect(const Offset(300, 150));
      controller.updateConnect(const Offset(350, 200));
      controller.endConnect(null);

      expect(calls, isZero);
      expect(controller.document.edges, isEmpty);
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);
    });

    test('reconnect denial leaves the edge unchanged and reports', () {
      final List<ConnectionRejected> rejections = <ConnectionRejected>[];
      final controller = _controller(
        validator: (document, source, target) => 'no rewiring',
        initialEdges: <Edge>[_abEdge()],
        rejections: rejections,
      );
      addTearDown(controller.dispose);

      controller.beginReconnect('e1', sourceEnd: false);
      controller.endReconnect(_cIn);

      final Edge edge = controller.document.edges['e1']!;
      expect(edge.target, equals(_bIn));
      expect(controller.canUndo, isFalse);
      expect(controller.container.read(latticeDragProvider).isActive, isFalse);
      expect(rejections, hasLength(1));
      expect(rejections.single.source, equals(_aOut));
      expect(rejections.single.target, equals(_cIn));
      expect(rejections.single.reason, 'no rewiring');
    });

    test('reconnect allowed by the validator commits normally', () {
      var calls = 0;
      final controller = _controller(
        validator: (document, source, target) {
          calls++;
          return null;
        },
        initialEdges: <Edge>[_abEdge()],
      );
      addTearDown(controller.dispose);

      controller.beginReconnect('e1', sourceEnd: false);
      controller.endReconnect(_cIn);

      expect(calls, equals(1));
      final Edge edge = controller.document.edges['e1']!;
      expect(edge.target, equals(_cIn));
      expect(controller.canUndo, isTrue);
    });
  });
}
