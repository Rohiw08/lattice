import 'package:flutter/foundation.dart';

import 'package:lattice/src/canvas/lattice_controller.dart';
import 'package:lattice/src/canvas/lattice_tap_details.dart';
import 'package:lattice/src/document/lattice_connection.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/lattice_viewport_value.dart';

/// Nullable observation hooks for a lattice session.
///
/// Every hook is optional and called with `?.call` semantics: a missing hook
/// is a no-op. Hooks fire from the controller verbs that commit the matching
/// state, exactly once per actual change (no-op verbs fire nothing), and
/// never from session-only ticks such as per-frame drag updates.
///
/// [onDoubleTap] and [onContextMenu] are input hooks owned by the gesture
/// router rather than document verbs; they fire once per recognized pointer
/// gesture and carry the hit element plus positions.
@immutable
class LatticeCallbacks {
  /// Creates a hook set; omitted hooks are no-ops.
  const LatticeCallbacks({
    this.onNodesAdded,
    this.onNodesRemoved,
    this.onEdgesAdded,
    this.onEdgesRemoved,
    this.onSelectionChange,
    this.onViewportChange,
    this.onConnect,
    this.onConnectionRejected,
    this.onDoubleTap,
    this.onContextMenu,
    this.onInit,
  });

  /// Nodes committed by an add verb ([LatticeController.addNode]).
  final ValueChanged<List<Node>>? onNodesAdded;

  /// Nodes removed by [LatticeController.removeNodes] or
  /// [LatticeController.deleteElements] (the pre-image objects).
  final ValueChanged<List<Node>>? onNodesRemoved;

  /// Edges committed by an add verb ([LatticeController.addEdge], including
  /// edges minted by the connect flow).
  final ValueChanged<List<Edge>>? onEdgesAdded;

  /// Edges removed by [LatticeController.removeEdges] or
  /// [LatticeController.deleteElements] (the pre-image objects).
  final ValueChanged<List<Edge>>? onEdgesRemoved;

  /// The selection after it actually changed.
  final ValueChanged<Selection>? onSelectionChange;

  /// The viewport committed to the document by
  /// [LatticeController.saveViewport].
  final ValueChanged<ViewportValue>? onViewportChange;

  /// The edge created by a successful connect flow
  /// ([LatticeController.endConnect]); fires after [onEdgesAdded] for the
  /// same edge.
  final ValueChanged<Edge>? onConnect;

  /// A connection attempt that passed the structural checks but was
  /// denied by [LatticeOptions.connectionValidator]. Fires once per
  /// denied attempt from [LatticeController.endConnect] or
  /// [LatticeController.endReconnect], with the reason the validator
  /// returned; the document is unchanged and the drag session ends idle.
  /// Structural failures never fire this.
  final ValueChanged<ConnectionRejected>? onConnectionRejected;

  /// A second primary tap landed within 300 ms and 20 px of the previous
  /// tap on the same target. Fires after the second tap's selection
  /// update; single taps still select immediately with no delay. Reports
  /// [TapTarget.pane], [TapTarget.node], or
  /// [TapTarget.edge] (a primary press on a handle starts a
  /// connection, never a tap).
  final ValueChanged<TapDetails>? onDoubleTap;

  /// The secondary (right) mouse button was pressed and released within
  /// 3 px on [LatticeCanvas]. A secondary drag pans the camera and never
  /// fires this. The hook does not change the selection; show your own
  /// menu anchored at [TapDetails.globalPosition].
  final ValueChanged<TapDetails>? onContextMenu;

  /// Fired once, post-frame, by [LatticeCanvas] after the session is
  /// mounted and the initial state is applied.
  final ValueChanged<LatticeController>? onInit;
}
