import 'dart:ui';

import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_node.dart';

/// Session clipboard for copy/paste/duplicate.
///
/// Holds a snapshot payload of nodes + edges (value copies taken at
/// [store] time). [paste] is a pure transform: it offsets positions by
/// [delta] and renames every element through caller-supplied fresh ids,
/// so the same payload pastes repeatedly without id collisions.
class LatticeClipboard {
  List<Node> _nodes = const <Node>[];
  List<Edge> _edges = const <Edge>[];

  /// Whether a paste would produce content.
  bool get hasPayload => _nodes.isNotEmpty;

  /// Replaces the payload. Storing empty lists clears it.
  void store({required List<Node> nodes, required List<Edge> edges}) {
    _nodes = List<Node>.of(nodes);
    _edges = List<Edge>.of(edges);
  }

  /// Pastes the stored payload:
  /// - offsets every stored node position by [delta];
  /// - calls [freshIds] exactly once per stored node, in stored order.
  ///   The FIRST element of each returned set (iteration order) becomes
  ///   that node's new id; the leftover elements across all calls form a
  ///   pool (in call order) from which retained edges take new ids in
  ///   stored order. Throws [StateError] when the pool runs short.
  /// - rewrites edge endpoints and node `parentId`s through the old-id to
  ///   new-id map; drops edges with an endpoint outside the stored node
  ///   set; detaches nodes whose parent is outside the set (root node).
  ({List<Node> nodes, List<Edge> edges}) paste({
    required Offset delta,
    required Set<String> Function() freshIds,
  }) {
    final Map<String, String> remap = <String, String>{};
    final List<String> newIds = <String>[];
    final List<String> edgeIdPool = <String>[];
    for (final Node node in _nodes) {
      final Set<String> ids = freshIds();
      if (ids.isEmpty) {
        throw StateError(
          'LatticeClipboard.paste: freshIds() returned an empty set.',
        );
      }
      final String newId = ids.first;
      remap[node.id] = newId;
      newIds.add(newId);
      edgeIdPool.addAll(ids.skip(1));
    }
    // Two passes: the full remap must exist before parents are rewritten,
    // since a child may precede its parent in the stored order.
    final List<Node> nodes = <Node>[
      for (var i = 0; i < _nodes.length; i++)
        _moved(_nodes[i], newIds[i], _nodes[i].position + delta, remap),
    ];
    final List<Edge> edges = <Edge>[];
    var poolIndex = 0;
    for (final Edge edge in _edges) {
      final String? newSource = remap[edge.source.nodeId];
      final String? newTarget = remap[edge.target.nodeId];
      if (newSource == null || newTarget == null) continue;
      if (poolIndex >= edgeIdPool.length) {
        throw StateError(
          'LatticeClipboard.paste: freshIds() supplied '
          '${edgeIdPool.length} spare ids but the payload retains '
          '${_edges.length} edges.',
        );
      }
      edges.add(
        edge.copyWith(
          id: edgeIdPool[poolIndex++],
          source: Endpoint(nodeId: newSource, handleId: edge.source.handleId),
          target: Endpoint(nodeId: newTarget, handleId: edge.target.handleId),
        ),
      );
    }
    return (nodes: nodes, edges: edges);
  }
}

/// Copies [node] to [newId]/[position], remapping its parent through
/// [remap]. A parent outside the pasted set detaches (root node), mirroring
/// the edge-drop rule: references leaving the copied set do not survive.
Node _moved(
  Node node,
  String newId,
  Offset position,
  Map<String, String> remap,
) {
  final String? oldParent = node.parentId;
  final String? newParent = oldParent == null ? null : remap[oldParent];
  return node.copyWith(id: newId, position: position, parentId: newParent);
}
