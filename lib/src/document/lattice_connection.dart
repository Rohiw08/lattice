import 'package:flutter/foundation.dart';

import 'package:lattice/src/document/lattice_document.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_handle.dart';

/// User connection rule layered after the structural checks of
/// [latticeValidateConnection].
///
/// Called with the document and the RESOLVED `(source, target)` of an
/// attempted edge (orientation swaps are already applied), and only when
/// structural validation passed. Return `null` to allow the connection,
/// or a non-empty human-readable reason to deny it; the reason reaches
/// [LatticeCallbacks.onConnectionRejected].
typedef ConnectionValidator =
    String? Function(Document document, Endpoint source, Endpoint target);

/// A connection attempt denied by [ConnectionValidator].
@immutable
class ConnectionRejected {
  /// Creates a rejection record for one attempted edge.
  const ConnectionRejected({
    required this.source,
    required this.target,
    required this.reason,
  });

  /// Source endpoint of the attempted edge, orientation already resolved.
  final Endpoint source;

  /// Target endpoint of the attempted edge, orientation already resolved.
  final Endpoint target;

  /// Validator-supplied reason for the denial.
  final String reason;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ConnectionRejected &&
        other.source == source &&
        other.target == target &&
        other.reason == reason;
  }

  @override
  int get hashCode => Object.hash(source, target, reason);

  @override
  String toString() =>
      'ConnectionRejected($source -> $target, reason: $reason)';
}

/// Pure connection validation shared by the connect/reconnect flows.
///
/// Checks in order: (1) source node exists and is visible/connectable;
/// (2) target node exists and is visible/connectable;
/// (3) source handle resolves via `resolveHandles()` — a null `handleId`
/// means the default port, valid iff the node has at least one source-type
/// handle; (4) target handle resolves symmetrically; (5) source handle is
/// source-type AND target handle is target-type (a null `handleId` carries
/// the side's implied type); (6) not the same `(nodeId, handleId)` on both
/// ends; (7) self-connection (same `nodeId`) rejected unless
/// [allowSelfConnections]; (8) duplicate — an existing edge with the exact
/// same `(source.nodeId, source.handleId, target.nodeId, target.handleId)` —
/// rejected unless [allowDuplicates].
///
/// Returns false on ANY failure; never throws for missing data.
bool latticeValidateConnection({
  required Endpoint source,
  required Endpoint target,
  required Document doc,
  bool allowSelfConnections = false,
  bool allowDuplicates = false,
}) {
  // (1) source node exists and accepts connections.
  final sourceNode = doc.nodes[source.nodeId];
  if (sourceNode == null ||
      sourceNode.hidden == true ||
      sourceNode.connectable == false) {
    return false;
  }
  // (2) target node exists and accepts connections.
  final targetNode = doc.nodes[target.nodeId];
  if (targetNode == null ||
      targetNode.hidden == true ||
      targetNode.connectable == false) {
    return false;
  }

  // (3) source handle resolves.
  final Map<String, Handle> sourceHandles = sourceNode.resolveHandles();
  final HandleType sourceType;
  if (source.handleId == null) {
    if (!sourceHandles.values.any((Handle h) => h.type == HandleType.source)) {
      return false;
    }
    sourceType = HandleType.source;
  } else {
    final Handle? handle = sourceHandles[source.handleId];
    if (handle == null) return false;
    sourceType = handle.type;
  }

  // (4) target handle resolves symmetrically.
  final Map<String, Handle> targetHandles = targetNode.resolveHandles();
  final HandleType targetType;
  if (target.handleId == null) {
    if (!targetHandles.values.any((Handle h) => h.type == HandleType.target)) {
      return false;
    }
    targetType = HandleType.target;
  } else {
    final Handle? handle = targetHandles[target.handleId];
    if (handle == null) return false;
    targetType = handle.type;
  }

  // (5) direction check.
  if (sourceType != HandleType.source) return false;
  if (targetType != HandleType.target) return false;

  // (6) not the same (nodeId, handleId) on both ends.
  if (source.nodeId == target.nodeId && source.handleId == target.handleId) {
    return false;
  }

  // (7) self-connection.
  if (source.nodeId == target.nodeId && !allowSelfConnections) return false;

  // (8) duplicate: exact match on all four endpoint fields.
  if (!allowDuplicates) {
    for (final Edge edge in doc.edges.values) {
      if (edge.source == source && edge.target == target) return false;
    }
  }

  return true;
}
