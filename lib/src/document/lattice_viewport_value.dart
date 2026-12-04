import 'package:flutter/widgets.dart';
import 'package:lattice/src/internal/json_geometry.dart';

/// An immutable pan/zoom camera value.
///
/// Flow→screen mapping is scale-then-translate:
/// `screen = offset + zoom * flow`.
@immutable
class ViewportValue {
  /// Creates a viewport; defaults to identity (no pan, no zoom).
  const ViewportValue({this.offset = Offset.zero, this.zoom = 1.0});

  /// Screen-space translation in logical px, applied after scaling.
  final Offset offset;

  /// Scale factor, where 1.0 is 100%.
  final double zoom;

  /// Returns a copy; omitted fields keep their current value.
  ViewportValue copyWith({Offset? offset, double? zoom}) {
    return ViewportValue(
      offset: offset ?? this.offset,
      zoom: zoom ?? this.zoom,
    );
  }

  /// JSON form of this viewport.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'offset': <String, Object?>{'dx': offset.dx, 'dy': offset.dy},
      'zoom': zoom,
    };
  }

  /// Restores a viewport written by [toJson].
  ///
  /// Missing or non-finite values fall back to zero offset and 1.0 zoom
  /// instead of throwing.
  factory ViewportValue.fromJson(Map<String, Object?> json) {
    final offsetJson = json['offset'] as Map<String, dynamic>?;
    return ViewportValue(
      offset: offsetJson == null
          ? Offset.zero
          : Offset(
              finiteOrZero((offsetJson['dx'] as num?)?.toDouble() ?? 0.0),
              finiteOrZero((offsetJson['dy'] as num?)?.toDouble() ?? 0.0),
            ),
      zoom: finiteOrZero((json['zoom'] as num?)?.toDouble() ?? 1.0),
    );
  }

  /// Flow→screen transform: applying it to a flow point yields
  /// `offset + zoom * flow`.
  ///
  /// Built as translate-then-scale (`T * S`) so the translation stays
  /// unscaled. (Note: `scale(..)..translate(..)` would yield `S * T` and
  /// scale the translation by [zoom]; the round-trip and screen-mapping
  /// tests pin the `offset + zoom * flow` behavior.)
  Matrix4 toMatrix() {
    return Matrix4.identity()
      ..translateByDouble(offset.dx, offset.dy, 0.0, 1.0)
      ..scaleByDouble(zoom, zoom, zoom, 1.0);
  }

  /// Inverse of [toMatrix]: reads the translation and uniform scale back,
  /// normalizing non-finite entries to their identity values.
  factory ViewportValue.fromMatrix(Matrix4 m) {
    return ViewportValue(
      offset: Offset(finiteOrZero(m.storage[12]), finiteOrZero(m.storage[13])),
      zoom: finiteOrZero(m.storage[0]),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ViewportValue &&
        other.offset == offset &&
        other.zoom == zoom;
  }

  @override
  int get hashCode => Object.hash(offset, zoom);
}
