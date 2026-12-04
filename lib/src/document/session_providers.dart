import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:lattice/src/document/lattice_document.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/lattice_viewport_value.dart';

/// Owns the session document. Replaced wholesale (e.g. load, undo step).
class LatticeDocumentController extends Notifier<Document> {
  @override
  Document build() => const Document();

  /// Replaces the document wholesale; fires listeners even for an equal value.
  void replace(Document document) {
    state = document;
  }
}

/// Session document store, replaced wholesale on load and undo steps.
final latticeDocumentProvider =
    NotifierProvider<LatticeDocumentController, Document>(
      LatticeDocumentController.new,
    );

/// Owns the current selection. Skips emission when the value is unchanged.
class LatticeSelectionController extends Notifier<Selection> {
  @override
  Selection build() => const Selection();

  /// Replaces the selection; an equal value emits nothing.
  void setSelection(Selection selection) {
    if (selection == state) return;
    state = selection;
  }

  /// Clears the selection.
  void clear() {
    setSelection(const Selection());
  }
}

/// Selected node and edge ids for the session.
final latticeSelectionProvider =
    NotifierProvider<LatticeSelectionController, Selection>(
      LatticeSelectionController.new,
    );

/// Owns the transient drag gesture state.
class LatticeDragController extends Notifier<DragState> {
  @override
  DragState build() => const DragState.idle();

  /// Publishes the current gesture state.
  void set(DragState drag) {
    state = drag;
  }
}

/// The in-progress drag gesture, if any.
final latticeDragProvider = NotifierProvider<LatticeDragController, DragState>(
  LatticeDragController.new,
);

/// Owns the currently hovered node/edge id (`null` when none).
class LatticeHoverController extends Notifier<String?> {
  @override
  String? build() => null;

  /// Publishes the hovered id, or null when the pointer leaves everything.
  void set(String? id) {
    state = id;
  }
}

/// Id of the node or edge under the pointer, or null.
final latticeHoverProvider = NotifierProvider<LatticeHoverController, String?>(
  LatticeHoverController.new,
);

/// The document's nodes map. Stable reference: unchanged across emissions
/// that leave the map instance untouched (e.g. hover/selection changes).
final latticeNodesProvider = Provider<Map<String, Node>>((ref) {
  return ref.watch(
    latticeDocumentProvider.select((document) => document.nodes),
  );
});

/// The document's edges map. Stable reference, same contract as
/// [latticeNodesProvider].
final latticeEdgesProvider = Provider<Map<String, Edge>>((ref) {
  return ref.watch(
    latticeDocumentProvider.select((document) => document.edges),
  );
});

/// The document's viewport value.
final latticeViewportProvider = Provider<ViewportValue>((ref) {
  return ref.watch(
    latticeDocumentProvider.select((document) => document.viewport),
  );
});

/// The node with `id`, or `null` when absent.
final latticeNodeProvider = Provider.family<Node?, String>((ref, id) {
  return ref.watch(
    latticeDocumentProvider.select((document) => document.nodes[id]),
  );
});

/// The edge with `id`, or `null` when absent.
final latticeEdgeProvider = Provider.family<Edge?, String>((ref, id) {
  return ref.watch(
    latticeDocumentProvider.select((document) => document.edges[id]),
  );
});
