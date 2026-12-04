import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Map<String, Object?> _sampleMetadata() {
  return <String, Object?>{
    'title': 'My flow',
    'nested': <String, Object?>{
      'tags': <Object?>['a', 'b'],
      'version': 3,
    },
  };
}

Node _node(String id) {
  return Node(id: id, type: 'default', position: Offset.zero);
}

void main() {
  group('document metadata', () {
    test('round-trips through JSON untouched by node-data codecs', () {
      final Document doc = Document(
        nodes: <String, Node>{'n1': _node('n1')},
        metadata: _sampleMetadata(),
      );
      Object? codec(String type, Object? data) => 'node-codec';

      final Map<String, Object?> encoded = doc.toJson(codec);
      // The codec rewrites node payloads only; metadata passes through.
      expect((encoded['nodes']! as List).single['data'], 'node-codec');
      expect(encoded['metadata'], equals(_sampleMetadata()));

      final Document decoded = Document.fromJson(
        (jsonDecode(jsonEncode(encoded)) as Map).cast<String, Object?>(),
      );
      expect(decoded.metadata, equals(_sampleMetadata()));
      expect(decoded.toJson(codec), equals(encoded));
    });

    test('metadata-less documents keep the legacy JSON shape', () {
      final Map<String, Object?> json = const Document().toJson();
      expect(json.containsKey('metadata'), isFalse);
      expect(Document.fromJson(json).metadata, isNull);
      expect(Document.fromJson(json), equals(const Document()));
    });

    test('metadata participates in equality and hashCode', () {
      const Document a = Document(metadata: 'one');
      expect(a, equals(const Document(metadata: 'one')));
      expect(a.hashCode, equals(const Document(metadata: 'one').hashCode));
      expect(a, isNot(equals(const Document(metadata: 'two'))));
      expect(const Document(), equals(const Document()));
    });

    test('copyWith keeps metadata unless replaced or cleared', () {
      const Document doc = Document(metadata: 'x');
      expect(doc.copyWith().metadata, 'x');
      expect(doc.copyWith(metadata: 'y').metadata, 'y');
      expect(doc.copyWith(metadata: null).metadata, isNull);
    });

    test('updateMetadata replaces without history and notifies once', () {
      final controller = LatticeController(initialNodes: <Node>[_node('a')]);
      addTearDown(controller.dispose);

      var notes = 0;
      controller.addListener(() => notes++);

      controller.updateMetadata('v1');
      expect(controller.document.metadata, 'v1');
      expect(notes, equals(1));
      // Metadata is session payload: nothing was pushed to history.
      expect(controller.canUndo, isFalse);

      controller.updateMetadata('v1');
      expect(notes, equals(1));
    });

    test('snapshot undo restores the metadata captured with the step', () {
      final controller = LatticeController(initialNodes: <Node>[_node('a')]);
      addTearDown(controller.dispose);

      controller.updateMetadata('v1');
      // The add-node step snapshots the document as it is now (metadata
      // v1 included); the later metadata edit adds no step of its own.
      controller.addNode(_node('b'));
      controller.updateMetadata('v2');
      controller.undo();

      expect(controller.document.nodes.containsKey('b'), isFalse);
      expect(controller.document.metadata, 'v1');
    });
  });
}
