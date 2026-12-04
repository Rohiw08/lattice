import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/internal/equality.dart';

/// Currently selected node and edge ids.
///
/// Session state (not document state), so selection never lands in
/// undo stacks, serialization, or sync payloads.
@immutable
class Selection {
  /// Creates a selection; both sets default to empty.
  const Selection({this.nodes = const {}, this.edges = const {}});

  /// Selected node ids.
  final Set<String> nodes;

  /// Selected edge ids.
  final Set<String> edges;

  /// Whether nothing is selected.
  bool get isEmpty => nodes.isEmpty && edges.isEmpty;

  /// Returns a copy; omitted sets keep their current value.
  Selection copyWith({Set<String>? nodes, Set<String>? edges}) {
    return Selection(nodes: nodes ?? this.nodes, edges: edges ?? this.edges);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Selection &&
        setsEqual(other.nodes, nodes) &&
        setsEqual(other.edges, edges);
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(nodes),
    Object.hashAllUnordered(edges),
  );
}

/// Transient drag gesture state.
///
/// Deliberately a single extensible class (not sealed): new variants
/// (e.g. connect) add a constructor without breaking existing consumers,
/// which branch on [isActive] plus the payload they need instead of
/// exhaustive switches.
@immutable
class DragState {
  /// No drag in progress.
  const DragState.idle()
    : ids = const {},
      livePositions = const {},
      liveSizes = const {},
      rect = null,
      from = null,
      liveEnd = null,
      reconnectEdgeId = null,
      _active = false;

  /// Nodes moving with the pointer; [livePositions] carries their per-frame
  /// positions and [liveSizes] any concurrent resize.
  const DragState.node({
    required this.ids,
    required this.livePositions,
    this.liveSizes = const {},
  }) : rect = null,
       from = null,
       liveEnd = null,
       reconnectEdgeId = null,
       _active = true;

  /// Rubber-band selection with the current [rect] in flow coordinates.
  const DragState.marquee({required this.rect})
    : ids = const {},
      livePositions = const {},
      liveSizes = const {},
      from = null,
      liveEnd = null,
      reconnectEdgeId = null,
      _active = true;

  /// Connection drag from [from] to the live pointer at [liveEnd]; set
  /// [reconnectEdgeId] when re-routing an existing edge instead of drawing a
  /// new one.
  const DragState.connect({
    required Endpoint from,
    required Offset liveEnd,
    this.reconnectEdgeId,
  })
    // The nullable fields vs. required non-nullable parameters is
    // load-bearing: `this.from` would loosen the constructor contract.
    // ignore: prefer_initializing_formals
    : from = from,
       // Same reason as `from` above: keep the parameter non-nullable.
       // ignore: prefer_initializing_formals
       liveEnd = liveEnd,
       ids = const {},
       livePositions = const {},
       liveSizes = const {},
       rect = null,
       _active = true;

  /// Ids being dragged (node variant).
  final Set<String> ids;

  /// Per-frame pointer-driven positions (node variant).
  final Map<String, Offset> livePositions;

  /// Per-frame pointer-driven sizes, keyed by node id (resize sessions).
  /// Empty for plain node drags; shells read `liveSizes[id] ?? node.size`.
  final Map<String, Size> liveSizes;

  /// Current selection rectangle (marquee variant).
  final Rect? rect;

  /// Connection origin (connect variant; null otherwise).
  final Endpoint? from;

  /// Live pointer position of the in-progress connection (connect variant).
  final Offset? liveEnd;

  /// Edge being reconnected, or null for fresh connects (connect variant).
  final String? reconnectEdgeId;

  final bool _active;

  /// Whether any drag variant is in progress.
  bool get isActive => _active;
}
