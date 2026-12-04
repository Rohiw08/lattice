import 'dart:math' as math;
import 'dart:ui';

import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';

/// Builds the path for one edge between its resolved anchors.
///
/// [type] values: `'bezier'` (default), `'straight'`, `'step'`,
/// `'smoothstep'`, and `'simplebezier'`; unknown types fall back to
/// `'bezier'`. [sourceNormal] / [targetNormal] are the outward unit
/// normals of the node sides the anchors resolve to; bezier control
/// points extend along them so edges leave and meet their handles
/// head-on. Step-family paths use them to route orthogonally. A zero
/// normal falls back to the horizontal default for that side.
Path latticeEdgePath({
  required Offset sourceAnchor,
  required Offset targetAnchor,
  String type = 'bezier',
  Offset sourceNormal = Offset.zero,
  Offset targetNormal = Offset.zero,
}) {
  switch (type) {
    case 'straight':
      return Path()
        ..moveTo(sourceAnchor.dx, sourceAnchor.dy)
        ..lineTo(targetAnchor.dx, targetAnchor.dy);
    case 'step':
    case 'smoothstep':
      final Offset sourceDir = _fallbackNormal(
        sourceNormal,
        sourceAnchor,
        targetAnchor,
        true,
      );
      final Offset targetDir = _fallbackNormal(
        targetNormal,
        sourceAnchor,
        targetAnchor,
        false,
      );
      final List<Offset> points = _orthogonalPoints(
        sourceAnchor,
        targetAnchor,
        sourceDir,
        targetDir,
      );
      return _orthogonalPath(points, rounded: type == 'smoothstep');
    case 'simplebezier':
      final Offset sourceDir = _fallbackNormal(
        sourceNormal,
        sourceAnchor,
        targetAnchor,
        true,
      );
      final Offset targetDir = _fallbackNormal(
        targetNormal,
        sourceAnchor,
        targetAnchor,
        false,
      );
      final Offset sourceControl = _simpleControl(
        sourceAnchor,
        targetAnchor,
        sourceDir,
      );
      final Offset targetControl = _simpleControl(
        targetAnchor,
        sourceAnchor,
        targetDir,
      );
      return Path()
        ..moveTo(sourceAnchor.dx, sourceAnchor.dy)
        ..cubicTo(
          sourceControl.dx,
          sourceControl.dy,
          targetControl.dx,
          targetControl.dy,
          targetAnchor.dx,
          targetAnchor.dy,
        );
    case 'bezier':
    default:
      final double dx = (targetAnchor.dx - sourceAnchor.dx).abs();
      final double dy = (targetAnchor.dy - sourceAnchor.dy).abs();
      // Control offset is 40% of the larger gap with a 20px floor, so
      // short edges still curve.
      final double spread = dx > dy ? dx : dy;
      final double offset = spread * 0.4 < 20.0 ? 20.0 : spread * 0.4;
      final Offset control1 = sourceNormal == Offset.zero
          ? sourceAnchor + Offset(offset, 0)
          : sourceAnchor + sourceNormal * offset;
      final Offset control2 = targetNormal == Offset.zero
          ? targetAnchor - Offset(offset, 0)
          : targetAnchor + targetNormal * offset;
      return Path()
        ..moveTo(sourceAnchor.dx, sourceAnchor.dy)
        ..cubicTo(
          control1.dx,
          control1.dy,
          control2.dx,
          control2.dy,
          targetAnchor.dx,
          targetAnchor.dy,
        );
  }
}

/// Midpoint of the straight segment between [edge]'s resolved anchors.
///
/// Anchor resolution matches the edge layer (default center ports or the
/// named handles). For non-straight edge types this is the documented
/// label approximation used for default labels: the
/// average of the two anchors. Both endpoint nodes must be present in
/// [nodes]; callers filter missing endpoints.
Offset latticeEdgeMidpoint(
  Map<String, Node> nodes,
  Edge edge, {
  required Offset defaultOrigin,
}) {
  final Node source = nodes[edge.source.nodeId]!;
  final Node target = nodes[edge.target.nodeId]!;
  final Offset sourceAnchor = latticeEdgeAnchor(
    nodes,
    source,
    edge.source.handleId,
    isSource: true,
    defaultOrigin: defaultOrigin,
  );
  final Offset targetAnchor = latticeEdgeAnchor(
    nodes,
    target,
    edge.target.handleId,
    isSource: false,
    defaultOrigin: defaultOrigin,
  );
  return (sourceAnchor + targetAnchor) / 2;
}

/// Arrow-head path for an edge [marker] at [anchor], pointing along
/// [direction].
///
/// [size] is the tip-to-base length. [EdgeMarker.arrowClosed]
/// returns a closed triangle to fill; [EdgeMarker.arrow] returns
/// two stroked wings. A zero [direction] yields an empty path.
Path latticeMarkerPath({
  required Offset anchor,
  required Offset direction,
  required EdgeMarker marker,
  required double size,
}) {
  if (direction == Offset.zero || size <= 0 || !size.isFinite) {
    return Path();
  }
  final Offset dir = direction / direction.distance;
  final Offset base = anchor - dir * size;
  final Offset perpendicular = Offset(-dir.dy, dir.dx) * (size * 0.45);
  final Offset wingA = base + perpendicular;
  final Offset wingB = base - perpendicular;
  final Path path = Path()..moveTo(anchor.dx, anchor.dy);
  switch (marker) {
    case EdgeMarker.arrowClosed:
      path
        ..lineTo(wingA.dx, wingA.dy)
        ..lineTo(wingB.dx, wingB.dy)
        ..close();
    case EdgeMarker.arrow:
      path
        ..lineTo(wingA.dx, wingA.dy)
        ..moveTo(anchor.dx, anchor.dy)
        ..lineTo(wingB.dx, wingB.dy);
  }
  return path;
}

/// Arrow-head paths for [start] / [end] markers on the given edge [path].
///
/// The start marker points along the edge away from the source anchor
/// (reversed tangent); the end marker points along the edge into the
/// target anchor. A null marker or an empty/degenerate path yields null
/// for that end. [size] is the marker's tip-to-base length.
({Path? start, Path? end}) latticeEdgeMarkerPaths({
  required Path path,
  required EdgeMarker? start,
  required EdgeMarker? end,
  required double size,
}) {
  if (start == null && end == null) {
    return (start: null, end: null);
  }
  PathMetric? first;
  PathMetric? last;
  for (final PathMetric metric in path.computeMetrics()) {
    first ??= metric;
    last = metric;
  }
  Path? startPath;
  if (start != null && first != null) {
    final Tangent? tangent = first.getTangentForOffset(0);
    if (tangent != null) {
      startPath = latticeMarkerPath(
        anchor: tangent.position,
        direction: -tangent.vector,
        marker: start,
        size: size,
      );
    }
  }
  Path? endPath;
  if (end != null && last != null) {
    final Tangent? tangent = last.getTangentForOffset(last.length);
    if (tangent != null) {
      endPath = latticeMarkerPath(
        anchor: tangent.position,
        direction: tangent.vector,
        marker: end,
        size: size,
      );
    }
  }
  return (start: startPath, end: endPath);
}

/// Splits [source] into dashes of [dash] px separated by [gap] px,
/// starting [phase] px into the pattern.
///
/// Animating an edge is drawing the same path with an advancing [phase]
/// (one period per cycle). A non-positive period returns [source]
/// undashed. Sub-paths are dashed independently.
Path latticeDashedPath(
  Path source, {
  double dash = 5,
  double gap = 5,
  double phase = 0,
}) {
  final double period = dash + gap;
  if (period <= 0) return source;
  final double shift = phase % period;
  final Path result = Path();
  for (final PathMetric metric in source.computeMetrics()) {
    double start = -shift;
    while (start < metric.length) {
      final double from = start.clamp(0.0, metric.length);
      final double to = (start + dash).clamp(0.0, metric.length);
      if (to > from) {
        result.addPath(metric.extractPath(from, to), Offset.zero);
      }
      start += period;
    }
  }
  return result;
}

/// Splits [source] into dashes following [pattern], an alternating
/// dash/gap list in px (e.g. `<double>[6, 3, 2, 3]`).
///
/// Odd-length patterns repeat to pair up (SVG dasharray rule); an empty
/// or fully non-positive pattern returns [source] undashed. [phase]
/// starts the pattern that many px into its cycle. Sub-paths dash
/// independently.
Path latticePatternDashedPath(
  Path source,
  List<double> pattern, {
  double phase = 0,
}) {
  final List<double> cycle = <double>[
    for (final double segment in pattern)
      if (segment.isFinite && segment > 0) segment,
  ];
  if (cycle.isEmpty) return source;
  if (cycle.length.isOdd) cycle.addAll(List<double>.of(cycle));
  final double period = cycle.fold(0.0, (double sum, double s) => sum + s);
  final double shift = phase % period;
  final Path result = Path();
  for (final PathMetric metric in source.computeMetrics()) {
    int index = 0;
    double intoCycle = shift;
    while (intoCycle >= cycle[index]) {
      intoCycle -= cycle[index];
      index = (index + 1) % cycle.length;
    }
    double cursor = -intoCycle;
    double remaining = cycle[index] - intoCycle;
    bool on = index.isEven;
    while (cursor < metric.length) {
      final double from = cursor.clamp(0.0, metric.length);
      final double to = (cursor + remaining).clamp(0.0, metric.length);
      if (on && to > from) {
        result.addPath(metric.extractPath(from, to), Offset.zero);
      }
      cursor += remaining;
      index = (index + 1) % cycle.length;
      remaining = cycle[index];
      on = index.isEven;
    }
  }
  return result;
}

/// Approximate shortest distance from [point] to [path].
///
/// Samples each sub-path every [step] flow px and measures against the
/// resulting polyline. Used by edge hit-testing, where a few px of error
/// at high zoom are invisible under the hit tolerance.
double latticeDistanceToPath(Path path, Offset point, {double step = 4.0}) {
  var best = double.infinity;
  for (final PathMetric metric in path.computeMetrics()) {
    final int steps = math.max(1, (metric.length / step).ceil());
    Offset? previous;
    for (var i = 0; i <= steps; i++) {
      final Tangent? tangent = metric.getTangentForOffset(
        metric.length * i / steps,
      );
      if (tangent == null) continue;
      final Offset current = tangent.position;
      if (previous != null) {
        best = math.min(best, _distanceToSegment(point, previous, current));
      }
      previous = current;
    }
  }
  return best;
}

const double _stepOffset = 20.0;
const double _smoothRadius = 5.0;

/// Outward side for step routing; zero normals fall back to the
/// horizontal side facing the other anchor.
Offset _fallbackNormal(
  Offset normal,
  Offset source,
  Offset target,
  bool isSource,
) {
  if (normal != Offset.zero) return normal;
  final bool right = target.dx >= source.dx;
  if (isSource) return Offset(right ? 1 : -1, 0);
  return Offset(right ? -1 : 1, 0);
}

/// Orthogonal route from [source] to [target] with an [Offset]'d gap on
/// each side, split at the midpoint of the primary axis.
List<Offset> _orthogonalPoints(
  Offset source,
  Offset target,
  Offset sourceDir,
  Offset targetDir,
) {
  final Offset sourceGapped = source + sourceDir * _stepOffset;
  final Offset targetGapped = target + targetDir * _stepOffset;
  final bool sourceHorizontal = sourceDir.dx != 0;
  final bool targetHorizontal = targetDir.dx != 0;
  final List<Offset> middle;
  if (sourceHorizontal && targetHorizontal) {
    final double midX = (sourceGapped.dx + targetGapped.dx) / 2;
    middle = <Offset>[
      sourceGapped,
      Offset(midX, sourceGapped.dy),
      Offset(midX, targetGapped.dy),
      targetGapped,
    ];
  } else if (!sourceHorizontal && !targetHorizontal) {
    final double midY = (sourceGapped.dy + targetGapped.dy) / 2;
    middle = <Offset>[
      sourceGapped,
      Offset(sourceGapped.dx, midY),
      Offset(targetGapped.dx, midY),
      targetGapped,
    ];
  } else if (sourceHorizontal) {
    middle = <Offset>[
      sourceGapped,
      Offset(targetGapped.dx, sourceGapped.dy),
      targetGapped,
    ];
  } else {
    middle = <Offset>[
      sourceGapped,
      Offset(sourceGapped.dx, targetGapped.dy),
      targetGapped,
    ];
  }
  return _dedupe(<Offset>[source, ...middle, target]);
}

List<Offset> _dedupe(List<Offset> points) {
  final List<Offset> result = <Offset>[];
  for (final Offset point in points) {
    if (result.isEmpty || result.last != point) result.add(point);
  }
  return result;
}

Path _orthogonalPath(List<Offset> points, {required bool rounded}) {
  final Path path = Path()..moveTo(points.first.dx, points.first.dy);
  if (!rounded) {
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    return path;
  }
  for (var i = 1; i < points.length - 1; i++) {
    _bend(path, points[i - 1], points[i], points[i + 1]);
  }
  path.lineTo(points.last.dx, points.last.dy);
  return path;
}

/// Rounds the corner at [b] between [a] and [c] with a quadratic.
void _bend(Path path, Offset a, Offset b, Offset c) {
  final double bendSize = math.min(
    math.min((a - b).distance / 2, (b - c).distance / 2),
    _smoothRadius,
  );
  if ((a.dx == b.dx && b.dx == c.dx) || (a.dy == b.dy && b.dy == c.dy)) {
    path.lineTo(b.dx, b.dy);
    return;
  }
  if (a.dy == b.dy) {
    final double xDir = a.dx < c.dx ? -1 : 1;
    final double yDir = a.dy < c.dy ? 1 : -1;
    path
      ..lineTo(b.dx + bendSize * xDir, b.dy)
      ..quadraticBezierTo(b.dx, b.dy, b.dx, b.dy + bendSize * yDir);
    return;
  }
  final double xDir = a.dx < c.dx ? 1 : -1;
  final double yDir = a.dy < c.dy ? -1 : 1;
  path
    ..lineTo(b.dx, b.dy + bendSize * yDir)
    ..quadraticBezierTo(b.dx, b.dy, b.dx + bendSize * xDir, b.dy);
}

Offset _simpleControl(Offset from, Offset to, Offset normal) {
  if (normal.dx != 0) return Offset((from.dx + to.dx) / 2, from.dy);
  return Offset(from.dx, (from.dy + to.dy) / 2);
}

double _distanceToSegment(Offset point, Offset a, Offset b) {
  final Offset ab = b - a;
  final double lengthSquared = ab.dx * ab.dx + ab.dy * ab.dy;
  if (lengthSquared == 0) return (point - a).distance;
  final double t =
      (((point.dx - a.dx) * ab.dx + (point.dy - a.dy) * ab.dy) / lengthSquared)
          .clamp(0.0, 1.0);
  return (point - (a + ab * t)).distance;
}
