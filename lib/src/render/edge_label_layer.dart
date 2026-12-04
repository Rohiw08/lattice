import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/lattice_camera.dart';
import 'package:lattice/src/canvas/lattice_cull.dart';
import 'package:lattice/src/canvas/lattice_theme.dart';
import 'package:lattice/src/document/lattice_document.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/session_providers.dart';
import 'package:lattice/src/render/edge_layer.dart';
import 'package:lattice/src/render/edge_paths.dart';

/// Builds the label widget for [edge].
typedef EdgeLabelBuilder = Widget Function(BuildContext context, Edge edge);

/// Virtualized edge label layer, mounted above the edge layer.
///
/// Labels are computed from the document directly: each edge's endpoints
/// resolve to node absolute positions, and the label anchor is the
/// midpoint of that straight segment ([latticeEdgeMidpoint]). For bezier
/// edges this is a documented approximation (the average of the two
/// anchors). This layer deliberately owns NO second
/// [EdgePathCache], so there is zero duplicated cache sync work with
/// [LatticeEdgeLayer] — it only reads the paint version as a change
/// signal.
///
/// Only edges that (a) have a builder for their `type` or a non-null
/// [Edge.label], (b) have both endpoints present, and (c) have a
/// visible midpoint mount a label. Registered builders win over
/// [Edge.label]; a label without a builder renders the theme's
/// default pill ([LatticeTheme.resolvedLabel]).
/// Shell instances are stable per edge id across rebuilds (same
/// element-map pattern as the node shells).
class LatticeEdgeLabelLayer extends ConsumerStatefulWidget {
  const LatticeEdgeLabelLayer({
    super.key,
    required this.labelBuilders,
    this.customEdgeTypes = const <String>{},
  });

  final Map<String, EdgeLabelBuilder> labelBuilders;

  /// Edge types with a registered custom builder in the edge layer; those
  /// edges own their labels, so this layer never mounts one.
  final Set<String> customEdgeTypes;

  @override
  ConsumerState<LatticeEdgeLabelLayer> createState() =>
      _LatticeEdgeLabelLayerState();
}

class _LatticeEdgeLabelLayerState extends ConsumerState<LatticeEdgeLabelLayer> {
  final Map<String, _LatticeEdgeLabelShell> _shells =
      <String, _LatticeEdgeLabelShell>{};

  @override
  void didUpdateWidget(covariant LatticeEdgeLabelLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.labelBuilders, widget.labelBuilders) ||
        !setEquals(oldWidget.customEdgeTypes, widget.customEdgeTypes)) {
      _shells.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final Document doc = ref.watch(latticeDocumentProvider);
    final Size? paneSize = ref.watch(latticePaneSizeProvider);
    ref.watch(latticeEdgePaintVersionProvider);
    ref.watch(latticeViewportRevisionProvider);
    final (Map<String, Offset>, Map<String, Size>, String?) live = ref.watch(
      latticeDragProvider.select(
        (DragState drag) =>
            (drag.livePositions, drag.liveSizes, drag.reconnectEdgeId),
      ),
    );
    final Map<String, Node> nodes = latticeLiveNodes(
      doc.nodes,
      live.$1,
      live.$2,
    );
    final Matrix4 matrix = ref.read(latticeCameraProvider);

    Rect? visible;
    if (paneSize != null) {
      final Rect screenRect = Offset.zero & paneSize;
      visible = MatrixUtils.inverseTransformRect(matrix, screenRect);
    }

    final List<String> ids = <String>[];
    for (final Edge edge in doc.edges.values) {
      if (edge.hidden == true) continue;
      if (live.$3 == edge.id) continue;
      if (widget.customEdgeTypes.contains(edge.type)) continue;
      if (!widget.labelBuilders.containsKey(edge.type) && edge.label == null) {
        continue;
      }
      final Node? source = nodes[edge.source.nodeId];
      final Node? target = nodes[edge.target.nodeId];
      if (source == null || target == null) continue;
      if (source.hidden == true || target.hidden == true) continue;
      if (visible != null) {
        final Offset mid = latticeEdgeMidpoint(
          nodes,
          edge,
          defaultOrigin: Offset.zero,
        );
        if (!visible.contains(mid)) continue;
      }
      ids.add(edge.id);
    }
    ids.sort();

    final Set<String> wanted = ids.toSet();
    _shells.removeWhere((String id, _) => !wanted.contains(id));
    for (final String id in ids) {
      _shells.putIfAbsent(
        id,
        () => _LatticeEdgeLabelShell(
          key: ValueKey<String>(id),
          id: id,
          labelBuilders: widget.labelBuilders,
          customEdgeTypes: widget.customEdgeTypes,
        ),
      );
    }
    return Stack(children: <Widget>[for (final String id in ids) _shells[id]!]);
  }
}

/// Positions one edge label from the session document.
///
/// Reads the edge and its endpoint nodes fresh on every build, so the
/// stable shell instance owned by [_LatticeEdgeLabelLayerState] never
/// goes stale. Renders nothing when the edge is gone, has neither a
/// builder nor a [Edge.label], or an endpoint is missing
/// (removal races never crash). A registered builder renders its widget;
/// otherwise the label renders as the theme's default pill.
class _LatticeEdgeLabelShell extends ConsumerWidget {
  const _LatticeEdgeLabelShell({
    super.key,
    required this.id,
    required this.labelBuilders,
    required this.customEdgeTypes,
  });

  final String id;
  final Map<String, EdgeLabelBuilder> labelBuilders;
  final Set<String> customEdgeTypes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Document doc = ref.watch(latticeDocumentProvider);
    final Edge? edge = doc.edges[id];
    if (edge == null ||
        edge.hidden == true ||
        customEdgeTypes.contains(edge.type)) {
      return const SizedBox.shrink();
    }
    final EdgeLabelBuilder? builder = labelBuilders[edge.type];
    if (builder == null && edge.label == null) {
      return const SizedBox.shrink();
    }
    final (Map<String, Offset>, Map<String, Size>) live = ref.watch(
      latticeDragProvider.select(
        (DragState drag) => (drag.livePositions, drag.liveSizes),
      ),
    );
    final Map<String, Node> nodes = latticeLiveNodes(
      doc.nodes,
      live.$1,
      live.$2,
    );
    final Node? source = nodes[edge.source.nodeId];
    final Node? target = nodes[edge.target.nodeId];
    if (source == null ||
        target == null ||
        source.hidden == true ||
        target.hidden == true) {
      return const SizedBox.shrink();
    }
    final Offset mid = latticeEdgeMidpoint(
      nodes,
      edge,
      defaultOrigin: Offset.zero,
    );
    return Positioned(
      left: mid.dx,
      top: mid.dy,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: builder != null
            ? builder(context, edge)
            : _DefaultEdgeLabel(edge: edge),
      ),
    );
  }
}

/// The default edge label pill, styled by [LatticeTheme.resolvedLabel]
/// with the edge's own [Edge.labelColor] / [labelBackground]
/// overrides applied.
class _DefaultEdgeLabel extends StatelessWidget {
  const _DefaultEdgeLabel({required this.edge});

  final Edge edge;

  @override
  Widget build(BuildContext context) {
    final LatticeTheme theme =
        LatticeThemeScope.maybeOf(context) ?? LatticeTheme.light();
    final EdgeLabelStyle style = theme.resolvedLabel;
    final Color? labelColor = edge.labelColor;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: edge.labelBackground ?? style.background,
        border: Border.all(color: style.border),
        borderRadius: BorderRadius.circular(style.borderRadius),
      ),
      child: Padding(
        padding: style.padding,
        child: Text(
          edge.label!,
          style: labelColor == null
              ? style.textStyle
              : style.textStyle.copyWith(color: labelColor),
        ),
      ),
    );
  }
}
