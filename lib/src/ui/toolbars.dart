import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/lattice_camera.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/session_providers.dart';
import 'package:lattice/src/internal/ancestry.dart';
import 'package:lattice/src/render/edge_paths.dart';

/// Side of the anchored rect a toolbar sits on.
enum ToolbarPosition {
  /// Above the anchor.
  top,

  /// To the right of the anchor.
  right,

  /// Below the anchor.
  bottom,

  /// To the left of the anchor.
  left,
}

/// Alignment of the toolbar along the side it sits on.
enum ToolbarAlign {
  /// Top or left end of the side.
  start,

  /// Middle of the side.
  center,

  /// Bottom or right end of the side.
  end,
}

/// Toolbar anchored to nodes.
///
/// Mount in `LatticeCanvas.overlays` (any stack works too): the widget
/// fills the pane, positions [child] at screen coordinates derived from
/// the camera, and lets pointer events outside the child pass through
/// to the canvas.
///
/// Targets: [nodeId] (single) or [nodeIds] (many) pin the toolbar to
/// those nodes regardless of selection; with neither, it tracks the
/// selected nodes and is visible only while the selection is non-empty.
/// [isVisible] overrides both rules. Multiple targets anchor on the
/// union of their on-screen rects, and live drag/resize positions are
/// honored, so the toolbar follows a moving node per frame.
///
/// [position] picks the side (defaults to [ToolbarPosition.top]),
/// [offset] is the gap in screen px between the anchor rect and the
/// toolbar (default 10), and [align] slides the toolbar along that side
/// (default [ToolbarAlign.center]). The toolbar itself is never
/// scaled by the camera zoom; [child] sizes itself (do not use an
/// unbounded-expand child).
///
/// Renders [SizedBox.shrink] when hidden or when no target resolves (a
/// deleted or hidden node), so it is safe to mount permanently.
class NodeToolbar extends ConsumerWidget {
  /// Creates a node-anchored toolbar; at most one of [nodeId] and [nodeIds]
  /// may be set.
  const NodeToolbar({
    super.key,
    this.nodeId,
    this.nodeIds,
    this.position = ToolbarPosition.top,
    this.align = ToolbarAlign.center,
    this.offset = 10,
    this.isVisible,
    required this.child,
  }) : assert(
         nodeId == null || nodeIds == null,
         'provide nodeId or nodeIds, not both',
       );

  /// Single target node; overrides the selection.
  final String? nodeId;

  /// Multiple target nodes; overrides the selection.
  final Iterable<String>? nodeIds;

  /// Side of the anchor rect the toolbar sits on.
  final ToolbarPosition position;

  /// How the toolbar aligns along that side.
  final ToolbarAlign align;

  /// Screen-px gap between the anchor rect and the toolbar.
  final double offset;

  /// Visibility override; null follows the selection/explicit-id rules.
  final bool? isVisible;

  /// Toolbar content; it sizes itself and is never zoomed by the camera.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? single = nodeId;
    final Iterable<String>? many = nodeIds;
    final bool explicit = single != null || many != null;
    final Set<String> ids = single != null
        ? <String>{single}
        : many != null
        ? Set<String>.of(many)
        : ref.watch(
            latticeSelectionProvider.select(
              (Selection selection) => selection.nodes,
            ),
          );
    final bool visible = isVisible ?? (explicit || ids.isNotEmpty);
    if (!visible || ids.isEmpty) return const SizedBox.shrink();
    final Rect? anchor = _nodeAnchor(ref, ids);
    if (anchor == null) return const SizedBox.shrink();
    return _anchorToolbar(anchor, position, align, offset, child);
  }
}

/// Toolbar anchored to edges.
///
/// Same mounting, targeting, and visibility rules as
/// [NodeToolbar] ([edgeId] / [edgeIds] / selection), but the
/// anchor is the resolved flow-space midpoint of each target edge (the
/// documented label point: average of the resolved endpoints). Multiple
/// targets anchor on the union of those midpoints. Edges with a missing
/// endpoint, hidden edges, and unknown ids anchor nothing.
///
/// Because a midpoint is a point, [align] only shifts the toolbar by a
/// fraction of zero: for point anchors, `start`/`center`/`end` collapse
/// to the same anchor.
class EdgeToolbar extends ConsumerWidget {
  /// Creates an edge-anchored toolbar; at most one of [edgeId] and [edgeIds]
  /// may be set.
  const EdgeToolbar({
    super.key,
    this.edgeId,
    this.edgeIds,
    this.position = ToolbarPosition.top,
    this.align = ToolbarAlign.center,
    this.offset = 10,
    this.isVisible,
    required this.child,
  }) : assert(
         edgeId == null || edgeIds == null,
         'provide edgeId or edgeIds, not both',
       );

  /// Single target edge; overrides the selection.
  final String? edgeId;

  /// Multiple target edges; overrides the selection.
  final Iterable<String>? edgeIds;

  /// Side of the anchor point the toolbar sits on.
  final ToolbarPosition position;

  /// How the toolbar aligns along that side; a point anchor ignores it.
  final ToolbarAlign align;

  /// Screen-px gap between the anchor point and the toolbar.
  final double offset;

  /// Visibility override; null follows the selection/explicit-id rules.
  final bool? isVisible;

  /// Toolbar content; it sizes itself and is never zoomed by the camera.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? single = edgeId;
    final Iterable<String>? many = edgeIds;
    final bool explicit = single != null || many != null;
    final Set<String> ids = single != null
        ? <String>{single}
        : many != null
        ? Set<String>.of(many)
        : ref.watch(
            latticeSelectionProvider.select(
              (Selection selection) => selection.edges,
            ),
          );
    final bool visible = isVisible ?? (explicit || ids.isNotEmpty);
    if (!visible || ids.isEmpty) return const SizedBox.shrink();
    final Rect? anchor = _edgeAnchor(ref, ids);
    if (anchor == null) return const SizedBox.shrink();
    return _anchorToolbar(anchor, position, align, offset, child);
  }
}

/// Union of the on-screen rects of [ids], honoring live drag positions
/// and parent chains. Hidden, unknown, and fully off-canvas nodes anchor
/// nothing (return null when no id resolves).
Rect? _nodeAnchor(WidgetRef ref, Set<String> ids) {
  final Map<String, Node> nodes = ref.watch(latticeNodesProvider);
  final Set<String> chainIds = <String>{};
  for (final String id in ids) {
    if (nodes.containsKey(id)) chainIds.addAll(nodeChain(nodes, id));
  }
  final Map<String, Node> live = <String, Node>{};
  for (final String chainId in chainIds) {
    final Node node = nodes[chainId]!;
    final Offset? livePosition = ref.watch(
      latticeDragProvider.select(
        (DragState drag) => drag.livePositions[chainId],
      ),
    );
    final Size? liveSize = ref.watch(
      latticeDragProvider.select((DragState drag) => drag.liveSizes[chainId]),
    );
    live[chainId] = (livePosition == null && liveSize == null)
        ? node
        : node.copyWith(
            position: livePosition ?? node.position,
            size: liveSize ?? node.size,
          );
  }
  Rect? flow;
  for (final String id in ids) {
    final Node? node = live[id];
    if (node == null || node.hidden == true) continue;
    final Rect rect = latticeAbsoluteRect(live, id, defaultOrigin: Offset.zero);
    flow = flow == null ? rect : flow.expandToInclude(rect);
  }
  if (flow == null) return null;
  return MatrixUtils.transformRect(ref.watch(latticeCameraProvider), flow);
}

/// Union of the on-screen midpoints of [ids]. Edges with a missing or
/// hidden endpoint anchor nothing.
Rect? _edgeAnchor(WidgetRef ref, Set<String> ids) {
  final Map<String, Edge> edges = ref.watch(latticeEdgesProvider);
  final Map<String, Node> nodes = latticeLiveNodes(
    ref.watch(latticeNodesProvider),
    ref.watch(
      latticeDragProvider.select((DragState drag) => drag.livePositions),
    ),
    ref.watch(latticeDragProvider.select((DragState drag) => drag.liveSizes)),
  );
  Rect? flow;
  for (final String id in ids) {
    final Edge? edge = edges[id];
    if (edge == null || edge.hidden == true) continue;
    if (!nodes.containsKey(edge.source.nodeId) ||
        !nodes.containsKey(edge.target.nodeId)) {
      continue;
    }
    final Offset mid = latticeEdgeMidpoint(
      nodes,
      edge,
      defaultOrigin: Offset.zero,
    );
    final Rect point = Rect.fromCenter(center: mid, width: 0, height: 0);
    flow = flow == null ? point : flow.expandToInclude(point);
  }
  if (flow == null) return null;
  return MatrixUtils.transformRect(ref.watch(latticeCameraProvider), flow);
}

/// The screen-space positioner shared by both toolbars: one
/// [Positioned] plus a [FractionalTranslation] so alignment uses the
/// child's own measured size without a two-pass layout.
Widget _anchorToolbar(
  Rect anchor,
  ToolbarPosition position,
  ToolbarAlign align,
  double offset,
  Widget child,
) {
  final double fraction = switch (align) {
    ToolbarAlign.start => 0,
    ToolbarAlign.center => 0.5,
    ToolbarAlign.end => 1,
  };
  final Widget positioned = switch (position) {
    ToolbarPosition.top => Positioned(
      left: anchor.left + anchor.width * fraction,
      top: anchor.top - offset,
      child: FractionalTranslation(
        translation: Offset(-fraction, -1),
        child: child,
      ),
    ),
    ToolbarPosition.bottom => Positioned(
      left: anchor.left + anchor.width * fraction,
      top: anchor.bottom + offset,
      child: FractionalTranslation(
        translation: Offset(-fraction, 0),
        child: child,
      ),
    ),
    ToolbarPosition.left => Positioned(
      left: anchor.left - offset,
      top: anchor.top + anchor.height * fraction,
      child: FractionalTranslation(
        translation: Offset(-1, -fraction),
        child: child,
      ),
    ),
    ToolbarPosition.right => Positioned(
      left: anchor.right + offset,
      top: anchor.top + anchor.height * fraction,
      child: FractionalTranslation(
        translation: Offset(0, -fraction),
        child: child,
      ),
    ),
  };
  // Fills the pane so the Positioned child can land anywhere; the Stack
  // hit-tests only where the toolbar paints, so events on the empty area
  // fall through to the canvas below.
  return SizedBox.expand(
    child: Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topLeft,
      children: <Widget>[positioned],
    ),
  );
}
