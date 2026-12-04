import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:lattice/src/document/lattice_document.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/render/edge_paths.dart';

/// Caches one rendered [Path] per edge id, recomputed incrementally.
///
/// [syncTo] recomputes only edges that are new, explicitly invalidated via
/// [invalidateEdges], or whose resolved endpoint anchors (or edge type)
/// changed since the last sync; paths for removed edges — or edges whose
/// endpoints no longer exist — are dropped. [recomputeCount] increments
/// per recomputed path (cheap test instrumentation).
class EdgePathCache {
  final Map<String, Path> _paths = <String, Path>{};
  final Map<String, Rect> _bounds = <String, Rect>{};
  final Map<String, _EdgeKey> _keys = <String, _EdgeKey>{};
  final Set<String> _dirty = <String>{};

  int _recomputeCount = 0;

  /// Number of paths recomputed across all [syncTo] calls.
  int get recomputeCount => _recomputeCount;

  /// Cached path for [edgeId], or null when absent/removed.
  Path? pathFor(String edgeId) => _paths[edgeId];

  /// Cached path bounds for [edgeId], or null when absent/removed.
  Rect? boundsFor(String edgeId) => _bounds[edgeId];

  /// Marks [ids] for recomputation on the next [syncTo].
  void invalidateEdges(Set<String> ids) {
    _dirty.addAll(ids);
  }

  /// Reconciles the cache with [doc].
  ///
  /// [nodes] overrides the document node map (live drag/resize positions)
  /// so paths follow a gesture before it commits. Endpoint anchors resolve
  /// via [latticeEdgeAnchor] with [defaultOrigin].
  void syncTo(
    Document doc, {
    required Offset defaultOrigin,
    Map<String, Node>? nodes,
  }) {
    final Map<String, Node> nodeMap = nodes ?? doc.nodes;
    final Set<String> removed = _paths.keys
        .where((String id) => !doc.edges.containsKey(id))
        .toSet();
    for (final String id in removed) {
      _paths.remove(id);
      _bounds.remove(id);
      _keys.remove(id);
      _dirty.remove(id);
    }

    for (final Edge edge in doc.edges.values) {
      final Node? sourceNode = nodeMap[edge.source.nodeId];
      final Node? targetNode = nodeMap[edge.target.nodeId];
      if (edge.hidden == true ||
          sourceNode == null ||
          targetNode == null ||
          sourceNode.hidden == true ||
          targetNode.hidden == true) {
        // Hidden or dangling edges have no path; drop any stale entry.
        _paths.remove(edge.id);
        _bounds.remove(edge.id);
        _keys.remove(edge.id);
        _dirty.remove(edge.id);
        continue;
      }

      final LatticeEdgeEndpointGeometry source = latticeEdgeEndpointGeometry(
        nodeMap,
        sourceNode,
        edge.source.handleId,
        isSource: true,
        defaultOrigin: defaultOrigin,
      );
      final LatticeEdgeEndpointGeometry target = latticeEdgeEndpointGeometry(
        nodeMap,
        targetNode,
        edge.target.handleId,
        isSource: false,
        defaultOrigin: defaultOrigin,
      );
      final _EdgeKey key = _EdgeKey(
        sourceAnchor: source.anchor,
        targetAnchor: target.anchor,
        sourceNormal: source.normal,
        targetNormal: target.normal,
        type: edge.type,
      );

      if (!_paths.containsKey(edge.id) ||
          _dirty.contains(edge.id) ||
          _keys[edge.id] != key) {
        final Path path = latticeEdgePath(
          sourceAnchor: source.anchor,
          targetAnchor: target.anchor,
          type: edge.type,
          sourceNormal: source.normal,
          targetNormal: target.normal,
        );
        _paths[edge.id] = path;
        _bounds[edge.id] = path.getBounds();
        _keys[edge.id] = key;
        _recomputeCount++;
      }
      _dirty.remove(edge.id);
    }
  }
}

/// Resolved inputs for one cached edge path; any change forces recompute.
@immutable
class _EdgeKey {
  const _EdgeKey({
    required this.sourceAnchor,
    required this.targetAnchor,
    required this.sourceNormal,
    required this.targetNormal,
    required this.type,
  });

  final Offset sourceAnchor;
  final Offset targetAnchor;
  final Offset sourceNormal;
  final Offset targetNormal;
  final String type;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _EdgeKey &&
        other.sourceAnchor == sourceAnchor &&
        other.targetAnchor == targetAnchor &&
        other.sourceNormal == sourceNormal &&
        other.targetNormal == targetNormal &&
        other.type == type;
  }

  @override
  int get hashCode =>
      Object.hash(sourceAnchor, targetAnchor, sourceNormal, targetNormal, type);
}
