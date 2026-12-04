import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

/// Two nodes with explicit single-port handles:
/// `a` has source `out`, `b` has target `in`.
Document _twoNodeDoc({Map<String, Edge> edges = const {}}) {
  const outHandle = Handle(
    id: 'out',
    type: HandleType.source,
    position: Offset(0, 0),
  );
  const inHandle = Handle(
    id: 'in',
    type: HandleType.target,
    position: Offset(0, 0),
  );
  return Document(
    nodes: const <String, Node>{
      'a': Node(
        id: 'a',
        type: 'custom',
        position: Offset(0, 0),
        handles: <String, Handle>{'out': outHandle},
      ),
      'b': Node(
        id: 'b',
        type: 'custom',
        position: Offset(100, 100),
        handles: <String, Handle>{'in': inHandle},
      ),
    },
    edges: edges,
  );
}

/// Single node carrying both a source and a target port.
Document _selfDoc() {
  const outHandle = Handle(
    id: 'out',
    type: HandleType.source,
    position: Offset(0, 0),
  );
  const inHandle = Handle(
    id: 'in',
    type: HandleType.target,
    position: Offset(0, 0),
  );
  return const Document(
    nodes: <String, Node>{
      'n': Node(
        id: 'n',
        type: 'custom',
        position: Offset(0, 0),
        handles: <String, Handle>{'out': outHandle, 'in': inHandle},
      ),
    },
  );
}

/// Nodes with synthesized default ports (null-handle endpoints).
Document _defaultPortDoc() {
  return const Document(
    nodes: <String, Node>{
      'a': Node(id: 'a', type: 'default', position: Offset(0, 0)),
      'b': Node(id: 'b', type: 'default', position: Offset(100, 100)),
    },
  );
}

void main() {
  group('latticeValidateConnection', () {
    test('valid source->target passes', () {
      expect(
        latticeValidateConnection(
          source: const Endpoint(nodeId: 'a', handleId: 'out'),
          target: const Endpoint(nodeId: 'b', handleId: 'in'),
          doc: _twoNodeDoc(),
        ),
        isTrue,
      );
    });

    test('reversed direction (target->source) rejected', () {
      expect(
        latticeValidateConnection(
          source: const Endpoint(nodeId: 'b', handleId: 'in'),
          target: const Endpoint(nodeId: 'a', handleId: 'out'),
          doc: _twoNodeDoc(),
        ),
        isFalse,
      );
    });

    test('source handle with target type rejected', () {
      expect(
        latticeValidateConnection(
          source: const Endpoint(nodeId: 'b', handleId: 'in'),
          target: const Endpoint(nodeId: 'a', handleId: 'out'),
          doc: _twoNodeDoc(),
        ),
        isFalse,
      );
    });

    test('self-connection rejected by default, allowed with flag', () {
      const source = Endpoint(nodeId: 'n', handleId: 'out');
      const target = Endpoint(nodeId: 'n', handleId: 'in');
      expect(
        latticeValidateConnection(
          source: source,
          target: target,
          doc: _selfDoc(),
        ),
        isFalse,
      );
      expect(
        latticeValidateConnection(
          source: source,
          target: target,
          doc: _selfDoc(),
          allowSelfConnections: true,
        ),
        isTrue,
      );
    });

    test('duplicate rejected by default, allowed with flag', () {
      const source = Endpoint(nodeId: 'a', handleId: 'out');
      const target = Endpoint(nodeId: 'b', handleId: 'in');
      final doc = _twoNodeDoc(
        edges: const <String, Edge>{
          'e1': Edge(id: 'e1', source: source, target: target),
        },
      );
      expect(
        latticeValidateConnection(source: source, target: target, doc: doc),
        isFalse,
      );
      expect(
        latticeValidateConnection(
          source: source,
          target: target,
          doc: doc,
          allowDuplicates: true,
        ),
        isTrue,
      );
    });

    test('missing source node rejected', () {
      expect(
        latticeValidateConnection(
          source: const Endpoint(nodeId: 'nope', handleId: 'out'),
          target: const Endpoint(nodeId: 'b', handleId: 'in'),
          doc: _twoNodeDoc(),
        ),
        isFalse,
      );
    });

    test('missing target node rejected', () {
      expect(
        latticeValidateConnection(
          source: const Endpoint(nodeId: 'a', handleId: 'out'),
          target: const Endpoint(nodeId: 'nope', handleId: 'in'),
          doc: _twoNodeDoc(),
        ),
        isFalse,
      );
    });

    test('unknown handle id rejected', () {
      expect(
        latticeValidateConnection(
          source: const Endpoint(nodeId: 'a', handleId: 'nope'),
          target: const Endpoint(nodeId: 'b', handleId: 'in'),
          doc: _twoNodeDoc(),
        ),
        isFalse,
      );
    });

    test('null-handleId endpoints valid when ports exist', () {
      expect(
        latticeValidateConnection(
          source: const Endpoint(nodeId: 'a'),
          target: const Endpoint(nodeId: 'b'),
          doc: _defaultPortDoc(),
        ),
        isTrue,
      );
    });

    test('null-handleId rejected when implied port type missing', () {
      // `output` nodes synthesize only a target handle: no source port.
      const doc = Document(
        nodes: <String, Node>{
          'a': Node(id: 'a', type: 'output', position: Offset(0, 0)),
          'b': Node(id: 'b', type: 'default', position: Offset(0, 0)),
        },
      );
      expect(
        latticeValidateConnection(
          source: const Endpoint(nodeId: 'a'),
          target: const Endpoint(nodeId: 'b'),
          doc: doc,
        ),
        isFalse,
      );
    });

    test('same (nodeId, handleId) on both ends rejected', () {
      expect(
        latticeValidateConnection(
          source: const Endpoint(nodeId: 'a', handleId: 'out'),
          target: const Endpoint(nodeId: 'a', handleId: 'out'),
          doc: _twoNodeDoc(),
        ),
        isFalse,
      );
    });
  });

  group('DragState.connect', () {
    test('isActive true, reconnectEdgeId null by default', () {
      const state = DragState.connect(
        from: Endpoint(nodeId: 'a', handleId: 'out'),
        liveEnd: Offset(10, 20),
      );
      expect(state.isActive, isTrue);
      expect(state.from, equals(const Endpoint(nodeId: 'a', handleId: 'out')));
      expect(state.liveEnd, equals(const Offset(10, 20)));
      expect(state.reconnectEdgeId, isNull);
    });

    test('stores reconnectEdgeId', () {
      const state = DragState.connect(
        from: Endpoint(nodeId: 'a'),
        liveEnd: Offset(1, 2),
        reconnectEdgeId: 'e1',
      );
      expect(state.isActive, isTrue);
      expect(state.reconnectEdgeId, equals('e1'));
    });

    test('idle stays inactive', () {
      const state = DragState.idle();
      expect(state.isActive, isFalse);
      expect(state.from, isNull);
      expect(state.liveEnd, isNull);
      expect(state.reconnectEdgeId, isNull);
    });
  });
}
