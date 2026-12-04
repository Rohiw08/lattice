import 'package:lattice/src/document/lattice_node.dart';

/// Ids from [id] up to the root ancestor (self first), stopping on a
/// missing parent or a cycle.
List<String> nodeChain(Map<String, Node> nodes, String id) {
  final List<String> chain = <String>[];
  final Set<String> visited = <String>{};
  String? current = id;
  while (current != null && visited.add(current)) {
    final Node? node = nodes[current];
    if (node == null) break;
    chain.add(current);
    current = node.parentId;
  }
  return chain;
}

/// Whether any ancestor of [id] is in [candidates].
bool hasAncestorIn(Map<String, Node> nodes, String id, Set<String> candidates) {
  final Set<String> visited = <String>{id};
  String? parentId = nodes[id]?.parentId;
  while (parentId != null && visited.add(parentId)) {
    if (candidates.contains(parentId)) return true;
    parentId = nodes[parentId]?.parentId;
  }
  return false;
}

/// Whether [id] is a strict descendant of [ancestorId].
bool isDescendantOf(Map<String, Node> nodes, String id, String ancestorId) {
  final Set<String> visited = <String>{id};
  String? parentId = nodes[id]?.parentId;
  while (parentId != null && visited.add(parentId)) {
    if (parentId == ancestorId) return true;
    parentId = nodes[parentId]?.parentId;
  }
  return false;
}
