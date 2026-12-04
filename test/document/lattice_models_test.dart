import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

void main() {
  group('Handle', () {
    test('const construction and ==', () {
      const a = Handle(
        id: 'h1',
        type: HandleType.source,
        position: Offset(10, 20),
      );
      const b = Handle(
        id: 'h1',
        type: HandleType.source,
        position: Offset(10, 20),
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.size, equals(const Size(6, 6)));

      const different = Handle(
        id: 'h1',
        type: HandleType.target,
        position: Offset(10, 20),
      );
      expect(a, isNot(equals(different)));
    });

    test('copyWith changes one field', () {
      const a = Handle(
        id: 'h1',
        type: HandleType.source,
        position: Offset(10, 20),
      );
      final b = a.copyWith(position: const Offset(1, 2));
      expect(b.id, equals('h1'));
      expect(b.type, equals(HandleType.source));
      expect(b.position, equals(const Offset(1, 2)));
      expect(b.size, equals(const Size(6, 6)));
    });

    test('toJson/fromJson round-trip', () {
      const a = Handle(
        id: 'h1',
        type: HandleType.target,
        position: Offset(3, 4),
        size: Size(8, 8),
      );
      final json = a.toJson();
      final back = Handle.fromJson(json);
      expect(back, equals(a));
    });
  });

  group('Endpoint', () {
    test('const construction and ==', () {
      const a = Endpoint(nodeId: 'n1', handleId: 'h1');
      const b = Endpoint(nodeId: 'n1', handleId: 'h1');
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));

      const noHandle = Endpoint(nodeId: 'n1');
      expect(noHandle.handleId, isNull);
      expect(a, isNot(equals(noHandle)));
    });

    test('toJson/fromJson round-trip', () {
      const a = Endpoint(nodeId: 'n1', handleId: 'h1');
      expect(Endpoint.fromJson(a.toJson()), equals(a));

      const b = Endpoint(nodeId: 'n1');
      expect(Endpoint.fromJson(b.toJson()), equals(b));
    });
  });

  group('Node', () {
    test('const construction and ==', () {
      const a = Node(id: 'n1', type: 'default', position: Offset(0, 0));
      const b = Node(id: 'n1', type: 'default', position: Offset(0, 0));
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.size, equals(const Size(160, 44)));
      expect(a.zIndex, equals(0));
    });

    test('copyWith changes one field', () {
      const a = Node(id: 'n1', type: 'default', position: Offset(0, 0));
      final b = a.copyWith(position: const Offset(5, 6));
      expect(b.id, equals('n1'));
      expect(b.position, equals(const Offset(5, 6)));
      expect(b.type, equals('default'));
    });

    test('resolveHandles for default yields source + target', () {
      const node = Node(id: 'n1', type: 'default', position: Offset(0, 0));
      final handles = node.resolveHandles();
      expect(handles.keys, containsAll(<String>['source', 'target']));
      expect(handles['source']!.type, equals(HandleType.source));
      expect(handles['target']!.type, equals(HandleType.target));
      expect(handles['source']!.size, equals(const Size(6, 6)));
      expect(handles['target']!.size, equals(const Size(6, 6)));
    });

    test('resolveHandles for input/output yields only their side', () {
      const input = Node(id: 'in', type: 'input', position: Offset(0, 0));
      final inputHandles = input.resolveHandles();
      expect(inputHandles.keys, equals(<String>{'source'}));
      expect(inputHandles['source']!.type, equals(HandleType.source));
      // 160x44 default size: bottom-center (77,41).
      expect(inputHandles['source']!.position, equals(const Offset(77, 41)));

      const output = Node(id: 'out', type: 'output', position: Offset(0, 0));
      final outputHandles = output.resolveHandles();
      expect(outputHandles.keys, equals(<String>{'target'}));
      expect(outputHandles['target']!.type, equals(HandleType.target));
      // Top-center (77,-3).
      expect(outputHandles['target']!.position, equals(const Offset(77, -3)));

      const custom = Node(id: 'custom', type: 'custom', position: Offset(0, 0));
      expect(custom.resolveHandles(), isEmpty);
    });

    test('resolveHandles returns explicit handles when provided', () {
      const explicit = Handle(
        id: 'custom',
        type: HandleType.source,
        position: Offset(1, 1),
      );
      const node = Node(
        id: 'n1',
        type: 'default',
        position: Offset(0, 0),
        handles: <String, Handle>{'custom': explicit},
      );
      final handles = node.resolveHandles();
      expect(handles.length, equals(1));
      expect(handles['custom'], equals(explicit));
    });

    test(
      'round-trip toJson/fromJson with data passthrough when codecs null',
      () {
        const data = <String, Object?>{'label': 'hello', 'count': 3};
        const node = Node(
          id: 'n1',
          type: 'default',
          position: Offset(7, 8),
          data: data,
        );
        final json = node.toJson();
        final back = Node.fromJson(json);
        expect(back.id, equals('n1'));
        expect(back.data, equals(data));
      },
    );

    test('autoSize round-trips and defaults to false', () {
      const node = Node(
        id: 'n1',
        type: 'default',
        position: Offset(0, 0),
        autoSize: true,
      );
      final back = Node.fromJson(node.toJson());
      expect(back.autoSize, isTrue);
      expect(back, equals(node));
      expect(node.copyWith(autoSize: false).autoSize, isFalse);
      expect(
        const Node(id: 'n2', type: 'default', position: Offset.zero).autoSize,
        isFalse,
      );
    });

    test('custom codecs called with (type, data)', () {
      String? seenEncodeType;
      Object? seenEncodeData;
      Object? seenDecodeJson;
      String? seenDecodeType;

      Object? encode(String type, Object? data) {
        seenEncodeType = type;
        seenEncodeData = data;
        return <String, Object?>{'wrapped': data};
      }

      Object? decode(String type, Object? json) {
        seenDecodeType = type;
        seenDecodeJson = json;
        return (json as Map<String, Object?>)['wrapped'];
      }

      const node = Node(
        id: 'n1',
        type: 'custom',
        position: Offset(0, 0),
        data: 42,
      );
      final json = node.toJson(encode);
      expect(seenEncodeType, equals('custom'));
      expect(seenEncodeData, equals(42));

      final back = Node.fromJson(json, decode);
      expect(seenDecodeType, equals('custom'));
      expect(seenDecodeJson, equals(<String, Object?>{'wrapped': 42}));
      expect(back.data, equals(42));
    });

    test('non-JSON-safe data round-trips by reference with null codecs', () {
      final data = _NonJsonSafe('payload');
      final node = Node(
        id: 'n1',
        type: 'default',
        position: const Offset(0, 0),
        data: data,
      );
      // Must not throw even though data is not JSON-encodable.
      final json = node.toJson();
      final back = Node.fromJson(json);
      expect(identical(back.data, data), isTrue);
    });
  });

  group('Edge', () {
    test('const construction and ==', () {
      const a = Edge(
        id: 'e1',
        source: Endpoint(nodeId: 'n1'),
        target: Endpoint(nodeId: 'n2'),
      );
      const b = Edge(
        id: 'e1',
        source: Endpoint(nodeId: 'n1'),
        target: Endpoint(nodeId: 'n2'),
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.type, equals('default'));
    });

    test('copyWith changes one field', () {
      const a = Edge(
        id: 'e1',
        source: Endpoint(nodeId: 'n1'),
        target: Endpoint(nodeId: 'n2'),
      );
      final b = a.copyWith(label: 'hello');
      expect(b.id, equals('e1'));
      expect(b.label, equals('hello'));
      expect(b.source, equals(a.source));
    });

    test('toJson/fromJson round-trip', () {
      const a = Edge(
        id: 'e1',
        source: Endpoint(nodeId: 'n1', handleId: 'source'),
        target: Endpoint(nodeId: 'n2', handleId: 'target'),
        label: 'edge',
        animated: true,
      );
      final back = Edge.fromJson(a.toJson());
      expect(back, equals(a));
    });
  });
}

class _NonJsonSafe {
  _NonJsonSafe(this.value);
  final String value;
}
