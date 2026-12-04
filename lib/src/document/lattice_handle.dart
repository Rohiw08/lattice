import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:lattice/src/internal/json_geometry.dart';

/// Which side of a node a handle belongs to.
enum HandleType {
  /// Emits connections; painted by default at the bottom-center.
  source,

  /// Accepts connections; painted by default at the top-center.
  target,
}

/// Minimum handle hit-test extent per axis: `max(handle size, 20)`.
///
/// Shared by the visual hit area in [LatticeHandleWidget] and the
/// router/controller hit probes so what you can see is what you can hit.
double latticeHandleHitExtent(double size) => size < 20.0 ? 20.0 : size;

/// An immutable connection point on a [Node].
@immutable
class Handle {
  /// Creates a handle; the rect defaults to 6x6 flow px.
  const Handle({
    required this.id,
    required this.type,
    required this.position,
    this.size = const Size(6, 6),
  });

  /// Id used by [Endpoint.handleId] to attach edges.
  final String id;

  /// Whether the handle emits or accepts connections.
  final HandleType type;

  /// Top-left offset of the handle rect, relative to the node top-left.
  final Offset position;

  /// Rect size in flow px; hit testing never goes below 20px per axis (see
  /// [latticeHandleHitExtent]).
  final Size size;

  /// Returns a copy with the given fields replaced.
  Handle copyWith({
    String? id,
    HandleType? type,
    Offset? position,
    Size? size,
  }) {
    return Handle(
      id: id ?? this.id,
      type: type ?? this.type,
      position: position ?? this.position,
      size: size ?? this.size,
    );
  }

  /// JSON form of this handle.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'type': type.name,
      'position': encodeOffset(position),
      'size': encodeSize(size),
    };
  }

  /// Restores a handle written by [toJson].
  ///
  /// Throws on an unknown [HandleType] name or malformed geometry.
  factory Handle.fromJson(Map<String, Object?> json) {
    return Handle(
      id: json['id'] as String,
      type: HandleType.values.byName(json['type'] as String),
      position: decodeOffset(json['position']),
      size: decodeSize(json['size']),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Handle &&
        other.id == id &&
        other.type == type &&
        other.position == position &&
        other.size == size;
  }

  @override
  int get hashCode => Object.hash(id, type, position, size);
}
