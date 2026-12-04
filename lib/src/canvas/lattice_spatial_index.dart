import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/internal/ancestry.dart';

/// Grid-based spatial index over node absolute rects.
///
/// A node belongs to every cell its absolute rect touches (cell size 256
/// logical px). Absolute rects are computed with the canvas default origin
/// passed to [rebuild]; [queryNodes] takes rects in the same absolute flow
/// space, so callers must pass the same origin the layers use.
class LatticeSpatialIndex {
  /// Cell edge length in logical px.
  static const double cellSize = 256.0;

  Map<String, Node> _nodes = <String, Node>{};
  Offset _defaultOrigin = Offset.zero;
  final Map<String, Set<String>> _cells = <String, Set<String>>{};
  final Map<String, Rect> _rects = <String, Rect>{};

  /// Last node map [sync] was called with (identity fast path).
  Map<String, Node>? _lastSynced;
  Map<String, Node> _snapshot = const <String, Node>{};

  /// Number of full rebuilds performed; pins the sync strategy in tests.
  @visibleForTesting
  int rebuildCount = 0;

  /// Rebuilds the index from [nodes], resolving absolute rects with
  /// [defaultOrigin].
  void rebuild(Map<String, Node> nodes, {required Offset defaultOrigin}) {
    rebuildCount++;
    _nodes = Map<String, Node>.of(nodes);
    _defaultOrigin = defaultOrigin;
    _lastSynced = nodes;
    _snapshot = Map<String, Node>.of(nodes);
    _cells.clear();
    _rects.clear();
    for (final Node node in _nodes.values) {
      final Rect rect = latticeAbsoluteRect(
        _nodes,
        node.id,
        defaultOrigin: _defaultOrigin,
      );
      _rects[node.id] = rect;
      _add(node.id, rect);
    }
  }

  /// Brings the index in line with [nodes] with the cheapest correct work.
  ///
  /// No-ops when [nodes] is the map last synced at the same [defaultOrigin]
  /// (unless [force]). Rebuilds when forced, when the key set changed, or
  /// when the origin changed; otherwise applies `moveNode` deltas for
  /// records that differ from the cached snapshot.
  void sync(
    Map<String, Node> nodes, {
    required Offset defaultOrigin,
    bool force = false,
  }) {
    if (!force &&
        defaultOrigin == _defaultOrigin &&
        identical(nodes, _lastSynced)) {
      return;
    }
    if (force ||
        defaultOrigin != _defaultOrigin ||
        nodes.length != _snapshot.length ||
        !_snapshotContainsAll(nodes)) {
      rebuild(nodes, defaultOrigin: defaultOrigin);
    } else {
      nodes.forEach((String id, Node node) {
        final Node? before = _snapshot[id];
        if (before != null && before != node) {
          moveNode(before, node);
          _snapshot[id] = node;
        }
      });
    }
    _lastSynced = nodes;
  }

  bool _snapshotContainsAll(Map<String, Node> nodes) {
    for (final String id in nodes.keys) {
      if (!_snapshot.containsKey(id)) return false;
    }
    return true;
  }

  /// Incrementally refreshes the cells for a moved node.
  ///
  /// [before] supplies the previous geometry for cell removal; [after]
  /// supplies the new geometry. Unknown ids are added. Descendants of
  /// [after.id] (via the `parentId` chain) are refreshed too, since their
  /// absolute rects shift with the parent.
  void moveNode(Node before, Node after) {
    final Rect? oldRect = _rects[before.id];
    if (oldRect != null) {
      _remove(before.id, oldRect);
    }
    _nodes[after.id] = after;
    final Rect newRect = latticeAbsoluteRect(
      _nodes,
      after.id,
      defaultOrigin: _defaultOrigin,
    );
    _rects[after.id] = newRect;
    _add(after.id, newRect);

    for (final Node node in _nodes.values) {
      if (node.id == after.id || !isDescendantOf(_nodes, node.id, after.id)) {
        continue;
      }
      final Rect? previous = _rects[node.id];
      if (previous != null) _remove(node.id, previous);
      final Rect next = latticeAbsoluteRect(
        _nodes,
        node.id,
        defaultOrigin: _defaultOrigin,
      );
      _rects[node.id] = next;
      _add(node.id, next);
    }
  }

  /// Returns ids of nodes whose absolute rect overlaps [flowRect].
  ///
  /// Candidates come from the grid cells [flowRect] touches, then are
  /// refined with exact rect overlap.
  Set<String> queryNodes(Rect flowRect) {
    final Set<String> result = <String>{};
    for (final String cell in _cellsInRect(flowRect)) {
      final Set<String>? ids = _cells[cell];
      if (ids == null) continue;
      for (final String id in ids) {
        final Rect? rect = _rects[id];
        if (rect != null && rect.overlaps(flowRect)) {
          result.add(id);
        }
      }
    }
    return result;
  }

  void _add(String id, Rect rect) {
    for (final String cell in _cellsInRect(rect)) {
      _cells.putIfAbsent(cell, () => <String>{}).add(id);
    }
  }

  void _remove(String id, Rect rect) {
    for (final String cell in _cellsInRect(rect)) {
      final Set<String>? ids = _cells[cell];
      if (ids == null) continue;
      ids.remove(id);
      if (ids.isEmpty) _cells.remove(cell);
    }
  }

  static Set<String> _cellsInRect(Rect rect) {
    final int minX = (rect.left / cellSize).floor();
    final int maxX = (rect.right / cellSize).floor();
    final int minY = (rect.top / cellSize).floor();
    final int maxY = (rect.bottom / cellSize).floor();
    final Set<String> cells = <String>{};
    for (int x = minX; x <= maxX; x++) {
      for (int y = minY; y <= maxY; y++) {
        cells.add('$x:$y');
      }
    }
    return cells;
  }
}
