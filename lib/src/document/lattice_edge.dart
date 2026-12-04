import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

const Object _unset = Object();

/// Arrow style for [Edge.markerStart] / [Edge.markerEnd].
///
/// Markers inherit the edge stroke color (selected or not) and scale
/// with the stroke width.
enum EdgeMarker {
  /// Two stroked wings, like an open arrow.
  arrow,

  /// A filled triangle.
  arrowClosed,
}

/// One end of a [Edge]: the node plus the optional handle on it.
@immutable
class Endpoint {
  /// Creates an endpoint on [nodeId], optionally pinned to [handleId].
  const Endpoint({required this.nodeId, this.handleId});

  /// Id of the node this end attaches to.
  final String nodeId;

  /// Handle on that node, or null for the node's default anchor.
  final String? handleId;

  /// JSON form of this endpoint.
  Map<String, Object?> toJson() {
    return <String, Object?>{'nodeId': nodeId, 'handleId': handleId};
  }

  /// Restores an endpoint written by [toJson].
  factory Endpoint.fromJson(Map<String, Object?> json) {
    return Endpoint(
      nodeId: json['nodeId'] as String,
      handleId: json['handleId'] as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Endpoint &&
        other.nodeId == nodeId &&
        other.handleId == handleId;
  }

  @override
  int get hashCode => Object.hash(nodeId, handleId);
}

/// An immutable directed connection between two nodes.
@immutable
class Edge {
  /// Creates an edge; [type] defaults to `default`, which paints the built-in
  /// bezier stroke.
  const Edge({
    required this.id,
    required this.source,
    required this.target,
    this.type = 'default',
    this.data,
    this.label,
    this.animated = false,
    this.markerStart,
    this.markerEnd,
    this.hidden,
    this.selectable,
    this.deletable,
    this.zIndex = 0,
    this.color,
    this.width,
    this.dash,
    this.labelColor,
    this.labelBackground,
    this.markerColor,
  });

  /// Identity, unique within a document.
  final String id;

  /// Node and handle the stroke starts from.
  final Endpoint source;

  /// Node and handle the stroke ends at.
  final Endpoint target;

  /// Type key that selects a [EdgeBuilder] or the built-in path.
  final String type;

  /// Opaque payload carried with the edge; not interpreted by the canvas.
  final Object? data;

  /// Text drawn in a pill on the edge; null draws no label.
  final String? label;

  /// Whether the stroke animates along its path (flowing dashes).
  final bool animated;

  /// Arrow drawn at the source anchor, pointing away from the edge.
  final EdgeMarker? markerStart;

  /// Arrow drawn at the target anchor, pointing into it.
  final EdgeMarker? markerEnd;

  /// Whether the edge is hidden; null keeps the default.
  final bool? hidden;

  /// Whether pointer selection may pick the edge; null keeps the default.
  final bool? selectable;

  /// Whether delete verbs may remove the edge; null keeps the default.
  final bool? deletable;

  /// Paint order; higher values paint on top of other edges.
  final int zIndex;

  /// Stroke color override; null inherits the theme for both the normal
  /// and the selected state.
  final Color? color;

  /// Stroke width override; null inherits the theme for both the normal
  /// and the selected state. Markers scale with the resolved width.
  final double? width;

  /// Dash/gap pattern in flow px, e.g. `` `<double>[6, 3]` ``. An odd-length
  /// pattern repeats to pair up (SVG dasharray rule). Null paints solid.
  /// Animated edges ignore the pattern in favor of the flow animation.
  final List<double>? dash;

  /// Default label text color override; null inherits the theme's
  /// [EdgeLabelStyle.textStyle] color.
  final Color? labelColor;

  /// Default label pill background override; null inherits the theme's
  /// [EdgeLabelStyle.background].
  final Color? labelBackground;

  /// Arrow color override for [markerStart] and [markerEnd]; null inherits
  /// the resolved stroke color. Isolates the arrow color from the line
  /// color, so each marker can be tinted independently.
  final Color? markerColor;

  /// Returns a copy. Nullable fields are cleared by passing `null`
  /// explicitly; omitted fields keep their current value.
  Edge copyWith({
    String? id,
    Endpoint? source,
    Endpoint? target,
    String? type,
    Object? data = _unset,
    Object? label = _unset,
    bool? animated,
    Object? markerStart = _unset,
    Object? markerEnd = _unset,
    Object? hidden = _unset,
    Object? selectable = _unset,
    Object? deletable = _unset,
    int? zIndex,
    Object? color = _unset,
    Object? width = _unset,
    Object? dash = _unset,
    Object? labelColor = _unset,
    Object? labelBackground = _unset,
    Object? markerColor = _unset,
  }) {
    return Edge(
      id: id ?? this.id,
      source: source ?? this.source,
      target: target ?? this.target,
      type: type ?? this.type,
      data: identical(data, _unset) ? this.data : data,
      label: identical(label, _unset) ? this.label : label as String?,
      animated: animated ?? this.animated,
      markerStart: identical(markerStart, _unset)
          ? this.markerStart
          : markerStart as EdgeMarker?,
      markerEnd: identical(markerEnd, _unset)
          ? this.markerEnd
          : markerEnd as EdgeMarker?,
      hidden: identical(hidden, _unset) ? this.hidden : hidden as bool?,
      selectable: identical(selectable, _unset)
          ? this.selectable
          : selectable as bool?,
      deletable: identical(deletable, _unset)
          ? this.deletable
          : deletable as bool?,
      zIndex: zIndex ?? this.zIndex,
      color: identical(color, _unset) ? this.color : color as Color?,
      width: identical(width, _unset)
          ? this.width
          : (width as num?)?.toDouble(),
      dash: identical(dash, _unset) ? this.dash : dash as List<double>?,
      labelColor: identical(labelColor, _unset)
          ? this.labelColor
          : labelColor as Color?,
      labelBackground: identical(labelBackground, _unset)
          ? this.labelBackground
          : labelBackground as Color?,
      markerColor: identical(markerColor, _unset)
          ? this.markerColor
          : markerColor as Color?,
    );
  }

  /// JSON form of this edge; colors are written as 32-bit ARGB integers.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'source': source.toJson(),
      'target': target.toJson(),
      'type': type,
      'data': data,
      'label': label,
      'animated': animated,
      'markerStart': markerStart?.name,
      'markerEnd': markerEnd?.name,
      'hidden': hidden,
      'selectable': selectable,
      'deletable': deletable,
      'zIndex': zIndex,
      'color': color?.toARGB32(),
      'width': width,
      'dash': dash,
      'labelColor': labelColor?.toARGB32(),
      'labelBackground': labelBackground?.toARGB32(),
      'markerColor': markerColor?.toARGB32(),
    };
  }

  /// Restores an edge written by [toJson].
  ///
  /// Unknown marker names, non-positive widths, and malformed dash patterns
  /// decode to null rather than throwing.
  factory Edge.fromJson(Map<String, Object?> json) {
    return Edge(
      id: json['id'] as String,
      source: Endpoint.fromJson(json['source'] as Map<String, dynamic>),
      target: Endpoint.fromJson(json['target'] as Map<String, dynamic>),
      type: json['type'] as String? ?? 'default',
      data: json['data'],
      label: json['label'] as String?,
      animated: json['animated'] as bool? ?? false,
      // Unknown names (hand-edited JSON) decode to null, like absent.
      markerStart: _decodeMarker(json['markerStart']),
      markerEnd: _decodeMarker(json['markerEnd']),
      hidden: json['hidden'] as bool?,
      selectable: json['selectable'] as bool?,
      deletable: json['deletable'] as bool?,
      zIndex: json['zIndex'] as int? ?? 0,
      // Malformed style values decode to null instead of throwing.
      color: _decodeColor(json['color']),
      width: _decodeWidth(json['width']),
      dash: _decodeDash(json['dash']),
      labelColor: _decodeColor(json['labelColor']),
      labelBackground: _decodeColor(json['labelBackground']),
      markerColor: _decodeColor(json['markerColor']),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Edge &&
        other.id == id &&
        other.source == source &&
        other.target == target &&
        other.type == type &&
        other.data == data &&
        other.label == label &&
        other.animated == animated &&
        other.markerStart == markerStart &&
        other.markerEnd == markerEnd &&
        other.hidden == hidden &&
        other.selectable == selectable &&
        other.deletable == deletable &&
        other.zIndex == zIndex &&
        other.color == color &&
        other.width == width &&
        listEquals(other.dash, dash) &&
        other.labelColor == labelColor &&
        other.labelBackground == labelBackground &&
        other.markerColor == markerColor;
  }

  @override
  int get hashCode => Object.hash(
    id,
    source,
    target,
    type,
    data,
    label,
    animated,
    markerStart,
    markerEnd,
    hidden,
    selectable,
    deletable,
    zIndex,
    color,
    width,
    dash == null ? null : Object.hashAll(dash!),
    labelColor,
    labelBackground,
    markerColor,
  );
}

EdgeMarker? _decodeMarker(Object? json) {
  return json is String ? EdgeMarker.values.asNameMap()[json] : null;
}

Color? _decodeColor(Object? json) => json is int ? Color(json) : null;

double? _decodeWidth(Object? json) {
  if (json is! num || !json.isFinite || json <= 0) return null;
  return json.toDouble();
}

List<double>? _decodeDash(Object? json) {
  if (json is! List || json.isEmpty) return null;
  final List<double> values = <double>[];
  for (final Object? item in json) {
    if (item is! num || !item.isFinite || item <= 0) return null;
    values.add(item.toDouble());
  }
  return List<double>.unmodifiable(values);
}
