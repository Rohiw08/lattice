import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/lattice_theme.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/session_providers.dart';

/// Which border point of a node is being dragged to resize it.
enum ResizeHandle {
  /// Top-left corner.
  topLeft,

  /// Top edge midpoint.
  top,

  /// Top-right corner.
  topRight,

  /// Right edge midpoint.
  right,

  /// Bottom-right corner.
  bottomRight,

  /// Bottom edge midpoint.
  bottom,

  /// Bottom-left corner.
  bottomLeft,

  /// Left edge midpoint.
  left,
}

/// Default handle square edge length in flow px. Themes can override it
/// per-instance via [ResizeHandleStyle.size]; this is the fallback.
const double kLatticeResizeHandleSize = 10.0;

/// Flow-space center of [handle] on the border of [nodeRect].
Offset latticeResizeHandleCenter(Rect nodeRect, ResizeHandle handle) {
  switch (handle) {
    case ResizeHandle.topLeft:
      return nodeRect.topLeft;
    case ResizeHandle.top:
      return Offset(nodeRect.center.dx, nodeRect.top);
    case ResizeHandle.topRight:
      return nodeRect.topRight;
    case ResizeHandle.right:
      return Offset(nodeRect.right, nodeRect.center.dy);
    case ResizeHandle.bottomRight:
      return nodeRect.bottomRight;
    case ResizeHandle.bottom:
      return Offset(nodeRect.center.dx, nodeRect.bottom);
    case ResizeHandle.bottomLeft:
      return nodeRect.bottomLeft;
    case ResizeHandle.left:
      return Offset(nodeRect.left, nodeRect.center.dy);
  }
}

/// Flow-space square of [handle] on the border of [nodeRect], centered
/// on the border point.
Rect latticeResizeHandleRect(
  Rect nodeRect,
  ResizeHandle handle, {
  double size = kLatticeResizeHandleSize,
}) {
  return Rect.fromCenter(
    center: latticeResizeHandleCenter(nodeRect, handle),
    width: size,
    height: size,
  );
}

/// Corners first: on tiny nodes the corner and edge squares can overlap,
/// and the corner wins the tie.
const List<ResizeHandle> _hitOrder = <ResizeHandle>[
  ResizeHandle.topLeft,
  ResizeHandle.topRight,
  ResizeHandle.bottomRight,
  ResizeHandle.bottomLeft,
  ResizeHandle.top,
  ResizeHandle.right,
  ResizeHandle.bottom,
  ResizeHandle.left,
];

/// Hit-tests [flowPoint] against the 8 handle squares of [nodeRect].
/// Returns the handle whose square contains the point, or `null`.
ResizeHandle? hitTestResizeHandle(
  Offset flowPoint,
  Rect nodeRect, {
  double size = kLatticeResizeHandleSize,
}) {
  for (final ResizeHandle handle in _hitOrder) {
    if (latticeResizeHandleRect(
      nodeRect,
      handle,
      size: size,
    ).contains(flowPoint)) {
      return handle;
    }
  }
  return null;
}

/// Absolute flow rect of node [id] with the active resize live values
/// applied (`liveSizes`/`livePositions` win over the document), so the
/// overlay tracks the node mid-gesture exactly like its shell.
Rect latticeResizeNodeRect(Map<String, Node> nodes, DragState drag, String id) {
  final Node? node = nodes[id];
  if (node == null) return Rect.zero;
  final Size? liveSize = drag.liveSizes[id];
  final Offset? livePosition = drag.livePositions[id];
  if (liveSize == null && livePosition == null) {
    return latticeAbsoluteRect(nodes, id, defaultOrigin: Offset.zero);
  }
  final Node live = node.copyWith(
    position: livePosition ?? node.position,
    size: liveSize ?? node.size,
  );
  return latticeAnchorTopLeft(live, Offset.zero) & live.size;
}

/// Selection overlay: 8 drag handles on the border of the single
/// selected resizable node. Renders nothing unless the selection is
/// exactly one node whose `resizable` is true.
///
/// Handle drags are routed by the gesture router (which hit-tests these
/// same squares before connect/node candidates); this widget is visuals
/// only and owns no gesture state.
class LatticeNodeResizer extends ConsumerWidget {
  const LatticeNodeResizer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Set<String> selected = ref.watch(
      latticeSelectionProvider.select((selection) => selection.nodes),
    );
    if (selected.length != 1) return const SizedBox.shrink();
    final String id = selected.single;
    final Map<String, Node> nodes = ref.watch(latticeNodesProvider);
    final Node? node = nodes[id];
    if (node == null ||
        node.hidden == true ||
        node.resizable != true ||
        node.locked == true) {
      return const SizedBox.shrink();
    }
    final DragState drag = ref.watch(latticeDragProvider);
    final Rect rect = latticeResizeNodeRect(nodes, drag, id);
    final LatticeTheme theme =
        LatticeThemeScope.maybeOf(context) ?? LatticeTheme.light();
    final NodeStyle nodeStyle = theme.resolvedNode;
    final ResizeHandleStyle handleStyle = theme.resolvedResizeHandle;
    final double size = handleStyle.size;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        for (final ResizeHandle handle in ResizeHandle.values)
          Positioned(
            left: latticeResizeHandleCenter(rect, handle).dx - size / 2,
            top: latticeResizeHandleCenter(rect, handle).dy - size / 2,
            width: size,
            height: size,
            child: Container(
              key: ValueKey<String>('lattice-resize-${handle.name}'),
              decoration: BoxDecoration(
                // Surface fill + selection accent fall back to the node
                // style; a zero borderWidth paints no border at all.
                color: handleStyle.fill ?? nodeStyle.background,
                border: handleStyle.borderWidth <= 0
                    ? null
                    : Border.all(
                        color: handleStyle.border ?? nodeStyle.selectedBorder,
                        width: handleStyle.borderWidth,
                      ),
              ),
            ),
          ),
      ],
    );
  }
}
