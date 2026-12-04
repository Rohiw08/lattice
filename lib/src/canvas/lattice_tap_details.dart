import 'package:flutter/widgets.dart';

/// The kind of graph element under the pointer when a tap-derived callback
/// fired.
enum TapTarget {
  /// Empty pane.
  pane,

  /// A node body (not one of its handles).
  node,

  /// An edge path.
  edge,

  /// A connection handle (takes precedence over the node body).
  ///
  /// A primary press on a handle starts a connection gesture rather than a
  /// tap, so only [LatticeCallbacks.onContextMenu] (secondary click)
  /// reports this target; double taps report the node body or pane.
  handle,
}

/// Pointer position plus the graph element under it, delivered to
/// [LatticeCallbacks.onDoubleTap] and [LatticeCallbacks.onContextMenu].
///
/// Positions are captured at the firing event: [globalPosition] is suitable
/// as a menu anchor (e.g. [showMenu]'s relative rect), [localPosition] is
/// pane-local screen space, and [flowPosition] is graph space.
@immutable
class TapDetails {
  /// Creates tap details; the id fields are null for targets that have none.
  const TapDetails({
    required this.target,
    this.nodeId,
    this.handleId,
    this.edgeId,
    required this.globalPosition,
    required this.localPosition,
    required this.flowPosition,
  });

  /// What the pointer was over when the gesture fired.
  final TapTarget target;

  /// The node id for [TapTarget.node] and, for
  /// [TapTarget.handle], the handle's owner.
  final String? nodeId;

  /// The handle id for [TapTarget.handle].
  final String? handleId;

  /// The edge id for [TapTarget.edge].
  final String? edgeId;

  /// Pointer position in global screen coordinates.
  final Offset globalPosition;

  /// Pointer position in pane-local screen coordinates.
  final Offset localPosition;

  /// Pointer position in flow (graph) coordinates.
  final Offset flowPosition;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TapDetails &&
        other.target == target &&
        other.nodeId == nodeId &&
        other.handleId == handleId &&
        other.edgeId == edgeId &&
        other.globalPosition == globalPosition &&
        other.localPosition == localPosition &&
        other.flowPosition == flowPosition;
  }

  @override
  int get hashCode => Object.hash(
    target,
    nodeId,
    handleId,
    edgeId,
    globalPosition,
    localPosition,
    flowPosition,
  );
}
