import 'dart:ui';

/// JSON codecs shared by the document models.
///
/// Decoding is intentionally strict: malformed maps throw so corrupt
/// documents fail at the boundary instead of producing silent geometry.
Map<String, Object?> encodeOffset(Offset offset) {
  return <String, Object?>{'dx': offset.dx, 'dy': offset.dy};
}

Offset decodeOffset(Object? json) {
  final Map<String, dynamic> map = json as Map<String, dynamic>;
  return Offset((map['dx'] as num).toDouble(), (map['dy'] as num).toDouble());
}

Map<String, Object?> encodeSize(Size size) {
  return <String, Object?>{'width': size.width, 'height': size.height};
}

Size decodeSize(Object? json) {
  final Map<String, dynamic> map = json as Map<String, dynamic>;
  return Size(
    (map['width'] as num).toDouble(),
    (map['height'] as num).toDouble(),
  );
}

Map<String, Object?> encodeRect(Rect rect) {
  return <String, Object?>{
    'left': rect.left,
    'top': rect.top,
    'right': rect.right,
    'bottom': rect.bottom,
  };
}

Rect decodeRect(Object? json) {
  final Map<String, dynamic> map = json as Map<String, dynamic>;
  return Rect.fromLTRB(
    (map['left'] as num).toDouble(),
    (map['top'] as num).toDouble(),
    (map['right'] as num).toDouble(),
    (map['bottom'] as num).toDouble(),
  );
}

double finiteOrZero(double value) => value.isFinite ? value : 0.0;
