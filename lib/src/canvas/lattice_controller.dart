import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/lattice_callbacks.dart';
import 'package:lattice/src/canvas/lattice_camera.dart';
import 'package:lattice/src/canvas/lattice_cull.dart';
import 'package:lattice/src/canvas/lattice_lock.dart';
import 'package:lattice/src/canvas/lattice_options.dart';
import 'package:lattice/src/canvas/lattice_spatial_index.dart';
import 'package:lattice/src/document/lattice_clipboard.dart';
import 'package:lattice/src/document/lattice_codecs.dart';
import 'package:lattice/src/document/lattice_connection.dart';
import 'package:lattice/src/document/lattice_document.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_graph.dart';
import 'package:lattice/src/document/lattice_handle.dart';
import 'package:lattice/src/document/lattice_history.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/lattice_viewport_value.dart';
import 'package:lattice/src/document/session_providers.dart';
import 'package:lattice/src/internal/ancestry.dart';
import 'package:lattice/src/render/edge_paths.dart';
import 'package:lattice/src/render/node_resizer.dart';

/// Elements removed by [LatticeController.deleteElements] (or
/// [LatticeController.deleteSelection]): the pre-image objects, in document
/// iteration order. Empty when nothing was removed.
class DeletedElements {
  /// Creates an empty removal report; the lists default to empty.
  const DeletedElements({this.nodes = const [], this.edges = const []});

  /// Node pre-images that were removed.
  final List<Node> nodes;

  /// Edge pre-images that were removed.
  final List<Edge> edges;

  /// Whether nothing was removed.
  bool get isEmpty => nodes.isEmpty && edges.isEmpty;
}

/// User-owned controller for a lattice canvas session.
///
/// Creates its own [ProviderContainer] at construction, so graph verbs are
/// legal before any canvas mounts. The owning widget (or user code) must call
/// [dispose]; disposing twice is a no-op and never throws.
class LatticeController extends ChangeNotifier {
  /// Creates a session seeded with [initialNodes] and [initialEdges], using
  /// [options] until replaced.
  LatticeController({
    List<Node> initialNodes = const [],
    List<Edge> initialEdges = const [],
    this.options = const LatticeOptions(),
  }) : _container = ProviderContainer() {
    _container
        .read(latticeDocumentProvider.notifier)
        .replace(
          Document(
            nodes: <String, Node>{
              for (final Node node in initialNodes) node.id: node,
            },
            edges: <String, Edge>{
              for (final Edge edge in initialEdges) edge.id: edge,
            },
            viewport: options.defaultViewport ?? const ViewportValue(),
          ),
        );
  }

  final ProviderContainer _container;

  /// Canvas options, read at build time. Mutating this field takes effect
  /// immediately and never notifies listeners.
  LatticeOptions options;

  LatticeCallbacks? _callbacks;
  bool _attached = false;
  bool _disposed = false;

  /// Undo/redo history (plain field, not a provider). Every document
  /// verb records its pre-image here before replacing.
  final LatticeHistoryController _history = LatticeHistoryController();

  /// Session clipboard payload (copy/paste/duplicate source).
  final LatticeClipboard _clipboard = LatticeClipboard();

  /// Monotonic fresh-id counter for pasted copies (`node_copy_<n>` /
  /// `edge_copy_<n>`). Skips ids already present in the target document.
  int _copyCounter = 0;

  /// Monotonic fresh-id counter for connect-minted edges (`edge_<n>`).
  /// Separate from [_copyCounter]: the `edge_` prefix can never collide
  /// with pasted `edge_copy_<n>` ids.
  int _edgeCounter = 0;

  /// Top-left of the copied node bounds at [copySelection] time; the
  /// anchor `paste`/`duplicateSelection` measure deltas against. Null
  /// when the clipboard payload is empty.
  Offset? _clipboardAnchor;

  /// Number of edges in the copied payload; sizes the per-node fresh-id
  /// sets so the clipboard pool always covers retained edges.
  int _clipboardEdgeCount = 0;

  /// Controller-owned hit-test index, synced lazily on every verb that
  /// queries it; [LatticeSpatialIndex.sync] picks rebuild vs deltas.
  final LatticeSpatialIndex _hitIndex = LatticeSpatialIndex();

  /// Drag-start document positions (flow `position` values), keyed by id.
  /// Accumulated deltas apply to these — never to re-read mutated state.
  Map<String, Offset> _dragStartPositions = const <String, Offset>{};
  Offset _dragAccumulated = Offset.zero;

  /// Resize session: the node + handle from [beginResize], the drag-start
  /// document size/position, and the accumulated flow delta. Deltas
  /// accumulate onto the start values — never onto re-read live state.
  String? _resizeNodeId;
  ResizeHandle? _resizeHandle;
  Size? _resizeStartSize;
  Offset? _resizeStartPosition;
  Offset _resizeAccumulated = Offset.zero;

  /// Marquee anchor in flow coordinates, set by [beginMarquee].
  Offset? _marqueeAnchor;

  /// The session container owned by this controller.
  ProviderContainer get container => _container;

  /// The current session document.
  Document get document => _container.read(latticeDocumentProvider);

  /// Observation hooks attached by the owning canvas (or directly by user
  /// code). Null until [attachCallbacks] runs.
  LatticeCallbacks? get callbacks => _callbacks;

  /// Attaches [callbacks] to this session. Canvas use only: later
  /// attachments overwrite earlier ones; `null` clears them.
  @internal
  void attachCallbacks(LatticeCallbacks? callbacks) {
    _callbacks = callbacks;
  }

  /// Whether a [LatticeCanvas] is currently mounted on this controller.
  bool get isAttached => _attached;

  /// Replaces the document's nodes, keeping edges and viewport.
  /// Bulk setter with `load` semantics: resets history (no push).
  /// Notifies listeners exactly once.
  void setNodes(Iterable<Node> nodes) {
    final Document current = _container.read(latticeDocumentProvider);
    final Document next = current.copyWith(
      nodes: <String, Node>{for (final Node node in nodes) node.id: node},
    );
    _history.reset();
    _container.read(latticeDocumentProvider.notifier).replace(next);
    _coerceSelection(next);
    notifyListeners();
  }

  /// Replaces the document's edges, keeping nodes and viewport.
  /// Bulk setter with `load` semantics: resets history (no push).
  /// Notifies listeners exactly once.
  void setEdges(Iterable<Edge> edges) {
    final Document current = _container.read(latticeDocumentProvider);
    final Document next = current.copyWith(
      edges: <String, Edge>{for (final Edge edge in edges) edge.id: edge},
    );
    _history.reset();
    _container.read(latticeDocumentProvider.notifier).replace(next);
    _coerceSelection(next);
    notifyListeners();
  }

  /// Replaces the whole document, adopts its saved viewport as the live
  /// camera, and clears the selection. Notifies listeners exactly once.
  /// `onSelectionChange` fires when the clear actually changed a non-empty
  /// selection.
  void load(Document document) {
    _container.read(latticeDocumentProvider.notifier).replace(document);
    _container
        .read(latticeCameraProvider.notifier)
        .setViewport(document.viewport);
    deselectAll();
    _history.reset();
    notifyListeners();
  }

  /// Inserts (or overwrites, on duplicate id) node [n].
  /// Notifies listeners exactly once. No-op (no push, no replace, no
  /// notify) when the document is already equal.
  void addNode(Node n) {
    final Document current = _container.read(latticeDocumentProvider);
    final Document next = current.withNode(n);
    if (next == current) return;
    _history.push(current);
    _container.read(latticeDocumentProvider.notifier).replace(next);
    notifyListeners();
    _callbacks?.onNodesAdded?.call(<Node>[n]);
  }

  /// Inserts (or overwrites, on duplicate id) edge [e].
  /// Notifies listeners exactly once. No-op (no push, no replace, no
  /// notify) when the document is already equal.
  void addEdge(Edge e) {
    final Document current = _container.read(latticeDocumentProvider);
    final Document next = current.withEdge(e);
    if (next == current) return;
    _history.push(current);
    _container.read(latticeDocumentProvider.notifier).replace(next);
    notifyListeners();
    _callbacks?.onEdgesAdded?.call(<Edge>[e]);
  }

  /// Applies [positions] to existing nodes only (unknown ids ignored) with
  /// a single `replace` + notify once. No-op (no replace, no notify) when
  /// nothing effectively changes.
  void moveNodes(Map<String, Offset> positions) {
    if (positions.isEmpty) return;
    final Document current = _container.read(latticeDocumentProvider);
    Map<String, Node>? next;
    positions.forEach((String id, Offset position) {
      final Node? node = (next ?? current.nodes)[id];
      if (node == null || node.position == position) return;
      next ??= Map<String, Node>.of(current.nodes);
      next![id] = node.copyWith(position: position);
    });
    if (next == null) return;
    _history.push(current);
    _container
        .read(latticeDocumentProvider.notifier)
        .replace(current.copyWith(nodes: next));
    notifyListeners();
  }

  /// Replaces the `data` payload of node [nodeId] via `copyWith` with a
  /// single history `push`, one `replace`, and one notification. No-op
  /// (no history, no replace, no notify) for unknown ids or when the
  /// payload is already equal.
  void updateNodeData(String nodeId, Object? data) {
    final Document current = _container.read(latticeDocumentProvider);
    final Node? node = current.nodes[nodeId];
    if (node == null) return;
    final Node updated = node.copyWith(data: data);
    if (updated == node) return;
    _history.push(current);
    final Map<String, Node> nodes = Map<String, Node>.of(current.nodes);
    nodes[nodeId] = updated;
    _container
        .read(latticeDocumentProvider.notifier)
        .replace(current.copyWith(nodes: nodes));
    notifyListeners();
  }

  /// Replaces [Document.metadata] with a single `replace` and one
  /// notification. Metadata is session payload: no history is pushed, so
  /// undo never restores it.
  ///
  /// No-op (no replace, no notify) when the value is already equal.
  void updateMetadata(Object? metadata) {
    final Document current = _container.read(latticeDocumentProvider);
    if (current.metadata == metadata) return;
    _container
        .read(latticeDocumentProvider.notifier)
        .replace(current.copyWith(metadata: metadata));
    notifyListeners();
  }

  /// Writes a shell-[measured] size into the document for an `autoSize`
  /// node, like the camera verbs: one `replace`, no history, no
  /// notification. Measurement is a rendering concern, so undo never
  /// restores a measured size.
  ///
  /// No-op unless the node exists, is `autoSize`, has no children (its
  /// size is owned by `expandParent` ancestry instead), and the size
  /// actually differs.
  void applyMeasuredSize(String id, Size measured) {
    final Document current = _container.read(latticeDocumentProvider);
    final Node? node = current.nodes[id];
    if (node == null || node.autoSize != true || node.size == measured) {
      return;
    }
    for (final Node other in current.nodes.values) {
      if (other.parentId == id) return;
    }
    final Map<String, Node> nodes = Map<String, Node>.of(current.nodes);
    nodes[id] = node.copyWith(size: measured);
    _container
        .read(latticeDocumentProvider.notifier)
        .replace(current.copyWith(nodes: nodes));
  }

  /// Removes nodes [ids] (edges are left untouched).
  /// Notifies listeners exactly once. No-op (no push, no replace, no
  /// notify) when nothing is removed.
  void removeNodes(Set<String> ids) {
    final Document current = _container.read(latticeDocumentProvider);
    final Document next = current.withoutNodes(ids);
    if (next == current) return;
    final List<Node> removed = <Node>[
      for (final String id in current.nodes.keys)
        if (ids.contains(id)) current.nodes[id]!,
    ];
    _history.push(current);
    _container.read(latticeDocumentProvider.notifier).replace(next);
    _coerceSelection(next);
    notifyListeners();
    _callbacks?.onNodesRemoved?.call(removed);
  }

  /// Removes edges [ids]. Notifies listeners exactly once. No-op (no
  /// push, no replace, no notify) when nothing is removed.
  void removeEdges(Set<String> ids) {
    final Document current = _container.read(latticeDocumentProvider);
    final Document next = current.withoutEdges(ids);
    if (next == current) return;
    final List<Edge> removed = <Edge>[
      for (final String id in current.edges.keys)
        if (ids.contains(id)) current.edges[id]!,
    ];
    _history.push(current);
    _container.read(latticeDocumentProvider.notifier).replace(next);
    _coerceSelection(next);
    notifyListeners();
    _callbacks?.onEdgesRemoved?.call(removed);
  }

  /// Removes every edge whose source or target node is [nodeId] via
  /// [removeEdges]: one history push, one `onEdgesRemoved`, one
  /// notification. Returns the number of removed edges; 0 (unknown node
  /// or no incident edges) is a silent no-op.
  int deleteAllConnectionsForNode(String nodeId) {
    final Document current = _container.read(latticeDocumentProvider);
    final Set<String> ids = <String>{
      for (final Edge edge in current.edges.values)
        if (edge.source.nodeId == nodeId || edge.target.nodeId == nodeId)
          edge.id,
    };
    if (ids.isEmpty) return 0;
    removeEdges(ids);
    return ids.length;
  }

  /// Nodes with no incident edge, as of the current document. Hidden
  /// nodes count like any other node, in both directions.
  Set<String> get orphanNodes => latticeOrphanNodes(document);

  /// Whether the current document contains a directed cycle (a strongly
  /// connected component of two or more nodes, or a self-loop). Hidden
  /// nodes and edges participate.
  bool get hasCycles => latticeHasCycles(document);

  /// The document's directed cycles, each as one strongly connected
  /// component (two or more nodes, or a self-loop). Hidden nodes and
  /// edges participate. Components are sorted by their smallest node id.
  List<Set<String>> findCycles() => latticeFindCycles(document);

  /// Sets [Node.hidden] on nodes [ids] to [hidden] (true hides,
  /// false shows). One history push, one replace, one notification.
  /// Unknown ids and ids that already match are ignored; when nothing
  /// changes this is a silent no-op.
  void setNodesHidden(Set<String> ids, {required bool hidden}) {
    final Document current = _container.read(latticeDocumentProvider);
    final Map<String, Node> next = <String, Node>{};
    for (final String id in ids) {
      final Node? node = current.nodes[id];
      if (node == null || node.hidden == hidden) continue;
      next[id] = node.copyWith(hidden: hidden);
    }
    if (next.isEmpty) return;
    _history.push(current);
    _container
        .read(latticeDocumentProvider.notifier)
        .replace(
          current.copyWith(nodes: <String, Node>{...current.nodes, ...next}),
        );
    notifyListeners();
  }

  /// Raises nodes [ids] above every other node, keeping their relative
  /// order. One undoable step; a silent no-op when the order is already
  /// unchanged.
  void bringNodesToFront(Set<String> ids) => _reorderNodes(ids, _ZOrder.front);

  /// Lowers nodes [ids] below every other node, keeping their relative
  /// order. One undoable step; a silent no-op when the order is already
  /// unchanged.
  void sendNodesToBack(Set<String> ids) => _reorderNodes(ids, _ZOrder.back);

  /// Moves nodes [ids] one z-order slot forward as a block (a group
  /// passes the next node together). Already-top nodes stay put; a
  /// silent no-op when the order is unchanged.
  void bringNodesForward(Set<String> ids) =>
      _reorderNodes(ids, _ZOrder.forward);

  /// Moves nodes [ids] one z-order slot backward as a block. Already-
  /// bottom nodes stay put; a silent no-op when the order is unchanged.
  void sendNodesBackward(Set<String> ids) =>
      _reorderNodes(ids, _ZOrder.backward);

  /// Applies [operation] to the (zIndex, id)-sorted node order, then
  /// rewrites [Node.zIndex] densely as 0..n-1 (ties resolved by
  /// id). One history push, one replace, one notification — only when
  /// the resulting order differs from the current one.
  void _reorderNodes(Set<String> ids, _ZOrder operation) {
    final Document current = _container.read(latticeDocumentProvider);
    final Set<String> moved = <String>{
      for (final String id in ids)
        if (current.nodes.containsKey(id)) id,
    };
    if (moved.isEmpty) return;
    final List<String> order = current.nodes.keys.toList()
      ..sort((String a, String b) {
        final int z = current.nodes[a]!.zIndex.compareTo(
          current.nodes[b]!.zIndex,
        );
        return z != 0 ? z : a.compareTo(b);
      });
    final List<String> original = List<String>.of(order);
    final List<String> moving = <String>[
      for (final String id in order)
        if (moved.contains(id)) id,
    ];
    switch (operation) {
      case _ZOrder.front:
        order.removeWhere(moved.contains);
        order.addAll(moving);
      case _ZOrder.back:
        order.removeWhere(moved.contains);
        order.insertAll(0, moving);
      case _ZOrder.forward:
        for (var i = order.length - 2; i >= 0; i--) {
          if (moved.contains(order[i]) && !moved.contains(order[i + 1])) {
            final String held = order[i];
            order[i] = order[i + 1];
            order[i + 1] = held;
          }
        }
      case _ZOrder.backward:
        for (var i = 1; i < order.length; i++) {
          if (moved.contains(order[i]) && !moved.contains(order[i - 1])) {
            final String held = order[i];
            order[i] = order[i - 1];
            order[i - 1] = held;
          }
        }
    }
    var changed = false;
    for (var i = 0; i < original.length; i++) {
      if (order[i] != original[i]) {
        changed = true;
        break;
      }
    }
    if (!changed) return;
    final Map<String, Node> next = <String, Node>{};
    for (var i = 0; i < order.length; i++) {
      final Node node = current.nodes[order[i]]!;
      if (node.zIndex != i) next[node.id] = node.copyWith(zIndex: i);
    }
    _history.push(current);
    _container
        .read(latticeDocumentProvider.notifier)
        .replace(
          current.copyWith(nodes: <String, Node>{...current.nodes, ...next}),
        );
    notifyListeners();
  }

  /// Deletes nodes [nodeIds] plus ALL descendants (walked downward via
  /// `parentId` chains from the requested set, cycle-safe through a visited
  /// set), all edges connected to any removed node, and explicitly listed
  /// edges [edgeIds]. Nodes with `deletable: false` survive — even when
  /// listed — and so do their connected edges unless those edges are
  /// explicitly listed; explicitly listed edges with `deletable: false`
  /// survive as well. Cascade-connected edges are always pruned (their
  /// endpoints would otherwise dangle), whatever their flag.
  ///
  /// One history `push`, one `replace`, one notification, then the
  /// selection is coerced to surviving ids. Empty result → no push,
  /// no replace, no notify at all. Returns the removed objects.
  DeletedElements deleteElements({
    Set<String> nodeIds = const {},
    Set<String> edgeIds = const {},
  }) {
    final Document current = _container.read(latticeDocumentProvider);
    if (nodeIds.isEmpty && edgeIds.isEmpty) {
      return const DeletedElements();
    }
    final Map<String, List<String>> children = <String, List<String>>{};
    for (final Node node in current.nodes.values) {
      final String? parentId = node.parentId;
      if (parentId != null) {
        (children[parentId] ??= <String>[]).add(node.id);
      }
    }
    final Set<String> closure = Set<String>.of(nodeIds);
    final List<String> queue = List<String>.of(nodeIds);
    while (queue.isNotEmpty) {
      final String id = queue.removeLast();
      for (final String child in children[id] ?? const <String>[]) {
        if (closure.add(child)) queue.add(child);
      }
    }
    final Set<String> removedNodeIds = <String>{};
    for (final String id in closure) {
      final Node? node = current.nodes[id];
      if (node != null && node.deletable != false && node.locked != true) {
        removedNodeIds.add(id);
      }
    }
    final Set<String> removedEdgeIds = <String>{};
    for (final Edge edge in current.edges.values) {
      if (removedNodeIds.contains(edge.source.nodeId) ||
          removedNodeIds.contains(edge.target.nodeId)) {
        removedEdgeIds.add(edge.id);
      } else if (edgeIds.contains(edge.id) && edge.deletable != false) {
        removedEdgeIds.add(edge.id);
      }
    }
    if (removedNodeIds.isEmpty && removedEdgeIds.isEmpty) {
      return const DeletedElements();
    }
    final List<Node> removedNodes = <Node>[
      for (final String id in current.nodes.keys)
        if (removedNodeIds.contains(id)) current.nodes[id]!,
    ];
    final List<Edge> removedEdges = <Edge>[
      for (final String id in current.edges.keys)
        if (removedEdgeIds.contains(id)) current.edges[id]!,
    ];
    final Map<String, Node> nodes = Map<String, Node>.of(current.nodes)
      ..removeWhere((String id, Node _) => removedNodeIds.contains(id));
    final Map<String, Edge> edges = Map<String, Edge>.of(current.edges)
      ..removeWhere((String id, Edge _) => removedEdgeIds.contains(id));
    final Document next = current.copyWith(nodes: nodes, edges: edges);
    _history.push(current);
    _container.read(latticeDocumentProvider.notifier).replace(next);
    _coerceSelection(next);
    notifyListeners();
    if (removedNodes.isNotEmpty) {
      _callbacks?.onNodesRemoved?.call(removedNodes);
    }
    if (removedEdges.isNotEmpty) {
      _callbacks?.onEdgesRemoved?.call(removedEdges);
    }
    return DeletedElements(nodes: removedNodes, edges: removedEdges);
  }

  /// Deletes the current selection via [deleteElements]. Empty selection
  /// (or an undeletable one) → empty result, no history, no notify.
  DeletedElements deleteSelection() {
    final Selection selection = _container.read(latticeSelectionProvider);
    return deleteElements(nodeIds: selection.nodes, edgeIds: selection.edges);
  }

  /// Sets the session selection. Selection-only: never notifies
  /// controller listeners. [callbacks]' `onSelectionChange` fires once,
  /// after the provider write, only when the selection actually changed.
  void select(Set<String> nodeIds, [Set<String> edgeIds = const {}]) {
    final Selection next = Selection(
      nodes: Set<String>.of(nodeIds),
      edges: Set<String>.of(edgeIds),
    );
    final Selection current = _container.read(latticeSelectionProvider);
    _container.read(latticeSelectionProvider.notifier).setSelection(next);
    if (next != current) {
      _callbacks?.onSelectionChange?.call(next);
    }
  }

  /// Clears the session selection. Never notifies controller listeners.
  /// `onSelectionChange` fires once when the selection was non-empty.
  void deselectAll() {
    final Selection current = _container.read(latticeSelectionProvider);
    _container.read(latticeSelectionProvider.notifier).clear();
    if (!current.isEmpty) {
      _callbacks?.onSelectionChange?.call(
        _container.read(latticeSelectionProvider),
      );
    }
  }

  /// Selects all node + edge ids in the document. Never notifies
  /// controller listeners. `onSelectionChange` fires once when the
  /// selection actually changed.
  void selectAll() {
    final Document current = _container.read(latticeDocumentProvider);
    final Selection next = Selection(
      nodes: <String>{
        for (final Node node in current.nodes.values)
          if (node.hidden != true && node.selectable != false) node.id,
      },
      edges: <String>{
        for (final Edge edge in current.edges.values)
          if (edge.hidden != true && edge.selectable != false) edge.id,
      },
    );
    final Selection previous = _container.read(latticeSelectionProvider);
    _container.read(latticeSelectionProvider.notifier).setSelection(next);
    if (next != previous) {
      _callbacks?.onSelectionChange?.call(next);
    }
  }

  /// Whether [id] is a selected node.
  bool isNodeSelected(String id) =>
      _container.read(latticeSelectionProvider).nodes.contains(id);

  /// Whether [id] is a selected edge.
  bool isEdgeSelected(String id) =>
      _container.read(latticeSelectionProvider).edges.contains(id);

  /// Adds [id] to the node selection when absent and removes it when
  /// present, leaving every other selected element untouched. Unknown ids
  /// are ignored. Selection-only: never notifies controller listeners;
  /// `onSelectionChange` fires once on a real change.
  void toggleNodeSelection(String id) {
    if (!document.nodes.containsKey(id)) return;
    _toggleSelection(nodeId: id);
  }

  /// Adds [id] to the edge selection when absent and removes it when
  /// present, leaving every other selected element untouched. Unknown ids
  /// are ignored. Selection-only: never notifies controller listeners;
  /// `onSelectionChange` fires once on a real change.
  void toggleEdgeSelection(String id) {
    if (!document.edges.containsKey(id)) return;
    _toggleSelection(edgeId: id);
  }

  /// Replaces the selection with its complement over every visible,
  /// selectable node and edge. Selection-only: never notifies controller
  /// listeners; `onSelectionChange` fires once on a real change.
  void invertSelection() {
    final Document current = _container.read(latticeDocumentProvider);
    final Selection previous = _container.read(latticeSelectionProvider);
    final Set<String> nodes = <String>{
      for (final Node node in current.nodes.values)
        if (node.hidden != true && node.selectable != false) node.id,
    }..removeAll(previous.nodes);
    final Set<String> edges = <String>{
      for (final Edge edge in current.edges.values)
        if (edge.hidden != true && edge.selectable != false) edge.id,
    }..removeAll(previous.edges);
    select(nodes, edges);
  }

  /// Selects every visible, selectable edge and clears the node selection.
  /// Selection-only: never notifies controller listeners;
  /// `onSelectionChange` fires once on a real change.
  void selectAllConnections() {
    final Document current = _container.read(latticeDocumentProvider);
    select(const <String>{}, <String>{
      for (final Edge edge in current.edges.values)
        if (edge.hidden != true && edge.selectable != false) edge.id,
    });
  }

  /// Replaces the selection with every visible, selectable node whose
  /// `type` equals [type]; edges are cleared. Selection-only: never
  /// notifies controller listeners; `onSelectionChange` fires once on a
  /// real change.
  void selectByType(String type) {
    select(<String>{
      for (final Node node in document.nodes.values)
        if (node.type == type &&
            node.hidden != true &&
            node.selectable != false)
          node.id,
    });
  }

  /// Replaces the node selection with the nodes matching [predicate],
  /// which only ever sees visible, selectable nodes; edges are cleared.
  /// Selection-only: never notifies controller listeners;
  /// `onSelectionChange` fires once on a real change.
  void selectNodesWhere(bool Function(Node node) predicate) {
    select(<String>{
      for (final Node node in document.nodes.values)
        if (node.hidden != true && node.selectable != false && predicate(node))
          node.id,
    });
  }

  /// Returns the current document (same instance, no copy).
  Document save() {
    return _container.read(latticeDocumentProvider);
  }

  /// Serializes the current document (`document.toJson(encode)`).
  Map<String, Object?> toJson([EncodeNodeData? encode]) {
    return document.toJson(encode);
  }

  /// Replaces the document from [json] via [load] (hence resets history
  /// and clears the selection, with exactly one notification).
  void loadJson(Map<String, Object?> json, [DecodeNodeData? decode]) {
    load(Document.fromJson(json, decode));
  }

  /// Whether [undo] would restore a document.
  bool get canUndo => _history.canUndo;

  /// Whether [redo] would reapply a document.
  bool get canRedo => _history.canRedo;

  /// Restores the pre-image of the last document verb. Replaces the
  /// document and notifies exactly once. Coerces the selection to ids
  /// present in the restored document. No-op (no replace, no notify)
  /// when the undo stack is empty.
  void undo() {
    final Document? previous = _history.undo(
      _container.read(latticeDocumentProvider),
    );
    if (previous == null) return;
    _container.read(latticeDocumentProvider.notifier).replace(previous);
    _coerceSelection(previous);
    notifyListeners();
  }

  /// Reapplies the document undone by [undo]. Replaces the document
  /// and notifies exactly once. Coerces the selection to ids present
  /// in the restored document. No-op (no replace, no notify) when the
  /// redo stack is empty.
  void redo() {
    final Document? next = _history.redo(
      _container.read(latticeDocumentProvider),
    );
    if (next == null) return;
    _container.read(latticeDocumentProvider.notifier).replace(next);
    _coerceSelection(next);
    notifyListeners();
  }

  /// Camera/document viewport split: the camera matrix (session-side) is
  /// the live pan/zoom; the document's `viewport` is the SAVED viewport,
  /// written only by [saveViewport] (persistence needs it) and `load`.
  /// [zoomIn], [zoomOut], and [fitView] write the CAMERA only: zero
  /// document emissions, zero history, no controller notification.

  /// Whether the session is locked (reads [latticeLockProvider]). When
  /// locked, gesture starts (node drag, marquee, connect, reconnect,
  /// resize) and the camera verbs below no-op; selection taps still work.
  bool get isLocked => _container.read(latticeLockProvider);

  /// Whether gesture starts and the camera verbs are enabled: the session is
  /// unlocked AND `options.interactive` is true. Distinct from [isLocked]
  /// (a session toggle): `interactive: false` is a render-only canvas.
  /// Controller/router use only.
  @internal
  bool get gesturesEnabled => !isLocked && options.interactive;

  /// Flips the session lock. Session-only: never notifies controller
  /// listeners (controls rebuild by watching [latticeLockProvider]).
  void toggleLock() {
    _container.read(latticeLockProvider.notifier).toggle();
  }

  /// Zooms the camera in by 1.25x about the pane center (or [Offset.zero]
  /// before first layout publishes a pane size). No-op when locked or when
  /// `options.interactive` is false. Camera-only: never touches the
  /// document, never notifies.
  void zoomIn() => zoomBy(1.25);

  /// Zooms the camera out by 1/1.25x about the pane center (or
  /// [Offset.zero] before first layout publishes a pane size). No-op
  /// when locked or when `options.interactive` is false. Camera-only:
  /// never touches the document, never notifies.
  void zoomOut() => zoomBy(1 / 1.25);

  /// Applies [factor] about [focal] (pane-local screen space; the pane
  /// center by default), clamped to the option zoom bounds. Skips the
  /// write when the clamp leaves the zoom unchanged. No-op when locked or
  /// when `options.interactive` is false. Used by [zoomIn]/[zoomOut] and
  /// by the wheel handler. Camera-only: never touches the document,
  /// never notifies.
  @internal
  void zoomBy(double factor, {Offset? focal}) {
    if (!gesturesEnabled) return;
    if (factor == 1.0 || !factor.isFinite || factor <= 0) return;
    final LatticeCameraController camera = _container.read(
      latticeCameraProvider.notifier,
    );
    final double current = camera.viewport.zoom;
    if (!current.isFinite || current <= 0) return;
    final double target = (current * factor).clamp(
      options.minZoom,
      options.maxZoom,
    );
    if (target == current) return;
    camera.zoomBy(target / current, focal: focal ?? _paneCenter());
  }

  /// Frames the document content in the pane: computes the union of the
  /// document absolute rects (via [latticeAbsoluteRect] with an
  /// [Offset.zero] origin assumption — the same documented assumption as
  /// the minimap) and sets the camera viewport so the union fits the pane
  /// with [padding] logical px on each side, zoomed no higher than
  /// [maxZoom]. Empty document, unpublished pane size, fully padded-out
  /// pane, or non-finite result: silent no-op (no camera write, no
  /// notify). No-op when locked or when `options.interactive` is false.
  /// Camera-only: never touches the document, never notifies controller
  /// listeners.
  void fitView({double padding = 48, double maxZoom = 1.0}) {
    if (!gesturesEnabled) return;
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    if (nodes.isEmpty) return;
    Rect? bounds;
    for (final Node node in nodes.values) {
      if (node.hidden == true) continue;
      final Rect rect = latticeAbsoluteRect(
        nodes,
        node.id,
        defaultOrigin: Offset.zero,
      );
      bounds = bounds == null ? rect : bounds.expandToInclude(rect);
    }
    if (bounds == null) return;
    _fitBounds(bounds, padding: padding, maxZoom: maxZoom);
  }

  /// Frames the current selection — selected nodes plus the endpoint
  /// nodes of selected edges — with [fitView]'s padding and zoom rules.
  /// Empty selection, unpublished pane size, or non-finite result: silent
  /// no-op (no camera write, no notify). No-op when locked or when
  /// `options.interactive` is false. Camera-only: never notifies
  /// controller listeners.
  void fitSelectedNodes({double padding = 48, double maxZoom = 1.0}) {
    if (!gesturesEnabled) return;
    final Rect? bounds = _selectionBounds();
    if (bounds == null) return;
    _fitBounds(bounds, padding: padding, maxZoom: maxZoom);
  }

  /// Centers the camera on [nodeId]'s absolute rect: the node center maps
  /// to the pane center at the current zoom, or at [zoom] (clamped to the
  /// option zoom bounds) when given. Unknown or hidden node, unpublished
  /// pane size: silent no-op (no camera write, no notify). No-op when
  /// locked or when `options.interactive` is false. Camera-only: never
  /// notifies controller listeners.
  void centerOnNode(String nodeId, {double? zoom}) {
    if (!gesturesEnabled) return;
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    final Node? node = nodes[nodeId];
    if (node == null || node.hidden == true) return;
    _centerBounds(
      latticeAbsoluteRect(nodes, nodeId, defaultOrigin: Offset.zero),
      zoom: zoom,
    );
  }

  /// Centers the camera on the selection bounds — selected nodes plus the
  /// endpoint nodes of selected edges — at the current zoom, or at [zoom]
  /// (clamped to the option zoom bounds) when given. Empty selection,
  /// unpublished pane size: silent no-op (no camera write, no notify).
  /// No-op when locked or when `options.interactive` is false.
  /// Camera-only: never notifies controller listeners.
  void centerOnSelection({double? zoom}) {
    if (!gesturesEnabled) return;
    final Rect? bounds = _selectionBounds();
    if (bounds == null) return;
    _centerBounds(bounds, zoom: zoom);
  }

  /// Restores the default camera: offset zero, zoom 1 (clamped to the
  /// option zoom bounds). No-op when locked or when
  /// `options.interactive` is false. Camera-only: never notifies
  /// controller listeners.
  void resetViewport() {
    if (!gesturesEnabled) return;
    _container
        .read(latticeCameraProvider.notifier)
        .setViewport(
          ViewportValue(zoom: 1.0.clamp(options.minZoom, options.maxZoom)),
        );
  }

  /// Union of the selected node rects and the endpoint-node rects of the
  /// selected edges (hidden nodes skipped); null when that set is empty.
  Rect? _selectionBounds() {
    final Document document = _container.read(latticeDocumentProvider);
    final Selection selection = _container.read(latticeSelectionProvider);
    Rect? bounds;
    void addNode(String id) {
      final Node? node = document.nodes[id];
      if (node == null || node.hidden == true) return;
      final Rect rect = latticeAbsoluteRect(
        document.nodes,
        id,
        defaultOrigin: Offset.zero,
      );
      bounds = bounds == null ? rect : bounds!.expandToInclude(rect);
    }

    selection.nodes.forEach(addNode);
    for (final String edgeId in selection.edges) {
      final Edge? edge = document.edges[edgeId];
      if (edge == null) continue;
      addNode(edge.source.nodeId);
      addNode(edge.target.nodeId);
    }
    return bounds;
  }

  /// Frames [content] in the pane with [padding] on each side, zoomed no
  /// higher than [maxZoom] and clamped to the option zoom bounds. Silent
  /// no-op when the pane size is unpublished or the result is unusable.
  void _fitBounds(
    Rect content, {
    required double padding,
    required double maxZoom,
  }) {
    final Size? pane = _container.read(latticePaneSizeProvider);
    if (pane == null) return;
    final double contentWidth = content.width == 0 ? 1 : content.width;
    final double contentHeight = content.height == 0 ? 1 : content.height;
    final double availableWidth = pane.width - padding * 2;
    final double availableHeight = pane.height - padding * 2;
    if (availableWidth <= 0 || availableHeight <= 0) return;
    final double upper = math.min(math.max(maxZoom, 0.0), options.maxZoom);
    final double zoom = math
        .min(
          math.min(
            availableWidth / contentWidth,
            availableHeight / contentHeight,
          ),
          upper,
        )
        .clamp(options.minZoom, options.maxZoom);
    if (zoom <= 0 || !zoom.isFinite) return;
    final Offset paneCenter = Offset(pane.width / 2, pane.height / 2);
    _container
        .read(latticeCameraProvider.notifier)
        .setViewport(
          ViewportValue(offset: paneCenter - content.center * zoom, zoom: zoom),
        );
  }

  /// Maps [bounds]'s center to the pane center at [zoom] (clamped to the
  /// option zoom bounds) or at the current zoom. Silent no-op before the
  /// pane size is published or when the zoom is unusable.
  void _centerBounds(Rect bounds, {double? zoom}) {
    final Size? pane = _container.read(latticePaneSizeProvider);
    if (pane == null) return;
    final double current = _container
        .read(latticeCameraProvider.notifier)
        .viewport
        .zoom;
    final double target = (zoom ?? current).clamp(
      options.minZoom,
      options.maxZoom,
    );
    if (target <= 0 || !target.isFinite) return;
    final Offset paneCenter = Offset(pane.width / 2, pane.height / 2);
    _container
        .read(latticeCameraProvider.notifier)
        .setViewport(
          ViewportValue(
            offset: paneCenter - bounds.center * target,
            zoom: target,
          ),
        );
  }

  /// Copies the live camera viewport into the document with one
  /// history-free `replace` + notify. No-op (no replace, no notify) when
  /// the document viewport already equals the camera viewport.
  /// `onViewportChange` fires once with the committed viewport.
  void saveViewport() {
    final ViewportValue viewport = _container
        .read(latticeCameraProvider.notifier)
        .viewport;
    final Document current = _container.read(latticeDocumentProvider);
    if (current.viewport == viewport) return;
    _container
        .read(latticeDocumentProvider.notifier)
        .replace(current.copyWith(viewport: viewport));
    notifyListeners();
    _callbacks?.onViewportChange?.call(viewport);
  }

  /// Pane center in screen px, or [Offset.zero] before [LatticeCanvas]
  /// publishes its first layout size.
  Offset _paneCenter() {
    final Size? pane = _container.read(latticePaneSizeProvider);
    if (pane == null) return Offset.zero;
    return Offset(pane.width / 2, pane.height / 2);
  }

  /// Drops selected node/edge ids absent from [document] via
  /// [select] (which skips emission when nothing changes).
  void _coerceSelection(Document document) {
    final Selection selection = _container.read(latticeSelectionProvider);
    if (selection.isEmpty) return;
    final Set<String> nodes = <String>{
      for (final String id in selection.nodes)
        if (document.nodes.containsKey(id)) id,
    };
    final Set<String> edges = <String>{
      for (final String id in selection.edges)
        if (document.edges.containsKey(id)) id,
    };
    select(nodes, edges);
  }

  /// Stores the selected nodes plus the edges fully inside the selection
  /// (both endpoints selected) into the clipboard. An empty selection
  /// clears the payload. Never touches history, never notifies.
  void copySelection() {
    final Document current = _container.read(latticeDocumentProvider);
    final Selection selection = _container.read(latticeSelectionProvider);
    if (selection.isEmpty) {
      _clipboard.store(nodes: const [], edges: const []);
      _clipboardAnchor = null;
      _clipboardEdgeCount = 0;
      return;
    }
    final List<Node> nodes = <Node>[
      for (final String id in selection.nodes)
        if (current.nodes[id] case final Node node) node,
    ];
    if (nodes.isEmpty) {
      _clipboard.store(nodes: const [], edges: const []);
      _clipboardAnchor = null;
      _clipboardEdgeCount = 0;
      return;
    }
    final Set<String> nodeIds = <String>{
      for (final Node node in nodes) node.id,
    };
    final List<Edge> edges = <Edge>[
      for (final Edge edge in current.edges.values)
        if (nodeIds.contains(edge.source.nodeId) &&
            nodeIds.contains(edge.target.nodeId))
          edge,
    ];
    _clipboard.store(nodes: nodes, edges: edges);
    var left = double.infinity;
    var top = double.infinity;
    for (final Node node in nodes) {
      if (node.position.dx < left) left = node.position.dx;
      if (node.position.dy < top) top = node.position.dy;
    }
    _clipboardAnchor = Offset(left, top);
    _clipboardEdgeCount = edges.length;
  }

  /// Pastes the clipboard payload with its anchor at [at] (delta =
  /// `at - payloadAnchor`) as ONE history entry, then selects the new
  /// nodes. No-op (no history, no notify) when the clipboard is empty.
  /// Notifies listeners exactly once.
  void paste({required Offset at}) {
    final Offset? anchor = _clipboardAnchor;
    if (!_clipboard.hasPayload || anchor == null) return;
    _pasteAt(at - anchor);
  }

  /// Copies the selection then pastes it at +40,+40 as ONE history entry.
  /// No-op (no history, no notify) on an empty selection.
  void duplicateSelection() {
    copySelection();
    final Offset? anchor = _clipboardAnchor;
    if (!_clipboard.hasPayload || anchor == null) return;
    _pasteAt(const Offset(40, 40));
  }

  /// Pastes the clipboard payload shifted by [delta]: one history push,
  /// one replace, one notification, then selects the new nodes. Fresh ids
  /// (`node_copy_<n>` / `edge_copy_<n>`) come from the monotonic counter,
  /// skipping ids already present in the target document.
  void _pasteAt(Offset delta) {
    final Document current = _container.read(latticeDocumentProvider);
    final Set<String> taken = <String>{
      ...current.nodes.keys,
      ...current.edges.keys,
    };
    String freshNodeId() {
      while (true) {
        final String id = 'node_copy_${++_copyCounter}';
        if (taken.add(id)) return id;
      }
    }

    String freshEdgeId() {
      while (true) {
        final String id = 'edge_copy_${++_copyCounter}';
        if (taken.add(id)) return id;
      }
    }

    final int edgeCount = _clipboardEdgeCount;
    // The clipboard protocol takes the first set element as the node id
    // and pools leftovers for edges: mint the full edge pool on the first
    // call only, singletons thereafter, so a paste of N nodes + E edges
    // advances the counter by exactly N + E (no per-node burn).
    var firstFreshCall = true;
    final pasted = _clipboard.paste(
      delta: delta,
      freshIds: () {
        final Set<String> ids = <String>{freshNodeId()};
        if (firstFreshCall) {
          firstFreshCall = false;
          for (var i = 0; i < edgeCount; i++) {
            ids.add(freshEdgeId());
          }
        }
        return ids;
      },
    );
    final Map<String, Node> nodes = Map<String, Node>.of(current.nodes);
    for (final Node node in pasted.nodes) {
      nodes[node.id] = node;
    }
    final Map<String, Edge> edges = Map<String, Edge>.of(current.edges);
    for (final Edge edge in pasted.edges) {
      edges[edge.id] = edge;
    }
    final Document next = current.copyWith(nodes: nodes, edges: edges);
    if (next == current) return;
    _history.push(current);
    _container.read(latticeDocumentProvider.notifier).replace(next);
    select(<String>{for (final Node node in pasted.nodes) node.id});
    notifyListeners();
  }

  /// Marks the controller as mounted. Canvas use only.
  @internal
  void attach() {
    if (_attached) return;
    _attached = true;
    notifyListeners();
  }

  /// Marks the controller as unmounted. Canvas use only.
  @internal
  void detach() {
    if (!_attached || _disposed) return;
    _attached = false;
    notifyListeners();
  }

  /// Converts a screen-space point to flow coordinates via the inverse
  /// camera matrix. Canvas/router use only.
  @internal
  Offset screenToFlow(Offset screen) {
    final Matrix4 matrix = _container.read(latticeCameraProvider);
    if (matrix.determinant() == 0.0) return screen;
    return MatrixUtils.transformPoint(Matrix4.inverted(matrix), screen);
  }

  /// Document [nodes] overlaid with the active drag session's live
  /// geometry. Pointer hit tests resolve through this so a press always
  /// lands on the node as drawn, never on its stale document rect.
  Map<String, Node> _visualNodes(Map<String, Node> nodes) {
    final DragState drag = _container.read(latticeDragProvider);
    if (drag.livePositions.isEmpty && drag.liveSizes.isEmpty) return nodes;
    return latticeLiveNodes(nodes, drag.livePositions, drag.liveSizes);
  }

  /// Commits whatever session is still live (a pointer-up lost to focus
  /// or capture loss, or a canvas teardown, leaves the drag state behind)
  /// so the next gesture anchors from the document the user sees.
  void _settleActiveSession() {
    final DragState drag = _container.read(latticeDragProvider);
    if (!drag.isActive) return;
    if (_resizeNodeId != null) {
      endResize();
    } else if (drag.ids.isNotEmpty) {
      endNodeDrag();
    } else {
      // Marquee / connect sessions carry no committed geometry.
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
    }
  }

  /// Hit-tests [screenPosition] against selectable nodes first, then
  /// selectable edges (within a zoom-adjusted tolerance). Nodes win
  /// because they paint above edges. Selects exactly the hit element;
  /// clears the selection on empty space (single emission; no-op when
  /// empty). Selection-only: never notifies controller listeners; goes
  /// through [select]/[deselectAll], so `onSelectionChange` fires on a
  /// real change.
  void tapAt(Offset screenPosition) => tapAtScreen(screenPosition);

  /// [tapAt] with modifier-aware selection: when [additive] is true, a
  /// hit node or edge is toggled in the current selection instead of
  /// replacing it, and a tap on empty space keeps the selection.
  /// Selection-only: never notifies controller listeners. Router use only.
  @internal
  void tapAtScreen(Offset screenPosition, {bool additive = false}) {
    final Document document = _container.read(latticeDocumentProvider);
    final Map<String, Node> nodes = _visualNodes(document.nodes);
    _hitIndex.sync(nodes, defaultOrigin: Offset.zero);
    final Offset flow = screenToFlow(screenPosition);
    final String? node = _hitNodeAt(nodes, flow, selectableOnly: true);
    if (node != null) {
      if (additive) {
        _toggleSelection(nodeId: node);
      } else {
        select(<String>{node});
      }
      return;
    }
    final String? edge = _hitEdgeAt(document, nodes, flow);
    if (edge != null) {
      if (additive) {
        _toggleSelection(edgeId: edge);
      } else {
        select(const <String>{}, <String>{edge});
      }
      return;
    }
    if (!additive) deselectAll();
  }

  /// Adds [nodeId] or [edgeId] to the selection when absent, removes it
  /// when present; leaves every other selected element untouched.
  void _toggleSelection({String? nodeId, String? edgeId}) {
    final Selection current = _container.read(latticeSelectionProvider);
    final Set<String> nodes = Set<String>.of(current.nodes);
    final Set<String> edges = Set<String>.of(current.edges);
    if (nodeId != null) {
      if (!nodes.remove(nodeId)) nodes.add(nodeId);
    } else if (edgeId != null) {
      if (!edges.remove(edgeId)) edges.add(edgeId);
    }
    select(nodes, edges);
  }

  /// Index-backed node hit test for the gesture router. Applies the
  /// same hidden/`zIndex`/id pick rule as [tapAt], with optional flag
  /// filters. Router use only.
  @internal
  String? nodeIdAtScreen(
    Offset screen, {
    bool selectableOnly = false,
    bool draggableOnly = false,
    bool hoverableOnly = false,
  }) {
    final Map<String, Node> nodes = _visualNodes(
      _container.read(latticeDocumentProvider).nodes,
    );
    if (nodes.isEmpty) return null;
    _hitIndex.sync(nodes, defaultOrigin: Offset.zero);
    return _hitNodeAt(
      nodes,
      screenToFlow(screen),
      selectableOnly: selectableOnly,
      draggableOnly: draggableOnly,
      hoverableOnly: hoverableOnly,
    );
  }

  /// Topmost handle whose hit box contains [screen], or `null`.
  ///
  /// Unlike [nodeIdAtScreen] the probe is not gated on the node body:
  /// handles straddle (or extend past) the node border, so a press on
  /// the bottom source handle lands outside the node rect. Applies the
  /// same hidden/`zIndex`/id pick rule and skips nodes whose
  /// `connectable` is false or that are `locked` (their handles are
  /// visible but inert, so presses fall through to selection).
  @internal
  Endpoint? handleAtScreen(Offset screen) {
    final Map<String, Node> nodes = _visualNodes(
      _container.read(latticeDocumentProvider).nodes,
    );
    if (nodes.isEmpty) return null;
    final Offset flow = screenToFlow(screen);
    Endpoint? best;
    int bestZ = 0;
    for (final MapEntry<String, Node> nodeEntry in nodes.entries) {
      final Node node = nodeEntry.value;
      if (node.hidden == true ||
          node.connectable == false ||
          node.locked == true) {
        continue;
      }
      final Map<String, Handle> handles = node.resolveHandles();
      if (handles.isEmpty) continue;
      final Offset topLeft = latticeAbsoluteTopLeft(
        nodes,
        nodeEntry.key,
        defaultOrigin: Offset.zero,
      );
      for (final MapEntry<String, Handle> handleEntry in handles.entries) {
        if (!latticeHandleHitTest(
          flow,
          center: latticeHandleCenter(topLeft, handleEntry.value),
          size: handleEntry.value.size,
        )) {
          continue;
        }
        final String id = nodeEntry.key;
        if (best == null ||
            node.zIndex > bestZ ||
            (node.zIndex == bestZ && id.compareTo(best.nodeId) < 0)) {
          best = Endpoint(nodeId: id, handleId: handleEntry.key);
          bestZ = node.zIndex;
        }
        break;
      }
    }
    return best;
  }

  /// Flow-space (world) center of handle [handleId] on [nodeId], or
  /// `null` when the node or handle does not exist.
  ///
  /// Resolves synthesized default handles like
  /// [Node.resolveHandles] (`source`/`target` on the default
  /// node types) and includes parent offsets, so the result matches
  /// where the connect/reconnect flows anchor their live end.
  Offset? portWorldPosition(String nodeId, String handleId) {
    final Map<String, Node> nodes = document.nodes;
    final Node? node = nodes[nodeId];
    if (node == null) return null;
    final Handle? handle = node.resolveHandles()[handleId];
    if (handle == null) return null;
    final Offset topLeft = latticeAbsoluteTopLeft(
      nodes,
      nodeId,
      defaultOrigin: Offset.zero,
    );
    return latticeHandleCenter(topLeft, handle);
  }

  /// Topmost edge whose path passes under [screen], or `null`. Same
  /// tolerance and pick rule as [tapAtScreen], but includes visible
  /// `selectable: false` edges so pointer details can target them. Router
  /// use only.
  @internal
  String? edgeIdAtScreen(Offset screen) {
    final Document document = _container.read(latticeDocumentProvider);
    if (document.edges.isEmpty) return null;
    return _hitEdgeAt(
      document,
      _visualNodes(document.nodes),
      screenToFlow(screen),
      honorSelectable: false,
    );
  }

  /// Handle of [nodeId] whose hit box contains [screen], or `null`.
  ///
  /// Restricted to one node so the router can resolve hover cursors from
  /// the already-hovered node instead of probing every node per move.
  /// Skips hidden nodes and nodes whose `connectable` is false or that
  /// are `locked`. Router use only.
  @internal
  Endpoint? handleAtScreenForNode(String nodeId, Offset screen) {
    final Map<String, Node> nodes = _visualNodes(
      _container.read(latticeDocumentProvider).nodes,
    );
    final Node? node = nodes[nodeId];
    if (node == null ||
        node.hidden == true ||
        node.connectable == false ||
        node.locked == true) {
      return null;
    }
    final Map<String, Handle> handles = node.resolveHandles();
    if (handles.isEmpty) return null;
    final Offset flow = screenToFlow(screen);
    final Offset topLeft = latticeAbsoluteTopLeft(
      nodes,
      nodeId,
      defaultOrigin: Offset.zero,
    );
    for (final MapEntry<String, Handle> handleEntry in handles.entries) {
      if (latticeHandleHitTest(
        flow,
        center: latticeHandleCenter(topLeft, handleEntry.value),
        size: handleEntry.value.size,
      )) {
        return Endpoint(nodeId: nodeId, handleId: handleEntry.key);
      }
    }
    return null;
  }

  /// The visible viewport in flow coordinates, or `null` before
  /// [LatticeCanvas] publishes its first layout size. Inverts the live
  /// camera matrix over the pane rect, so it tracks mid-gesture pan/zoom.
  Rect? get visibleFlowBounds {
    final Size? pane = _container.read(latticePaneSizeProvider);
    if (pane == null) return null;
    final Matrix4 matrix = _container.read(latticeCameraProvider);
    if (matrix.determinant() == 0.0) return null;
    return MatrixUtils.inverseTransformRect(matrix, Offset.zero & pane);
  }

  /// Whether [flowPoint] falls inside [visibleFlowBounds]. False before
  /// the pane size is published.
  bool isPointVisible(Offset flowPoint) {
    final Rect? bounds = visibleFlowBounds;
    return bounds != null && bounds.contains(flowPoint);
  }

  /// Whether [flowRect] overlaps [visibleFlowBounds]. False before the
  /// pane size is published.
  bool isRectVisible(Rect flowRect) {
    final Rect? bounds = visibleFlowBounds;
    return bounds != null && bounds.overlaps(flowRect);
  }

  /// Ids of visible (non-hidden) nodes whose absolute rect overlaps
  /// [flowRect]. Index-backed; uses the same [Offset.zero] default-origin
  /// assumption as [fitView].
  Set<String> nodesInRect(Rect flowRect) {
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    if (nodes.isEmpty) return <String>{};
    _hitIndex.sync(nodes, defaultOrigin: Offset.zero);
    return <String>{
      for (final String id in _hitIndex.queryNodes(flowRect))
        if (nodes[id]?.hidden != true) id,
    };
  }

  /// Topmost visible node whose absolute rect contains [flowPoint], or
  /// `null`. Same index probe and zIndex/id pick rule as taps, but
  /// ignores the `selectable` flag (queries report geometry, not
  /// selection eligibility). Edges and handles are not considered.
  String? nodeAt(Offset flowPoint) {
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    if (nodes.isEmpty) return null;
    _hitIndex.sync(nodes, defaultOrigin: Offset.zero);
    return _hitNodeAt(nodes, flowPoint);
  }

  /// Ids of visible edges whose painted path bounds overlap [flowRect].
  /// `selectable: false` edges are included; edges with missing or hidden
  /// endpoint nodes are skipped.
  Set<String> edgesInBounds(Rect flowRect) {
    final Document document = _container.read(latticeDocumentProvider);
    if (document.edges.isEmpty) return <String>{};
    final Set<String> ids = <String>{};
    for (final Edge edge in document.edges.values) {
      if (edge.hidden == true) continue;
      final Path? path = _edgePathFor(document.nodes, edge);
      if (path != null && path.getBounds().overlaps(flowRect)) {
        ids.add(edge.id);
      }
    }
    return ids;
  }

  /// Topmost visible edge whose painted path passes within [tolerance]
  /// flow px of [flowPoint] (default: the 8-screen-px tap tolerance at
  /// the current zoom), or `null`. `selectable: false` edges are
  /// included, matching pointer-detail targeting.
  String? edgeAt(Offset flowPoint, {double? tolerance}) {
    final Document document = _container.read(latticeDocumentProvider);
    if (document.edges.isEmpty) return null;
    return _hitEdgeAt(
      document,
      document.nodes,
      flowPoint,
      honorSelectable: false,
      tolerance: tolerance,
    );
  }

  /// Starts a node drag for [id]. When [id] is already part of a
  /// multi-node selection the whole selection drags together (nodes
  /// nested under another dragged node are excluded — their absolute
  /// position already follows the ancestor). Otherwise [id] is selected
  /// first when selectable (tap-then-drag in one gesture). Unknown,
  /// hidden, or `draggable: false` ids are a no-op. An orphaned session
  /// is committed first (that commit may notify); starting the drag
  /// itself never notifies controller listeners.
  void beginNodeDrag(String id) {
    if (!gesturesEnabled) return;
    // Validate before settling: an unknown or inert id is a full no-op
    // and must not disturb an active session.
    final Node? candidate = _container.read(latticeDocumentProvider).nodes[id];
    if (candidate == null ||
        candidate.hidden == true ||
        candidate.draggable == false ||
        candidate.locked == true) {
      return;
    }
    _settleActiveSession();
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    _hitIndex.sync(nodes, defaultOrigin: Offset.zero);
    final Node node = nodes[id]!;
    final Selection selection = _container.read(latticeSelectionProvider);
    if (!selection.nodes.contains(id)) {
      if (node.selectable != false) select(<String>{id});
      _startNodeDrag(<String>[id], nodes);
      return;
    }
    final List<String> candidates = <String>[
      for (final String selectedId in selection.nodes)
        if (nodes[selectedId] case final Node selectedNode
            when selectedNode.hidden != true &&
                selectedNode.draggable != false &&
                selectedNode.locked != true)
          selectedId,
    ];
    final List<String> dragIds = _topLevelIds(candidates, nodes);
    if (dragIds.isEmpty) return;
    _startNodeDrag(dragIds, nodes);
  }

  void _startNodeDrag(List<String> ids, Map<String, Node> nodes) {
    _dragStartPositions = <String, Offset>{
      for (final String id in ids) id: nodes[id]!.position,
    };
    _dragAccumulated = Offset.zero;
    _container
        .read(latticeDragProvider.notifier)
        .set(
          DragState.node(
            ids: ids.toSet(),
            livePositions: Map<String, Offset>.of(_dragStartPositions),
          ),
        );
  }

  /// Drops ids whose `parentId` chain reaches another id in [ids]:
  /// dragging the ancestor already moves them in absolute space.
  List<String> _topLevelIds(List<String> ids, Map<String, Node> nodes) {
    final Set<String> idSet = ids.toSet();
    return <String>[
      for (final String id in ids)
        if (!hasAncestorIn(nodes, id, idSet)) id,
    ];
  }

  /// Advances the active node drag by [screenDelta], converted to a flow
  /// delta via the current zoom (`flowDelta = screenDelta / zoom`).
  /// Deltas accumulate onto the drag-start document positions stored by
  /// [beginNodeDrag]. With `snapToGrid`, every node shifts by one shared
  /// residual so the whole drag lands on the grid without changing the
  /// nodes' relative spacing. No-op unless a node drag is active.
  void updateNodeDrag(Offset screenDelta) {
    final DragState drag = _container.read(latticeDragProvider);
    if (!drag.isActive || drag.ids.isEmpty) return;
    final Matrix4 matrix = _container.read(latticeCameraProvider);
    final double zoom = ViewportValue.fromMatrix(matrix).zoom;
    final double scale = zoom == 0.0 ? 1.0 : zoom;
    _dragAccumulated += screenDelta / scale;
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    final Offset snapOffset = _dragSnapOffset(drag);
    final Map<String, Offset> live = <String, Offset>{};
    for (final String id in drag.ids) {
      final Node? node = nodes[id];
      final Offset target =
          (_dragStartPositions[id] ??
              drag.livePositions[id] ??
              node?.position ??
              Offset.zero) +
          _dragAccumulated +
          snapOffset;
      if (node == null) {
        live[id] = target;
        continue;
      }
      final Rect? allowed = latticeAllowedExtentRect(nodes, node);
      live[id] = allowed == null
          ? target
          : latticeClampPositionToExtent(
              node,
              target,
              allowed,
              defaultOrigin: Offset.zero,
            );
    }
    // Ancestor growth is recomputed from the document every update: a
    // frame whose drag no longer overflows an expanded ancestor reverts
    // that ancestor's live position and size together, and a release
    // never commits growth the return trip already undid. A resize
    // session's seeded sizes are not drag growth, so they carry over.
    final Map<String, Size> liveSizes = _resizeNodeId == null
        ? <String, Size>{}
        : Map<String, Size>.of(drag.liveSizes);
    _applyParentExpansions(nodes, live, liveSizes);
    _container
        .read(latticeDragProvider.notifier)
        .set(
          DragState.node(
            ids: drag.ids,
            livePositions: live,
            liveSizes: liveSizes,
          ),
        );
  }

  /// Shared grid residual for the active drag (zero when snapping is
  /// off): the first dragged node's unclamped target snaps to the grid
  /// and every node shifts by the same amount, preserving relative
  /// spacing.
  Offset _dragSnapOffset(DragState drag) {
    if (!options.snapToGrid) return Offset.zero;
    final String firstId = drag.ids.first;
    final Offset start =
        _dragStartPositions[firstId] ??
        drag.livePositions[firstId] ??
        Offset.zero;
    final Offset target = start + _dragAccumulated;
    return _snapPosition(target) - target;
  }

  /// Nearest grid intersection to [position] (both axes).
  Offset _snapPosition(Offset position) {
    final Size grid = options.snapGrid;
    return Offset(
      _snapValue(position.dx, grid.width),
      _snapValue(position.dy, grid.height),
    );
  }

  static double _snapValue(double value, double step) =>
      step <= 0 ? value : (value / step).roundToDouble() * step;

  /// Merges live `expandParent` growth into [positions]/[sizes].
  ///
  /// Grown ancestors get their new geometry; every direct child of a
  /// grown ancestor is shifted by the ancestor's top-left delta so its
  /// absolute position stays put.
  void _applyParentExpansions(
    Map<String, Node> nodes,
    Map<String, Offset> positions,
    Map<String, Size> sizes,
  ) {
    final Map<String, ({Offset position, Size size})> expansions =
        latticeParentExpansions(
          nodes,
          positions,
          sizes,
          defaultOrigin: Offset.zero,
        );
    if (expansions.isEmpty) return;
    for (final MapEntry(
          key: String id,
          value: ({Offset position, Size size}) geometry,
        )
        in expansions.entries) {
      positions[id] = geometry.position;
      sizes[id] = geometry.size;
    }
    for (final MapEntry(
          key: String id,
          value: ({Offset position, Size size}) geometry,
        )
        in expansions.entries) {
      final Node? node = nodes[id];
      if (node == null) continue;
      final Offset origin = node.origin ?? Offset.zero;
      final Offset shift =
          node.position -
          Offset(origin.dx * node.size.width, origin.dy * node.size.height) -
          geometry.position +
          Offset(
            origin.dx * geometry.size.width,
            origin.dy * geometry.size.height,
          );
      if (shift == Offset.zero) continue;
      for (final Node child in nodes.values) {
        if (child.parentId != id) continue;
        positions[child.id] = (positions[child.id] ?? child.position) + shift;
      }
    }
  }

  /// Commits the active node drag to the document via `replace` (one
  /// notification) and resets the drag to idle. Every live entry is
  /// applied — including `expandParent` ancestors grown during the
  /// drag — so undo restores the whole move in one step. Skips the
  /// commit — and the notification — when nothing moved. No-op unless a
  /// node drag is active.
  void endNodeDrag() {
    final DragState drag = _container.read(latticeDragProvider);
    if (!drag.isActive || drag.ids.isEmpty) return;
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    final Map<String, Node> next = Map<String, Node>.of(nodes);
    var moved = false;
    for (final MapEntry(key: String id, value: Offset live)
        in drag.livePositions.entries) {
      final Node? current = next[id];
      if (current == null || live == current.position) continue;
      moved = true;
      next[id] = current.copyWith(position: live);
    }
    for (final MapEntry(key: String id, value: Size live)
        in drag.liveSizes.entries) {
      final Node? current = next[id];
      if (current == null || live == current.size) continue;
      moved = true;
      next[id] = current.copyWith(size: live);
    }
    _dragStartPositions = const <String, Offset>{};
    _dragAccumulated = Offset.zero;
    if (moved) {
      final Document current = _container.read(latticeDocumentProvider);
      _history.coalescePush(current);
      _container
          .read(latticeDocumentProvider.notifier)
          .replace(current.copyWith(nodes: next));
      notifyListeners();
    }
    _container.read(latticeDragProvider.notifier).set(const DragState.idle());
  }

  /// Starts a resize session for node [id] via [handle], recording the
  /// drag-start document size/position and seeding the drag state with
  /// both the live position and the live size. Requires the node to
  /// exist, be resizable (`resizable ?? false` — default off), and not
  /// be locked; otherwise a silent no-op (no drag state, no history, no
  /// notify). An orphaned session is committed first (that commit may
  /// notify); starting the resize itself never notifies.
  void beginResize(String id, ResizeHandle handle) {
    if (!gesturesEnabled) return;
    // Validate before settling: an invalid id must not disturb an
    // active session.
    final Node? candidate = _container.read(latticeDocumentProvider).nodes[id];
    if (candidate == null ||
        candidate.hidden == true ||
        candidate.resizable != true ||
        candidate.locked == true) {
      return;
    }
    _settleActiveSession();
    final Node node = _container.read(latticeDocumentProvider).nodes[id]!;
    _resizeNodeId = id;
    _resizeHandle = handle;
    _resizeStartSize = node.size;
    _resizeStartPosition = node.position;
    _resizeAccumulated = Offset.zero;
    _container
        .read(latticeDragProvider.notifier)
        .set(
          DragState.node(
            ids: <String>{id},
            livePositions: <String, Offset>{id: node.position},
            liveSizes: <String, Size>{id: node.size},
          ),
        );
  }

  /// Advances the active resize session by [screenDelta], converted to a
  /// flow delta via the current zoom (`flowDelta = screenDelta / zoom`).
  /// The new size is the drag-start size plus the signed accumulated
  /// delta per handle direction (right/bottom grow with +, left/top grow
  /// with − and shift the position so the opposite edge stays fixed),
  /// clamped to `minSize` / `maxSize` / the canvas max; `keepAspectRatio`
  /// locks the drag-start ratio, scaling by the dominant axis. Position
  /// shifts only for left/top handles. Writes go to the drag session
  /// (live) only: zero document emissions, zero history, no notify.
  /// No-op unless a resize session is active.
  void updateResize(Offset screenDelta) {
    final String? id = _resizeNodeId;
    final ResizeHandle? handle = _resizeHandle;
    final Size? startSize = _resizeStartSize;
    final Offset? startPosition = _resizeStartPosition;
    if (id == null ||
        handle == null ||
        startSize == null ||
        startPosition == null) {
      return;
    }
    final DragState drag = _container.read(latticeDragProvider);
    if (!drag.isActive || !drag.ids.contains(id)) return;
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    final Node? node = nodes[id];
    if (node == null) return;
    final Matrix4 matrix = _container.read(latticeCameraProvider);
    final double zoom = ViewportValue.fromMatrix(matrix).zoom;
    final double scale = zoom == 0.0 ? 1.0 : zoom;
    _resizeAccumulated += screenDelta / scale;
    final double dx = _resizeAccumulated.dx;
    final double dy = _resizeAccumulated.dy;
    double deltaWidth = 0;
    double deltaHeight = 0;
    var west = false;
    var north = false;
    switch (handle) {
      case ResizeHandle.topLeft:
        deltaWidth = -dx;
        deltaHeight = -dy;
        west = true;
        north = true;
      case ResizeHandle.top:
        deltaHeight = -dy;
        north = true;
      case ResizeHandle.topRight:
        deltaWidth = dx;
        deltaHeight = -dy;
        north = true;
      case ResizeHandle.right:
        deltaWidth = dx;
      case ResizeHandle.bottomRight:
        deltaWidth = dx;
        deltaHeight = dy;
      case ResizeHandle.bottom:
        deltaHeight = dy;
      case ResizeHandle.bottomLeft:
        deltaWidth = -dx;
        deltaHeight = dy;
        west = true;
      case ResizeHandle.left:
        deltaWidth = -dx;
        west = true;
    }
    double width = startSize.width + deltaWidth;
    double height = startSize.height + deltaHeight;
    if (options.snapToGrid) {
      // Snap only the edges the handle moves, in absolute flow space, so
      // fixed edges stay put (the pointer snaps, not the rect). Child
      // rects convert through their parent's origin.
      final Size grid = options.snapGrid;
      final String? parentId = node.parentId;
      final Offset parentOrigin = parentId == null
          ? Offset.zero
          : latticeAbsoluteTopLeft(nodes, parentId, defaultOrigin: Offset.zero);
      final double absLeft = parentOrigin.dx + startPosition.dx;
      final double absTop = parentOrigin.dy + startPosition.dy;
      final bool movesEast =
          !west &&
          (handle == ResizeHandle.topRight ||
              handle == ResizeHandle.right ||
              handle == ResizeHandle.bottomRight);
      final bool movesSouth =
          !north &&
          (handle == ResizeHandle.bottomLeft ||
              handle == ResizeHandle.bottomRight ||
              handle == ResizeHandle.bottom);
      if (movesEast) {
        width = _snapValue(absLeft + width, grid.width) - absLeft;
      } else if (west) {
        width =
            absLeft +
            startSize.width -
            _snapValue(absLeft + startSize.width - width, grid.width);
      }
      if (movesSouth) {
        height = _snapValue(absTop + height, grid.height) - absTop;
      } else if (north) {
        height =
            absTop +
            startSize.height -
            _snapValue(absTop + startSize.height - height, grid.height);
      }
    }
    if (node.keepAspectRatio && startSize.width > 0 && startSize.height > 0) {
      final double ratio = startSize.width / startSize.height;
      if (deltaWidth.abs() >= deltaHeight.abs()) {
        height = width / ratio;
      } else {
        width = height * ratio;
      }
    }
    // Floors/ceilings come from LatticeOptions: per-node minSize/maxSize
    // win, with the options bounds as the canvas-wide fallback.
    final Size minFallback = Size(options.resizeMinSize, options.resizeMinSize);
    final Size canvasMax = Size(options.resizeMaxSize, options.resizeMaxSize);
    final Size minSize = node.minSize ?? minFallback;
    final double maxWidth = math.min(
      node.maxSize?.width ?? canvasMax.width,
      canvasMax.width,
    );
    final double maxHeight = math.min(
      node.maxSize?.height ?? canvasMax.height,
      canvasMax.height,
    );
    width = width.clamp(minSize.width, math.max(maxWidth, minSize.width));
    height = height.clamp(minSize.height, math.max(maxHeight, minSize.height));
    var left = startPosition.dx;
    var top = startPosition.dy;
    if (west) left += startSize.width - width;
    if (north) top += startSize.height - height;
    var rect = Rect.fromLTWH(left, top, width, height);
    final Rect? allowed = latticeAllowedExtentRect(nodes, node);
    if (allowed != null) {
      rect = latticeClampResizeRect(rect, allowed, minSize: minSize);
    }
    final Map<String, Offset> livePositions = <String, Offset>{
      id: rect.topLeft,
    };
    final Map<String, Size> liveSizes = <String, Size>{id: rect.size};
    _applyParentExpansions(nodes, livePositions, liveSizes);
    _container
        .read(latticeDragProvider.notifier)
        .set(
          DragState.node(
            ids: <String>{id},
            livePositions: livePositions,
            liveSizes: liveSizes,
          ),
        );
  }

  /// Commits the active resize session to the document (size, plus the
  /// shifted position for left/top handles and any `expandParent`
  /// ancestor growth) via one history `push`, one `replace`, one
  /// notification, then resets the drag to idle. A session with no
  /// effective change is silent: no history, no notify (still resets
  /// the drag). No-op unless a resize session started via [beginResize];
  /// never steals a plain node-drag session.
  void endResize() {
    final String? id = _resizeNodeId;
    _resizeNodeId = null;
    _resizeHandle = null;
    _resizeStartSize = null;
    _resizeStartPosition = null;
    _resizeAccumulated = Offset.zero;
    if (id == null) return;
    final DragState drag = _container.read(latticeDragProvider);
    if (!drag.isActive || !drag.ids.contains(id)) return;
    final Size? liveSize = drag.liveSizes[id];
    if (liveSize == null) return;
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    if (!nodes.containsKey(id)) {
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
      return;
    }
    final Map<String, Node> next = Map<String, Node>.of(nodes);
    var changed = false;
    for (final MapEntry(key: String entryId, value: Offset live)
        in drag.livePositions.entries) {
      final Node? current = next[entryId];
      if (current == null || live == current.position) continue;
      changed = true;
      next[entryId] = current.copyWith(position: live);
    }
    for (final MapEntry(key: String entryId, value: Size live)
        in drag.liveSizes.entries) {
      final Node? current = next[entryId];
      if (current == null || live == current.size) continue;
      changed = true;
      // A manual resize is an explicit size: it wins over measurement
      // for the directly resized node. `expandParent` ancestors keep
      // their flag (they own children, so measurement ignores them).
      next[entryId] = entryId == id
          ? current.copyWith(size: live, autoSize: false)
          : current.copyWith(size: live);
    }
    if (!changed) {
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
      return;
    }
    final Document document = _container.read(latticeDocumentProvider);
    _history.push(document);
    _container
        .read(latticeDocumentProvider.notifier)
        .replace(document.copyWith(nodes: next));
    _container.read(latticeDragProvider.notifier).set(const DragState.idle());
    notifyListeners();
  }

  /// Starts a connect session from [from], seeding `liveEnd` at the
  /// handle's flow center ([_handleFlowCenter]). Session-only: no
  /// document replace, no history, no controller notification. An
  /// orphaned session is committed first (that commit may notify).
  void beginConnect(Endpoint from) {
    if (!gesturesEnabled) return;
    // Validate before settling: an invalid endpoint must not disturb an
    // active session.
    final Node? candidate = _container
        .read(latticeDocumentProvider)
        .nodes[from.nodeId];
    if (candidate == null ||
        candidate.hidden == true ||
        candidate.connectable == false ||
        candidate.locked == true) {
      return;
    }
    _settleActiveSession();
    _container
        .read(latticeDragProvider.notifier)
        .set(DragState.connect(from: from, liveEnd: _handleFlowCenter(from)));
  }

  /// Advances the active connect session's `liveEnd` to [screenEnd]
  /// converted to flow coordinates. Session-only (no document, no
  /// history, no notification). No-op unless a connect is active.
  void updateConnect(Offset screenEnd) {
    final DragState drag = _container.read(latticeDragProvider);
    final Endpoint? from = drag.from;
    if (!drag.isActive || from == null || drag.liveEnd == null) return;
    _container
        .read(latticeDragProvider.notifier)
        .set(
          DragState.connect(
            from: from,
            liveEnd: screenToFlow(screenEnd),
            reconnectEdgeId: drag.reconnectEdgeId,
          ),
        );
  }

  /// Ends the active connect session. A `null` target (or an inactive /
  /// non-connect session) cancels silently: no history, no notify.
  /// Otherwise structural validation via [latticeValidateConnection]
  /// (defaults: no self-connections, no duplicates), then the optional
  /// [LatticeOptions.connectionValidator] — a structural failure cancels
  /// silently; a validator denial cancels and fires
  /// [LatticeCallbacks.onConnectionRejected] with the reason. A valid
  /// connection mints `edge_<n>` via [addEdge] (one history entry, one
  /// `onEdgesAdded`) then resets the drag to idle and fires `onConnect`
  /// with the created edge.
  void endConnect(Endpoint? target) {
    final DragState drag = _container.read(latticeDragProvider);
    final Endpoint? from = drag.from;
    if (!drag.isActive || from == null || drag.liveEnd == null) return;
    if (target == null) {
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
      return;
    }
    final Document current = _container.read(latticeDocumentProvider);
    // Dragging from a target handle onto a source handle is a valid
    // connection in the opposite orientation.
    var source = from;
    var sink = target;
    final ({bool valid, String? reason}) attempt = _attemptConnection(
      source,
      sink,
      current,
    );
    if (!attempt.valid) {
      final ({bool valid, String? reason}) swapped = _attemptConnection(
        target,
        from,
        current,
      );
      if (swapped.valid) {
        source = target;
        sink = from;
      } else {
        _container
            .read(latticeDragProvider.notifier)
            .set(const DragState.idle());
        final bool reportSwapped =
            attempt.reason == null && swapped.reason != null;
        final String? reason = reportSwapped ? swapped.reason : attempt.reason;
        if (reason != null) {
          _callbacks?.onConnectionRejected?.call(
            ConnectionRejected(
              source: reportSwapped ? target : from,
              target: reportSwapped ? from : target,
              reason: reason,
            ),
          );
        }
        return;
      }
    }
    final Edge edge = Edge(
      id: _freshEdgeId(current),
      source: source,
      target: sink,
    );
    addEdge(edge);
    _container.read(latticeDragProvider.notifier).set(const DragState.idle());
    _callbacks?.onConnect?.call(edge);
  }

  /// Starts a reconnect session for edge [edgeId]: the end flagged by
  /// [sourceEnd] is the moving end; `from` is the NON-moving end and
  /// `liveEnd` seeds at the moving end's handle flow center
  /// ([_handleFlowCenter]). Unknown ids are a no-op: no drag state, no
  /// history, no notification. Session-only: never notifies controller
  /// listeners.
  void beginReconnect(String edgeId, {required bool sourceEnd}) {
    if (!gesturesEnabled) return;
    final Edge? edge = _container.read(latticeDocumentProvider).edges[edgeId];
    if (edge == null) return;
    final Endpoint fixed = sourceEnd ? edge.target : edge.source;
    final Endpoint moving = sourceEnd ? edge.source : edge.target;
    _container
        .read(latticeDragProvider.notifier)
        .set(
          DragState.connect(
            from: fixed,
            liveEnd: _handleFlowCenter(moving),
            reconnectEdgeId: edgeId,
          ),
        );
  }

  /// Advances the active reconnect session's `liveEnd` to [screenEnd].
  /// The session already carries its `reconnectEdgeId`, so this is
  /// exactly [updateConnect].
  void updateReconnect(Offset screenEnd) => updateConnect(screenEnd);

  /// Ends the active reconnect session. A `null` target (or an inactive /
  /// non-connect session, a non-reconnect session, or a session whose
  /// edge vanished) cancels silently: no history, no notify (a null
  /// target still resets the drag to idle; a non-reconnect session is
  /// left untouched). Otherwise the moving end — the end opposite `from`
  /// — is replaced by [target] and the NEW edge's (source, target)
  /// validates via [latticeValidateConnection] (defaults) and the
  /// optional [LatticeOptions.connectionValidator]: a structural failure
  /// cancels silently, a validator denial cancels and fires
  /// [LatticeCallbacks.onConnectionRejected], and a target equal to the
  /// old moving end (same-as-old) cancels with no history entry. A valid
  /// change commits as ONE undoable unit (one history push, one replace,
  /// one notification) then resets the drag to idle.
  void endReconnect(Endpoint? target) {
    final DragState drag = _container.read(latticeDragProvider);
    final Endpoint? from = drag.from;
    final String? edgeId = drag.reconnectEdgeId;
    if (!drag.isActive || from == null || drag.liveEnd == null) return;
    if (edgeId == null) return;
    if (target == null) {
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
      return;
    }
    final Document current = _container.read(latticeDocumentProvider);
    final Edge? old = current.edges[edgeId];
    if (old == null) {
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
      return;
    }
    final bool targetMoving;
    if (from == old.source && from != old.target) {
      targetMoving = true;
    } else if (from == old.target && from != old.source) {
      targetMoving = false;
    } else if (from == old.source && from == old.target) {
      // Self-loop edge: `from` matches both ends; keep the
      // from-as-source convention and move the target end.
      targetMoving = true;
    } else {
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
      return;
    }
    final Endpoint oldMoving = targetMoving ? old.target : old.source;
    if (target == oldMoving) {
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
      return;
    }
    final Edge nextEdge = targetMoving
        ? old.copyWith(target: target)
        : old.copyWith(source: target);
    final ({bool valid, String? reason}) attempt = _attemptConnection(
      nextEdge.source,
      nextEdge.target,
      current,
    );
    if (!attempt.valid) {
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
      if (attempt.reason != null) {
        _callbacks?.onConnectionRejected?.call(
          ConnectionRejected(
            source: nextEdge.source,
            target: nextEdge.target,
            reason: attempt.reason!,
          ),
        );
      }
      return;
    }
    final Document next = current.copyWith(
      edges: <String, Edge>{...current.edges, nextEdge.id: nextEdge},
    );
    if (next == current) {
      _container.read(latticeDragProvider.notifier).set(const DragState.idle());
      return;
    }
    _history.push(current);
    _container.read(latticeDocumentProvider.notifier).replace(next);
    _container.read(latticeDragProvider.notifier).set(const DragState.idle());
    notifyListeners();
  }

  /// Structural checks first ([latticeValidateConnection]); the optional
  /// [LatticeOptions.connectionValidator] runs only when they pass.
  /// `reason` is null when structurally invalid, the validator's denial
  /// reason when denied by policy, or null again when allowed.
  ({bool valid, String? reason}) _attemptConnection(
    Endpoint source,
    Endpoint target,
    Document document,
  ) {
    if (!latticeValidateConnection(
      source: source,
      target: target,
      doc: document,
    )) {
      return (valid: false, reason: null);
    }
    final String? reason = options.connectionValidator?.call(
      document,
      source,
      target,
    );
    return (valid: reason == null, reason: reason);
  }

  /// Flow-space center of [endpoint]'s handle via
  /// [latticeEndpointCenter].
  Offset _handleFlowCenter(Endpoint endpoint) {
    return latticeEndpointCenter(
      _container.read(latticeDocumentProvider).nodes,
      endpoint,
      defaultOrigin: Offset.zero,
    );
  }

  /// Next `edge_<n>` id absent from [doc]. Skips ids already present so
  /// a loaded document can never be overwritten by a minted edge.
  String _freshEdgeId(Document doc) {
    while (true) {
      final String id = 'edge_${++_edgeCounter}';
      if (!doc.edges.containsKey(id) && !doc.nodes.containsKey(id)) {
        return id;
      }
    }
  }

  /// Starts a marquee at [screenPosition], anchoring the selection rect
  /// in flow coordinates.
  void beginMarquee(Offset screenPosition) {
    if (!gesturesEnabled) return;
    _settleActiveSession();
    _marqueeAnchor = screenToFlow(screenPosition);
    _container
        .read(latticeDragProvider.notifier)
        .set(
          DragState.marquee(
            rect: Rect.fromPoints(_marqueeAnchor!, _marqueeAnchor!),
          ),
        );
  }

  /// Grows the active marquee to [screenPosition] (normalized rect).
  /// No-op unless a marquee is active.
  void updateMarquee(Offset screenPosition) {
    final Offset? anchor = _marqueeAnchor;
    if (anchor == null) return;
    final DragState drag = _container.read(latticeDragProvider);
    if (!drag.isActive || drag.rect == null) return;
    _container
        .read(latticeDragProvider.notifier)
        .set(
          DragState.marquee(
            rect: Rect.fromPoints(anchor, screenToFlow(screenPosition)),
          ),
        );
  }

  /// Selects the nodes whose absolute rects overlap the marquee rect
  /// (via the index query — no per-candidate map copies) and resets the
  /// drag to idle. `append: true` unions with the existing selection.
  /// Selection-only: never notifies controller listeners.
  void endMarquee({bool append = false}) {
    final DragState drag = _container.read(latticeDragProvider);
    _marqueeAnchor = null;
    if (!drag.isActive || drag.rect == null) return;
    final Map<String, Node> nodes = _container
        .read(latticeDocumentProvider)
        .nodes;
    _hitIndex.sync(nodes, defaultOrigin: Offset.zero);
    final Set<String> hits = <String>{
      for (final String id in _hitIndex.queryNodes(drag.rect!))
        if (nodes[id] case final Node node
            when node.hidden != true && node.selectable != false)
          id,
    };
    final Set<String> next = append
        ? <String>{..._container.read(latticeSelectionProvider).nodes, ...hits}
        : hits;
    select(next);
    _container.read(latticeDragProvider.notifier).set(const DragState.idle());
  }

  /// Index probe + [latticeAbsoluteRect] refine. Returns the topmost hit
  /// (highest `zIndex`, ties broken by smallest id), or `null`. Hidden
  /// nodes are never hit; [selectableOnly] additionally skips nodes whose
  /// `selectable` flag is false.
  String? _hitNodeAt(
    Map<String, Node> nodes,
    Offset flow, {
    bool selectableOnly = false,
    bool draggableOnly = false,
    bool hoverableOnly = false,
  }) {
    final Rect probe = Rect.fromCenter(center: flow, width: 1, height: 1);
    final Set<String> candidates = _hitIndex.queryNodes(probe);
    String? best;
    int bestZ = 0;
    bool found = false;
    for (final String id in candidates) {
      final Node? node = nodes[id];
      if (node == null || node.hidden == true) continue;
      if (selectableOnly && node.selectable == false) continue;
      if (draggableOnly && node.draggable == false) continue;
      if (hoverableOnly && node.hoverable == false) continue;
      if (!latticeAbsoluteRect(
        nodes,
        id,
        defaultOrigin: Offset.zero,
      ).contains(flow)) {
        continue;
      }
      if (!found ||
          node.zIndex > bestZ ||
          (node.zIndex == bestZ && id.compareTo(best!) < 0)) {
        best = id;
        bestZ = node.zIndex;
        found = true;
      }
    }
    return best;
  }

  /// Path of [edge] between its endpoints' anchors, or `null` when an
  /// endpoint node is missing or hidden. Shared by hit tests and queries.
  Path? _edgePathFor(Map<String, Node> nodes, Edge edge) {
    final Node? source = nodes[edge.source.nodeId];
    final Node? target = nodes[edge.target.nodeId];
    if (source == null || target == null) return null;
    if (source.hidden == true || target.hidden == true) return null;
    final LatticeEdgeEndpointGeometry sourceGeometry =
        latticeEdgeEndpointGeometry(
          nodes,
          source,
          edge.source.handleId,
          isSource: true,
          defaultOrigin: Offset.zero,
        );
    final LatticeEdgeEndpointGeometry targetGeometry =
        latticeEdgeEndpointGeometry(
          nodes,
          target,
          edge.target.handleId,
          isSource: false,
          defaultOrigin: Offset.zero,
        );
    return latticeEdgePath(
      sourceAnchor: sourceGeometry.anchor,
      targetAnchor: targetGeometry.anchor,
      type: edge.type,
      sourceNormal: sourceGeometry.normal,
      targetNormal: targetGeometry.normal,
    );
  }

  /// Topmost edge whose path passes within a zoom-adjusted 8px screen
  /// tolerance of [flow], or `null`. [honorSelectable] false targets
  /// `selectable: false` edges too (tap details, queries), while
  /// selection taps keep skipping them. [tolerance] overrides the
  /// zoom-adjusted default with a flow-space distance.
  String? _hitEdgeAt(
    Document document,
    Map<String, Node> nodes,
    Offset flow, {
    bool honorSelectable = true,
    double? tolerance,
  }) {
    final double zoom = ViewportValue.fromMatrix(
      _container.read(latticeCameraProvider),
    ).zoom;
    final double effective =
        tolerance ?? 8.0 / (zoom.isFinite && zoom > 0 ? zoom : 1.0);
    String? best;
    int bestZ = 0;
    bool found = false;
    for (final Edge edge in document.edges.values) {
      if (edge.hidden == true) continue;
      if (honorSelectable && edge.selectable == false) continue;
      final Path? path = _edgePathFor(nodes, edge);
      if (path == null) continue;
      if (latticeDistanceToPath(path, flow) > effective) continue;
      if (!found ||
          edge.zIndex > bestZ ||
          (edge.zIndex == bestZ && edge.id.compareTo(best!) < 0)) {
        best = edge.id;
        bestZ = edge.zIndex;
        found = true;
      }
    }
    return best;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _container.dispose();
    super.dispose();
  }
}

enum _ZOrder { front, back, forward, backward }
