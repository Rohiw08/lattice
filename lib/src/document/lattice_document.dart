import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'package:lattice/src/document/lattice_codecs.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_handle.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_node_extent.dart';
import 'package:lattice/src/document/lattice_viewport_value.dart';
import 'package:lattice/src/internal/equality.dart';
import 'package:lattice/src/internal/json_geometry.dart';

/// An immutable canvas document: nodes, edges, viewport, and an opaque
/// metadata payload.
///
/// Selection lives in the session (not here), so documents stay
/// undoable/serializable/syncable.
@immutable
class Document {
  /// Creates a document; every collection defaults to empty and the viewport
  /// to identity.
  const Document({
    this.nodes = const {},
    this.edges = const {},
    this.viewport = const ViewportValue(),
    this.metadata,
  });

  /// Nodes by id.
  final Map<String, Node> nodes;

  /// Edges by id.
  final Map<String, Edge> edges;

  /// Camera position and zoom persisted with the document.
  final ViewportValue viewport;

  /// App-specific document payload (a JSON-safe value by convention),
  /// round-tripped by [toJson]/[fromJson] untouched by the node-data
  /// codecs. Follows the [Node.data] equality convention: compared
  /// with `==`, so value-typed payloads compare by value and collections
  /// by identity.
  final Object? metadata;

  /// An empty document at the identity viewport.
  static Document empty() => const Document();

  /// Returns a copy, reusing the identical map instances for any argument
  /// left null (selector fast path: unchanged slices stay `identical`).
  Document copyWith({
    Map<String, Node>? nodes,
    Map<String, Edge>? edges,
    ViewportValue? viewport,
    Object? metadata = _unset,
  }) {
    return Document(
      nodes: nodes ?? this.nodes,
      edges: edges ?? this.edges,
      viewport: viewport ?? this.viewport,
      metadata: identical(metadata, _unset) ? this.metadata : metadata,
    );
  }

  /// This document with [node] inserted or replaced by id.
  ///
  /// Returns `this` unchanged when the id already maps to an equal node.
  Document withNode(Node node) {
    if (nodes[node.id] == node) return this;
    return Document(
      nodes: <String, Node>{...nodes, node.id: node},
      edges: edges,
      viewport: viewport,
      metadata: metadata,
    );
  }

  /// This document without the nodes in [ids].
  ///
  /// Edges pointing at removed nodes are left in place; callers prune them
  /// separately. Returns `this` when nothing matches.
  Document withoutNodes(Set<String> ids) {
    if (ids.isEmpty || !nodes.keys.any(ids.contains)) return this;
    final Map<String, Node> next = Map<String, Node>.of(nodes)
      ..removeWhere((String id, Node _) => ids.contains(id));
    return Document(
      nodes: next,
      edges: edges,
      viewport: viewport,
      metadata: metadata,
    );
  }

  /// This document with [edge] inserted or replaced by id.
  ///
  /// Returns `this` unchanged when the id already maps to an equal edge.
  Document withEdge(Edge edge) {
    if (edges[edge.id] == edge) return this;
    return Document(
      nodes: nodes,
      edges: <String, Edge>{...edges, edge.id: edge},
      viewport: viewport,
      metadata: metadata,
    );
  }

  /// This document without the edges in [ids]; returns `this` when nothing
  /// matches.
  Document withoutEdges(Set<String> ids) {
    if (ids.isEmpty || !edges.keys.any(ids.contains)) return this;
    final Map<String, Edge> next = Map<String, Edge>.of(edges)
      ..removeWhere((String id, Edge _) => ids.contains(id));
    return Document(
      nodes: nodes,
      edges: next,
      viewport: viewport,
      metadata: metadata,
    );
  }

  /// This document at [viewport]; returns `this` when the viewport already
  /// matches.
  Document withViewport(ViewportValue viewport) {
    if (this.viewport == viewport) return this;
    return Document(
      nodes: nodes,
      edges: edges,
      viewport: viewport,
      metadata: metadata,
    );
  }

  /// JSON form of this document, with node data optionally converted by
  /// [encode]. `metadata` is only written when non-null.
  Map<String, Object?> toJson([EncodeNodeData? encode]) {
    return <String, Object?>{
      'nodes': <Object?>[
        for (final Node node in nodes.values) node.toJson(encode),
      ],
      'edges': <Object?>[for (final Edge edge in edges.values) edge.toJson()],
      'viewport': viewport.toJson(),
      if (metadata != null) 'metadata': metadata,
    };
  }

  /// Restores a document written by [toJson]; [decode] rebuilds typed node
  /// data.
  ///
  /// Non-finite geometry is normalized to `0.0` and duplicate ids keep the
  /// last entry instead of throwing. A missing or non-map `viewport` falls
  /// back to the identity viewport.
  factory Document.fromJson(
    Map<String, Object?> json, [
    DecodeNodeData? decode,
  ]) {
    final Map<String, Node> nodes = <String, Node>{};
    for (final Map<String, Object?> nodeJson in _nodeList(json['nodes'])) {
      final Node node = _sanitizeNode(Node.fromJson(nodeJson, decode));
      // Duplicate ids (hand-edited JSON): last wins, no throw.
      nodes[node.id] = node;
    }
    final Map<String, Edge> edges = <String, Edge>{};
    for (final Map<String, Object?> edgeJson in _nodeList(json['edges'])) {
      final Edge edge = Edge.fromJson(edgeJson);
      edges[edge.id] = edge;
    }
    final Object? viewportJson = json['viewport'];
    return Document(
      nodes: nodes,
      edges: edges,
      viewport: viewportJson is Map
          ? ViewportValue.fromJson(viewportJson.cast<String, Object?>())
          : const ViewportValue(),
      metadata: json['metadata'],
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Document &&
        other.viewport == viewport &&
        other.metadata == metadata &&
        mapsEqual(other.nodes, nodes) &&
        mapsEqual(other.edges, edges);
  }

  @override
  int get hashCode => Object.hash(
    viewport,
    metadata,
    Object.hashAllUnordered(
      nodes.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAllUnordered(
      edges.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

const Object _unset = Object();

List<Map<String, Object?>> _nodeList(Object? json) {
  if (json is List) {
    return <Map<String, Object?>>[
      for (final Object? entry in json) (entry as Map).cast<String, Object?>(),
    ];
  }
  if (json is Map) {
    return <Map<String, Object?>>[
      for (final Object? entry in json.values)
        (entry as Map).cast<String, Object?>(),
    ];
  }
  return const <Map<String, Object?>>[];
}

Offset _sanitizeOffset(Offset offset) {
  return Offset(finiteOrZero(offset.dx), finiteOrZero(offset.dy));
}

Size _sanitizeSize(Size size) {
  return Size(finiteOrZero(size.width), finiteOrZero(size.height));
}

Rect _sanitizeRect(Rect rect) {
  return Rect.fromLTRB(
    finiteOrZero(rect.left),
    finiteOrZero(rect.top),
    finiteOrZero(rect.right),
    finiteOrZero(rect.bottom),
  );
}

Map<String, Handle> _sanitizeHandles(Map<String, Handle> handles) {
  Map<String, Handle>? next;
  handles.forEach((String key, Handle handle) {
    final Offset position = _sanitizeOffset(handle.position);
    final Size size = _sanitizeSize(handle.size);
    if (position != handle.position || size != handle.size) {
      next ??= Map<String, Handle>.of(handles);
      next![key] = handle.copyWith(position: position, size: size);
    }
  });
  return next ?? handles;
}

/// Normalizes non-finite (`NaN`/`Infinity`) geometric doubles to `0.0`.
/// The opaque `data` payload is left untouched.
Node _sanitizeNode(Node node) {
  final Offset position = _sanitizeOffset(node.position);
  final Offset? origin = node.origin == null
      ? null
      : _sanitizeOffset(node.origin!);
  final Size size = _sanitizeSize(node.size);
  final Size? minSize = node.minSize == null
      ? null
      : _sanitizeSize(node.minSize!);
  final Size? maxSize = node.maxSize == null
      ? null
      : _sanitizeSize(node.maxSize!);
  NodeExtent? extent = node.extent;
  if (extent is CoordinateExtent) {
    final Rect rect = _sanitizeRect(extent.rect);
    if (rect != extent.rect) extent = CoordinateExtent(rect);
  }
  final Map<String, Handle> handles = _sanitizeHandles(node.handles);
  if (position == node.position &&
      origin == node.origin &&
      size == node.size &&
      minSize == node.minSize &&
      maxSize == node.maxSize &&
      extent == node.extent &&
      identical(handles, node.handles)) {
    return node;
  }
  return node.copyWith(
    position: position,
    origin: origin,
    size: size,
    minSize: minSize,
    maxSize: maxSize,
    extent: extent,
    handles: handles,
  );
}
