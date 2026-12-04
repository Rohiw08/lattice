import 'dart:math' as math;
import 'dart:ui';

import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_handle.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_node_extent.dart';

/// Stored anchor minus origin shift.
///
/// `topLeft = position - origin * size` where `origin` is
/// `node.origin ?? defaultOrigin` (fractions 0..1 per axis).
Offset latticeAnchorTopLeft(Node node, Offset defaultOrigin) {
  final Offset origin = node.origin ?? defaultOrigin;
  return Offset(
    node.position.dx - origin.dx * node.size.width,
    node.position.dy - origin.dy * node.size.height,
  );
}

/// Anchor top-left of [id], plus ancestors' anchor top-lefts when the
/// `parentId` chain exists.
///
/// Unknown id returns [Offset.zero]. Terminates on parent cycles
/// (visited set) and on missing parents (stops at the last resolvable
/// ancestor).
Offset latticeAbsoluteTopLeft(
  Map<String, Node> nodes,
  String id, {
  required Offset defaultOrigin,
}) {
  Node? current = nodes[id];
  if (current == null) return Offset.zero;
  Offset result = Offset.zero;
  final Set<String> visited = <String>{};
  while (current != null && visited.add(current.id)) {
    result += latticeAnchorTopLeft(current, defaultOrigin);
    final String? parentId = current.parentId;
    current = parentId == null ? null : nodes[parentId];
  }
  return result;
}

/// Absolute rect of [id]: `topLeft & size`.
Rect latticeAbsoluteRect(
  Map<String, Node> nodes,
  String id, {
  required Offset defaultOrigin,
}) {
  final Node? node = nodes[id];
  if (node == null) return Rect.zero;
  return latticeAbsoluteTopLeft(nodes, id, defaultOrigin: defaultOrigin) &
      node.size;
}

/// Rect [node]'s position is confined to, or null when unconstrained.
///
/// Returned in the node's position space, which is also each extent's
/// space: parent-relative for nested nodes, flow coordinates for roots.
/// [ParentExtent] resolves to the parent's local rect; it is
/// unconstrained without a parent or when [Node.expandParent]
/// delegates to parent growth instead of clamping.
Rect? latticeAllowedExtentRect(Map<String, Node> nodes, Node node) {
  final NodeExtent? extent = node.extent;
  if (extent == null) return null;
  switch (extent) {
    case CoordinateExtent(:final Rect rect):
      return rect;
    case ParentExtent():
      final String? parentId = node.parentId;
      final Node? parent = parentId == null ? null : nodes[parentId];
      if (parent == null || node.expandParent) return null;
      return Offset.zero & parent.size;
  }
}

/// [position] clamped so the node's top-left stays inside [allowed].
///
/// [position] and [allowed] share the node's position space; the anchor
/// top-left is derived with the node's origin. A node larger than
/// [allowed] pins its top-left to `allowed.topLeft` (the node never
/// escapes the extent).
Offset latticeClampPositionToExtent(
  Node node,
  Offset position,
  Rect allowed, {
  required Offset defaultOrigin,
}) {
  final Offset origin = node.origin ?? defaultOrigin;
  final Offset topLeft = Offset(
    position.dx - origin.dx * node.size.width,
    position.dy - origin.dy * node.size.height,
  );
  final double maxLeft = allowed.right - node.size.width;
  final double maxTop = allowed.bottom - node.size.height;
  final double clampedLeft = maxLeft <= allowed.left
      ? allowed.left
      : topLeft.dx.clamp(allowed.left, maxLeft);
  final double clampedTop = maxTop <= allowed.top
      ? allowed.top
      : topLeft.dy.clamp(allowed.top, maxTop);
  return Offset(
    position.dx + (clampedLeft - topLeft.dx),
    position.dy + (clampedTop - topLeft.dy),
  );
}

/// [rect] clamped inside [allowed] on every edge, never below [minSize].
///
/// Edges already inside [allowed] keep their value, so only the moving
/// resize edges shrink. When [allowed] is smaller than [minSize], the
/// min size wins and the rect overflows its far edges.
Rect latticeClampResizeRect(Rect rect, Rect allowed, {required Size minSize}) {
  final double left = math.max(rect.left, allowed.left);
  final double top = math.max(rect.top, allowed.top);
  final double right = math.max(math.min(rect.right, allowed.right), left);
  final double bottom = math.max(math.min(rect.bottom, allowed.bottom), top);
  final double width = math.max(right - left, minSize.width);
  final double height = math.max(bottom - top, minSize.height);
  return Rect.fromLTWH(left, top, width, height);
}

/// Local geometry for every ancestor that must grow to contain the
/// moved nodes.
///
/// [movedPositions] and [movedSizes] are overlays on [nodes] in each
/// node's position space. Only a moved node with `expandParent == true`
/// grows its parent; the walk continues up the `parentId` chain while
/// each grown ancestor is itself an `expandParent` child and its new
/// rect still overflows its own parent. Ancestors exactly containing
/// their children keep their stored geometry.
///
/// Ancestors grow toward their children's absolute rects, so a left/up
/// overflow shifts an ancestor's top-left; callers must compensate its
/// direct children's local positions by that shift to keep their
/// absolute positions fixed.
Map<String, ({Offset position, Size size})> latticeParentExpansions(
  Map<String, Node> nodes,
  Map<String, Offset> movedPositions,
  Map<String, Size> movedSizes, {
  required Offset defaultOrigin,
}) {
  final Map<String, ({Offset position, Size size})> result =
      <String, ({Offset position, Size size})>{};
  final Map<String, Rect> grown = <String, Rect>{};
  final Set<String> movedIds = <String>{
    ...movedPositions.keys,
    ...movedSizes.keys,
  };
  for (final String id in movedIds) {
    final Node? moved = nodes[id];
    if (moved == null || moved.expandParent != true) continue;
    final Offset position = movedPositions[id] ?? moved.position;
    final Size size = movedSizes[id] ?? moved.size;
    final Offset origin = moved.origin ?? defaultOrigin;
    final String? movedParentId = moved.parentId;
    final Offset ancestorTopLeft = movedParentId == null
        ? Offset.zero
        : latticeAbsoluteTopLeft(
            nodes,
            movedParentId,
            defaultOrigin: defaultOrigin,
          );
    Rect childRect =
        (ancestorTopLeft +
            position -
            Offset(origin.dx * size.width, origin.dy * size.height)) &
        size;
    String? parentId = movedParentId;
    while (parentId != null) {
      final Node? parent = nodes[parentId];
      if (parent == null) break;
      final Rect parentRect = grown[parentId] ??= latticeAbsoluteRect(
        nodes,
        parentId,
        defaultOrigin: defaultOrigin,
      );
      final Rect union = parentRect.expandToInclude(childRect);
      if (union == parentRect) break;
      grown[parentId] = union;
      final String? grandId = parent.parentId;
      final Offset parentAncestorTopLeft = grandId == null
          ? Offset.zero
          : latticeAbsoluteTopLeft(
              nodes,
              grandId,
              defaultOrigin: defaultOrigin,
            );
      final Offset parentOrigin = parent.origin ?? defaultOrigin;
      result[parentId] = (
        position:
            union.topLeft -
            parentAncestorTopLeft +
            Offset(
              parentOrigin.dx * union.width,
              parentOrigin.dy * union.height,
            ),
        size: union.size,
      );
      if (parent.expandParent != true) break;
      childRect = union;
      parentId = grandId;
    }
  }
  return result;
}

/// [nodes] with per-frame drag geometry overlaid.
///
/// Returns [nodes] unchanged when no live values exist, so the common
/// (non-gesture) path allocates nothing.
Map<String, Node> latticeLiveNodes(
  Map<String, Node> nodes,
  Map<String, Offset> livePositions,
  Map<String, Size> liveSizes,
) {
  if (livePositions.isEmpty && liveSizes.isEmpty) return nodes;
  final Map<String, Node> merged = Map<String, Node>.of(nodes);
  livePositions.forEach((String id, Offset position) {
    final Node? node = merged[id];
    if (node != null) merged[id] = node.copyWith(position: position);
  });
  liveSizes.forEach((String id, Size size) {
    final Node? node = merged[id];
    if (node != null) merged[id] = node.copyWith(size: size);
  });
  return merged;
}

/// Resolved endpoint geometry: handle center plus the outward normal of
/// the node edge the handle sits on.
typedef LatticeEdgeEndpointGeometry = ({Offset anchor, Offset normal});

/// Absolute flow-space center of [handle] on a node whose absolute
/// top-left is [nodeTopLeft].
Offset latticeHandleCenter(Offset nodeTopLeft, Handle handle) {
  return nodeTopLeft +
      handle.position +
      Offset(handle.size.width / 2, handle.size.height / 2);
}

/// Whether [flow] lies inside the hit box of a [size] handle centered at
/// [center]: half of [latticeHandleHitExtent] reach per axis.
bool latticeHandleHitTest(
  Offset flow, {
  required Offset center,
  required Size size,
}) {
  final Offset delta = flow - center;
  return delta.dx.abs() <= latticeHandleHitExtent(size.width) / 2 &&
      delta.dy.abs() <= latticeHandleHitExtent(size.height) / 2;
}

/// Absolute flow-space anchor of one edge endpoint: the center of the
/// resolved handle rect, plus its outward normal.
///
/// [handleId] resolves against [node]'s handles (including synthesized
/// defaults); a null or unknown id falls back to the first handle of the
/// side's implied type (`isSource` → source, else target), then to the
/// node's center-right / center-left when the node has no handles at all
/// (normal points out of that side).
LatticeEdgeEndpointGeometry latticeEdgeEndpointGeometry(
  Map<String, Node> nodes,
  Node node,
  String? handleId, {
  required bool isSource,
  required Offset defaultOrigin,
}) {
  final Rect rect = latticeAbsoluteRect(
    nodes,
    node.id,
    defaultOrigin: defaultOrigin,
  );
  final Map<String, Handle> handles = node.resolveHandles();
  Handle? handle = handleId == null ? null : handles[handleId];
  if (handle == null) {
    final HandleType preferred = isSource
        ? HandleType.source
        : HandleType.target;
    for (final Handle candidate in handles.values) {
      if (candidate.type == preferred) {
        handle = candidate;
        break;
      }
    }
  }
  if (handle != null) {
    final Offset center = latticeHandleCenter(rect.topLeft, handle);
    return (anchor: center, normal: _outwardNormal(rect, center));
  }
  return isSource
      ? (anchor: rect.centerRight, normal: const Offset(1, 0))
      : (anchor: rect.centerLeft, normal: const Offset(-1, 0));
}

/// Center of the resolved handle rect for one edge endpoint.
Offset latticeEdgeAnchor(
  Map<String, Node> nodes,
  Node node,
  String? handleId, {
  required bool isSource,
  required Offset defaultOrigin,
}) {
  return latticeEdgeEndpointGeometry(
    nodes,
    node,
    handleId,
    isSource: isSource,
    defaultOrigin: defaultOrigin,
  ).anchor;
}

/// Outward unit normal of the node side [handleId] resolves to.
Offset latticeEdgeNormal(
  Map<String, Node> nodes,
  Node node,
  String? handleId, {
  required bool isSource,
  required Offset defaultOrigin,
}) {
  return latticeEdgeEndpointGeometry(
    nodes,
    node,
    handleId,
    isSource: isSource,
    defaultOrigin: defaultOrigin,
  ).normal;
}

/// Unit normal pointing away from the node boundary nearest to [point].
Offset _outwardNormal(Rect rect, Offset point) {
  final double left = (point.dx - rect.left).abs();
  final double right = (point.dx - rect.right).abs();
  final double top = (point.dy - rect.top).abs();
  final double bottom = (point.dy - rect.bottom).abs();
  final double nearest = math.min(math.min(left, right), math.min(top, bottom));
  if (nearest == left) return const Offset(-1, 0);
  if (nearest == right) return const Offset(1, 0);
  if (nearest == top) return const Offset(0, -1);
  return const Offset(0, 1);
}

/// Flow-space center of [endpoint]'s handle: node absolute top-left plus
/// the handle rect center. A null [handleId] prefers the node's first
/// source-type handle, then its first handle, then the node rect center.
/// Unknown nodes return [Offset.zero].
Offset latticeEndpointCenter(
  Map<String, Node> nodes,
  Endpoint endpoint, {
  required Offset defaultOrigin,
}) {
  final Node? node = nodes[endpoint.nodeId];
  if (node == null) return Offset.zero;
  final Offset topLeft = latticeAbsoluteTopLeft(
    nodes,
    node.id,
    defaultOrigin: defaultOrigin,
  );
  final Map<String, Handle> handles = node.resolveHandles();
  Handle? handle = endpoint.handleId == null
      ? null
      : handles[endpoint.handleId];
  if (handle == null) {
    for (final Handle candidate in handles.values) {
      if (candidate.type == HandleType.source) {
        handle = candidate;
        break;
      }
    }
    if (handle == null && handles.isNotEmpty) {
      handle = handles.values.first;
    }
  }
  if (handle == null) {
    return latticeAbsoluteRect(
      nodes,
      node.id,
      defaultOrigin: defaultOrigin,
    ).center;
  }
  return latticeHandleCenter(topLeft, handle);
}
