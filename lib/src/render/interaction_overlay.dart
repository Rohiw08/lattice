import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/lattice_theme.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/session_providers.dart';
import 'package:lattice/src/render/edge_paths.dart';

/// In-progress connection/reconnection preview geometry in flow space.
@immutable
class ConnectionLine {
  /// Creates preview geometry; [sourceNormal] defaults to zero, which paints
  /// the horizontal fallback curve.
  const ConnectionLine({
    required this.start,
    required this.end,
    this.sourceNormal = Offset.zero,
  });

  /// Flow-space anchor the drag started from (the source handle center).
  final Offset start;

  /// Flow-space free end (the live pointer position).
  final Offset end;

  /// Outward normal of the source handle; zero falls back to the
  /// horizontal preview.
  final Offset sourceNormal;

  /// The default preview curve for this line (bezier along the source
  /// normal). Builders that want the default shape can stroke this path.
  Path get path => latticeEdgePath(
    sourceAnchor: start,
    targetAnchor: end,
    sourceNormal: sourceNormal,
  );

  /// Bounds of [path] in flow space.
  Rect get bounds => path.getBounds();
}

/// Builds a custom in-progress connection/reconnection preview.
///
/// The widget mounts inside the camera transform with tight pane-sized
/// constraints, so it paints in flow coordinates exactly like the edge
/// layers. It never receives pointer events.
typedef ConnectionLineBuilder =
    Widget Function(BuildContext context, ConnectionLine line);

/// Flow-space interaction chrome: the marquee rectangle and the
/// in-progress connection/reconnection preview line.
///
/// Mounted inside the camera transform above the node layer. Pointer
/// events pass through ([IgnorePointer]) — the gesture router owns input.
/// When [connectionLineBuilder] is set it replaces the painted preview
/// (the painter still draws the marquee).
class LatticeInteractionOverlay extends ConsumerWidget {
  const LatticeInteractionOverlay({super.key, this.connectionLineBuilder});

  final ConnectionLineBuilder? connectionLineBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DragState drag = ref.watch(latticeDragProvider);
    final Map<String, Node> nodes = ref.watch(latticeNodesProvider);
    final LatticeTheme theme =
        LatticeThemeScope.maybeOf(context) ?? LatticeTheme.light();
    final Offset? start = drag.from == null
        ? null
        : latticeEndpointCenter(nodes, drag.from!, defaultOrigin: Offset.zero);
    final Offset sourceNormal = drag.from == null
        ? Offset.zero
        : _endpointNormal(nodes, drag.from!);
    ConnectionLine? line;
    if (start != null && drag.liveEnd != null) {
      line = ConnectionLine(
        start: start,
        end: drag.liveEnd!,
        sourceNormal: sourceNormal,
      );
    }
    final ConnectionLineBuilder? builder = connectionLineBuilder;
    return SizedBox.expand(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: <Widget>[
            CustomPaint(
              painter: LatticeInteractionPainter(
                marquee: drag.rect,
                connectionStart: start,
                connectionEnd: drag.liveEnd,
                connectionSourceNormal: sourceNormal,
                selectionStyle: theme.resolvedSelection,
                connectionStyle: theme.resolvedConnection,
                paintConnection: builder == null,
              ),
            ),
            if (line != null && builder != null) builder(context, line),
          ],
        ),
      ),
    );
  }
}

/// Outward normal of the handle the in-progress connection started from;
/// zero when the node is gone so the painter falls back to the
/// horizontal preview.
Offset _endpointNormal(Map<String, Node> nodes, Endpoint from) {
  final Node? node = nodes[from.nodeId];
  if (node == null) return Offset.zero;
  return latticeEdgeNormal(
    nodes,
    node,
    from.handleId,
    isSource: true,
    defaultOrigin: Offset.zero,
  );
}

/// Paints the marquee and connection preview; repaints only when their
/// geometry or the two styles change.
class LatticeInteractionPainter extends CustomPainter {
  const LatticeInteractionPainter({
    required this.marquee,
    required this.connectionStart,
    required this.connectionEnd,
    this.connectionSourceNormal = Offset.zero,
    required this.selectionStyle,
    required this.connectionStyle,
    this.paintConnection = true,
  });

  final Rect? marquee;
  final Offset? connectionStart;
  final Offset? connectionEnd;
  final Offset connectionSourceNormal;
  final SelectionStyle selectionStyle;
  final ConnectionStyle connectionStyle;

  /// Whether the default preview path + free-end dot paint. False when a
  /// [ConnectionLineBuilder] owns the preview.
  final bool paintConnection;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect? rect = marquee;
    if (rect != null) {
      canvas.drawRect(rect, Paint()..color = selectionStyle.fill);
      final Paint stroke = Paint()
        ..color = selectionStyle.stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = selectionStyle.strokeWidth;
      canvas.drawPath(
        _dashedRect(
          rect,
          dash: selectionStyle.dashLength,
          gap: selectionStyle.gapLength,
        ),
        stroke,
      );
    }
    final Offset? start = connectionStart;
    final Offset? end = connectionEnd;
    if (paintConnection && start != null && end != null) {
      final Path path = latticeEdgePath(
        sourceAnchor: start,
        targetAnchor: end,
        sourceNormal: connectionSourceNormal,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = connectionStyle.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = connectionStyle.width,
      );
      canvas.drawCircle(
        end,
        connectionStyle.width * 2,
        Paint()..color = connectionStyle.color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant LatticeInteractionPainter oldDelegate) {
    return marquee != oldDelegate.marquee ||
        connectionStart != oldDelegate.connectionStart ||
        connectionEnd != oldDelegate.connectionEnd ||
        connectionSourceNormal != oldDelegate.connectionSourceNormal ||
        selectionStyle != oldDelegate.selectionStyle ||
        connectionStyle != oldDelegate.connectionStyle ||
        paintConnection != oldDelegate.paintConnection;
  }
}

Path _dashedRect(Rect rect, {required double dash, required double gap}) {
  if (dash <= 0) return Path()..addRect(rect);
  final Path result = Path();
  final double spacing = gap < 0 ? 0 : gap;
  final List<List<Offset>> edges = <List<Offset>>[
    <Offset>[rect.topLeft, rect.topRight],
    <Offset>[rect.topRight, rect.bottomRight],
    <Offset>[rect.bottomRight, rect.bottomLeft],
    <Offset>[rect.bottomLeft, rect.topLeft],
  ];
  for (final List<Offset> edge in edges) {
    final Offset delta = edge[1] - edge[0];
    final double length = delta.distance;
    if (length == 0) continue;
    final Offset unit = delta / length;
    var distance = 0.0;
    while (distance < length) {
      final double next = (distance + dash).clamp(0.0, length);
      result
        ..moveTo(
          edge[0].dx + unit.dx * distance,
          edge[0].dy + unit.dy * distance,
        )
        ..lineTo(edge[0].dx + unit.dx * next, edge[0].dy + unit.dy * next);
      distance = next + spacing;
    }
  }
  return result;
}
