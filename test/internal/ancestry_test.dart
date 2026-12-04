import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/internal/ancestry.dart';

Node _node(String id, {String? parent}) {
  return Node(id: id, type: 'default', position: Offset.zero, parentId: parent);
}

void main() {
  final Map<String, Node> nodes = <String, Node>{
    'root': _node('root'),
    'mid': _node('mid', parent: 'root'),
    'leaf': _node('leaf', parent: 'mid'),
  };

  test('nodeChain is self-first and cycle safe', () {
    expect(nodeChain(nodes, 'leaf'), <String>['leaf', 'mid', 'root']);
    final Map<String, Node> cyclic = <String, Node>{
      'a': _node('a', parent: 'b'),
      'b': _node('b', parent: 'a'),
    };
    expect(nodeChain(cyclic, 'a'), <String>['a', 'b']);
  });

  test('hasAncestorIn walks the parent chain', () {
    expect(hasAncestorIn(nodes, 'leaf', <String>{'root'}), isTrue);
    expect(hasAncestorIn(nodes, 'leaf', <String>{'leaf'}), isFalse);
    expect(hasAncestorIn(nodes, 'root', <String>{'mid'}), isFalse);
    expect(hasAncestorIn(nodes, 'missing', <String>{'root'}), isFalse);
  });

  test('isDescendantOf is the inverse direction', () {
    expect(isDescendantOf(nodes, 'leaf', 'root'), isTrue);
    expect(isDescendantOf(nodes, 'root', 'leaf'), isFalse);
    expect(isDescendantOf(nodes, 'leaf', 'leaf'), isFalse);
  });
}
