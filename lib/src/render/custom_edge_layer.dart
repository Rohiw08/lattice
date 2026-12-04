import 'package:flutter/widgets.dart';
import 'package:lattice/src/document/lattice_edge.dart';

/// Builds the widget for a custom edge type.
///
/// The builder fully owns the edge's visuals: the painter and the default
/// label layer skip edges whose type has a registered builder. The widget
/// is positioned at [EdgeGeometry.bounds]`.topLeft` in flow space
/// (the canvas transform applies the camera); it sizes itself, and
/// everything else in [geometry] is expressed in edge-local coordinates
/// relative to that origin.
///
/// Interactive content (buttons, sliders) inside the widget should be
/// wrapped in [NoDrag] / [NoPan] like node bodies, so
/// gestures on them never start a canvas marquee or pan.
typedef EdgeBuilder =
    Widget Function(BuildContext context, Edge edge, EdgeGeometry geometry);

/// Resolved geometry for one edge, handed to [EdgeBuilder]s.
///
/// Anchors, normals, and [path] are edge-local: they share the origin of
/// the widget's mount point at [bounds]`.topLeft`. [bounds] itself is in
/// flow-space coordinates.
@immutable
class EdgeGeometry {
  /// Creates resolved geometry for one edge.
  const EdgeGeometry({
    required this.sourceAnchor,
    required this.targetAnchor,
    required this.sourceNormal,
    required this.targetNormal,
    required this.bounds,
    required this.path,
  });

  /// Source anchor, edge-local.
  final Offset sourceAnchor;

  /// Target anchor, edge-local.
  final Offset targetAnchor;

  /// Source outward unit normal, edge-local direction.
  final Offset sourceNormal;

  /// Target outward unit normal, edge-local direction.
  final Offset targetNormal;

  /// Flow-space bounds of [path]; the built widget mounts at its top-left.
  final Rect bounds;

  /// The cached edge path translated so [bounds]`.topLeft` is the origin.
  final Path path;

  /// Size of [bounds].
  Size get size => bounds.size;
}

/// Mounts one built widget per custom edge, in document order above the
/// edge painters.
class LatticeCustomEdgeLayer extends StatelessWidget {
  const LatticeCustomEdgeLayer({
    super.key,
    required this.customEdges,
    required this.builders,
  });

  /// Visible edges whose type has a registered builder, with resolved
  /// geometry.
  final List<({Edge edge, EdgeGeometry geometry})> customEdges;

  final Map<String, EdgeBuilder> builders;

  @override
  Widget build(BuildContext context) {
    if (customEdges.isEmpty) return const SizedBox.shrink();
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        for (final ({Edge edge, EdgeGeometry geometry}) entry in customEdges)
          Positioned(
            key: ValueKey<String>('latticeCustomEdge-${entry.edge.id}'),
            left: entry.geometry.bounds.left,
            top: entry.geometry.bounds.top,
            child: builders[entry.edge.type]!(
              context,
              entry.edge,
              entry.geometry,
            ),
          ),
      ],
    );
  }
}
