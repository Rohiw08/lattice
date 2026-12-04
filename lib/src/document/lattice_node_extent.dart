import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'package:lattice/src/internal/json_geometry.dart';

/// Confines a node's position (and resize) to a region.
///
/// An extent is either `'parent'` or a coordinate rectangle.
/// Extents live in the node's position space — parent-relative for
/// nested nodes, flow coordinates for roots — so no conversion is
/// needed when clamping [Node.position].
@immutable
sealed class NodeExtent {
  const NodeExtent();

  /// JSON form of this extent, tagged with its variant.
  Map<String, Object?> toJson();

  /// Restores an extent written by [toJson].
  ///
  /// Throws [ArgumentError] on an unknown `type` tag.
  factory NodeExtent.fromJson(Map<String, Object?> json) {
    switch (json['type']) {
      case 'parent':
        return const ParentExtent();
      case 'coordinate':
        return CoordinateExtent(decodeRect(json['rect']));
      default:
        throw ArgumentError.value(json, 'extent', 'Unknown extent type');
    }
  }
}

/// The node stays inside its parent's bounds.
///
/// The `'parent'` extent variant. A node without a
/// parent, or with [Node.expandParent] set, is unconstrained
/// (the parent grows instead of clamping).
final class ParentExtent extends NodeExtent {
  /// Constrains the node to its parent's bounds.
  const ParentExtent();

  @override
  Map<String, Object?> toJson() => <String, Object?>{'type': 'parent'};

  @override
  bool operator ==(Object other) => other is ParentExtent;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// The node stays inside a fixed rectangle.
///
/// Relative to the parent's top-left when the node has a parent, else
/// in flow coordinates — the same space as [Node.position].
final class CoordinateExtent extends NodeExtent {
  /// Constrains the node to [rect] in position space.
  const CoordinateExtent(this.rect);

  /// Allowed region, in the same space as [Node.position].
  final Rect rect;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': 'coordinate',
    'rect': encodeRect(rect),
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CoordinateExtent && other.rect == rect;
  }

  @override
  int get hashCode => Object.hash(runtimeType, rect);
}
