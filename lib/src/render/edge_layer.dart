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
import 'package:lattice/src/render/custom_edge_layer.dart';
import 'package:lattice/src/render/edge_path_cache.dart';
import 'package:lattice/src/render/edge_paths.dart';

/// Paint-version counter for the edge layer.
///
/// Starts at 0; bumped by [LatticeEdgeLayer] only when the owned
/// [EdgePathCache] actually recomputed a path (tracked via
/// `recomputeCount`), never by viewport/camera ticks.
class LatticeEdgePaintVersion extends Notifier<int> {
  @override
  int build() => 0;

  void bump() {
    state = state + 1;
  }
}

final latticeEdgePaintVersionProvider =
    NotifierProvider<LatticeEdgePaintVersion, int>(LatticeEdgePaintVersion.new);

/// Resolved stroke for one edge: the theme's [EdgeStyle] with the
/// edge's own overrides applied.
@immutable
class LatticeEdgeStroke {
  const LatticeEdgeStroke({
    required this.color,
    required this.width,
    this.dash,
  });

  /// Resolves [edge] against [style]; per-edge overrides win in both the
  /// normal and the selected state, so a styled edge keeps its look when
  /// selected.
  factory LatticeEdgeStroke.resolve(
    Edge edge, {
    required bool selected,
    required EdgeStyle style,
  }) {
    return LatticeEdgeStroke(
      color: edge.color ?? (selected ? style.selectedColor : style.color),
      width: edge.width ?? (selected ? style.selectedWidth : style.width),
      dash: edge.dash,
    );
  }

  final Color color;
  final double width;
  final List<double>? dash;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LatticeEdgeStroke &&
        other.color == color &&
        other.width == width &&
        listEquals(other.dash, dash);
  }

  @override
  int get hashCode =>
      Object.hash(color, width, dash == null ? null : Object.hashAll(dash!));
}

/// Shared stroke + marker painting for the static and animated painters.
///
/// One [Paint] is cached per distinct [LatticeEdgeStroke], so a frame
/// whose edges all resolve to the theme style configures a single paint
/// (the batched fast path); styled edges add one paint per distinct
/// stroke, never one per edge.
class _EdgePaints {
  final Map<LatticeEdgeStroke, Paint> _strokes = <LatticeEdgeStroke, Paint>{};
  final Map<(Color, double), Paint> _markerStrokes = <(Color, double), Paint>{};
  final Paint _markerFill = Paint();

  Paint paintFor(LatticeEdgeStroke stroke) {
    return _strokes.putIfAbsent(
      stroke,
      () => Paint()
        ..style = PaintingStyle.stroke
        ..color = stroke.color
        ..strokeWidth = stroke.width,
    );
  }

  /// Stroke paint for open-arrow markers in a custom [color]; cached so a
  /// tinted marker never configures more than one paint per color/width.
  Paint _markerStroke(Color color, double width) {
    return _markerStrokes.putIfAbsent(
      (color, width),
      () => Paint()
        ..style = PaintingStyle.stroke
        ..color = color
        ..strokeWidth = width,
    );
  }

  void drawMarkers(
    Canvas canvas,
    Map<String, ({Path? start, Path? end})> markers,
    Map<String, Edge> edges,
    Map<String, LatticeEdgeStroke> strokes,
  ) {
    markers.forEach((String id, ({Path? start, Path? end}) markerPaths) {
      final Edge? edge = edges[id];
      final LatticeEdgeStroke? stroke = strokes[id];
      if (edge == null || stroke == null) return;
      final Color color = edge.markerColor ?? stroke.color;
      _drawMarker(canvas, markerPaths.start, edge.markerStart, stroke, color);
      _drawMarker(canvas, markerPaths.end, edge.markerEnd, stroke, color);
    });
  }

  void _drawMarker(
    Canvas canvas,
    Path? path,
    EdgeMarker? marker,
    LatticeEdgeStroke stroke,
    Color color,
  ) {
    if (path == null || marker == null) return;
    switch (marker) {
      case EdgeMarker.arrowClosed:
        _markerFill.color = color;
        canvas.drawPath(path, _markerFill);
      case EdgeMarker.arrow:
        canvas.drawPath(
          path,
          color == stroke.color
              ? paintFor(stroke)
              : _markerStroke(color, stroke.width),
        );
    }
  }
}

/// Content checks common to the static and animated edge painters.
abstract class _LatticeEdgePainterBase extends CustomPainter {
  _LatticeEdgePainterBase({
    required this.paths,
    required this.edges,
    required this.strokes,
    required this.selectedEdges,
    required this.style,
    required this.markers,
    super.repaint,
  });

  final Map<String, Path> paths;
  final Map<String, Edge> edges;

  /// Resolved stroke per edge id (theme defaults + per-edge overrides).
  final Map<String, LatticeEdgeStroke> strokes;

  final Set<String> selectedEdges;
  final EdgeStyle style;

  /// Marker paths by edge id; only edges with a marker appear here.
  final Map<String, ({Path? start, Path? end})> markers;

  final _EdgePaints paints = _EdgePaints();

  bool sameContents(_LatticeEdgePainterBase oldDelegate) {
    if (!identical(paths, oldDelegate.paths)) {
      if (paths.length != oldDelegate.paths.length) return false;
      for (final MapEntry<String, Path> entry in paths.entries) {
        if (!identical(entry.value, oldDelegate.paths[entry.key])) {
          return false;
        }
      }
    }
    if (!identical(edges, oldDelegate.edges)) {
      if (edges.length != oldDelegate.edges.length) return false;
      for (final MapEntry<String, Edge> entry in edges.entries) {
        if (oldDelegate.edges[entry.key] != entry.value) return false;
      }
    }
    if (!identical(strokes, oldDelegate.strokes)) {
      if (strokes.length != oldDelegate.strokes.length) return false;
      for (final MapEntry<String, LatticeEdgeStroke> entry in strokes.entries) {
        if (oldDelegate.strokes[entry.key] != entry.value) return false;
      }
    }
    if (!identical(markers, oldDelegate.markers)) {
      if (markers.length != oldDelegate.markers.length) return false;
      for (final MapEntry<String, ({Path? start, Path? end})> entry
          in markers.entries) {
        final ({Path? start, Path? end})? old = oldDelegate.markers[entry.key];
        if (old == null ||
            !identical(old.start, entry.value.start) ||
            !identical(old.end, entry.value.end)) {
          return false;
        }
      }
    }
    if (selectedEdges.length != oldDelegate.selectedEdges.length ||
        !selectedEdges.containsAll(oldDelegate.selectedEdges)) {
      return false;
    }
    return style == oldDelegate.style;
  }
}

/// Paints one merged stroked path per resolved stroke, per-edge dashed
/// portions, then any marker paths.
///
/// Every dash-free edge whose stroke resolves identically shares one
/// multi-contour [batches] path, so a default document paints all of its
/// edges with a single `drawPath` call (per-frame draw-call count stays
/// ~constant instead of O(edges)). Dashed edges receive their own dotted
/// path pre-split by the layer state ([dashedPaths]), so a repaint never
/// re-runs the dash split. [paths] still carries the per-edge geometry
/// for markers and tests. [markers] holds the precomputed start/end
/// marker paths per edge id; closed markers fill, open markers stroke
/// with the edge's own paint. Paints are cached per distinct stroke.
class LatticeEdgePainter extends _LatticeEdgePainterBase {
  LatticeEdgePainter({
    required super.paths,
    required super.edges,
    required super.strokes,
    required super.selectedEdges,
    required super.style,
    required super.markers,
    required this.batches,
    required this.dashedPaths,
  });

  /// One merged path per resolved stroke for all dash-free edges.
  final Map<LatticeEdgeStroke, Path> batches;

  /// Pre-split dashed geometry per dashed edge id (derived from [paths];
  /// excluded from `sameContents`).
  final Map<String, Path> dashedPaths;

  @override
  void paint(Canvas canvas, Size size) {
    for (final MapEntry<LatticeEdgeStroke, Path> entry in batches.entries) {
      canvas.drawPath(entry.value, paints.paintFor(entry.key));
    }
    for (final MapEntry<String, Path> entry in dashedPaths.entries) {
      final LatticeEdgeStroke? stroke = strokes[entry.key];
      if (stroke == null || stroke.dash == null) continue;
      canvas.drawPath(entry.value, paints.paintFor(stroke));
    }
    paints.drawMarkers(canvas, markers, edges, strokes);
  }

  @override
  bool shouldRepaint(covariant LatticeEdgePainter oldDelegate) {
    return !sameContents(oldDelegate);
  }
}

/// Paints animated edges as flowing dashes.
///
/// Constructed with `repaint: animation`, so the ticker agent repaints
/// this delegate without any widget rebuild. The dash phase advances one
/// 10px period per controller cycle (500ms); the
/// markers paint solid exactly like the static painter.
class LatticeAnimatedEdgePainter extends _LatticeEdgePainterBase {
  LatticeAnimatedEdgePainter({
    required super.paths,
    required super.edges,
    required super.strokes,
    required super.selectedEdges,
    required super.style,
    required super.markers,
    required Animation<double> animation,
  }) : _animation = animation,
       super(repaint: animation);

  final Animation<double> _animation;

  /// Dash period in flow px; the controller value maps 0→1 across it.
  static const double dashPeriod = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    final double phase = _animation.value * dashPeriod;
    for (final MapEntry<String, Path> entry in paths.entries) {
      final LatticeEdgeStroke? stroke = strokes[entry.key];
      if (stroke == null) continue;
      // The flow animation owns the dash cadence; per-edge dash patterns
      // apply to static edges only.
      canvas.drawPath(
        latticeDashedPath(entry.value, phase: phase),
        paints.paintFor(stroke),
      );
    }
    paints.drawMarkers(canvas, markers, edges, strokes);
  }

  @override
  bool shouldRepaint(covariant LatticeAnimatedEdgePainter oldDelegate) {
    return !sameContents(oldDelegate);
  }
}

/// Concatenates cached per-edge paths into one multi-contour path.
/// Never mutates the cache-owned inputs: a fresh [Path] receives them.
Path _mergePaths(List<Path> paths) {
  final Path merged = Path();
  for (final Path path in paths) {
    merged.addPath(path, Offset.zero);
  }
  return merged;
}

/// Two-painter edge layer, mounted under the node layer.
///
/// The effective [EdgeStyle] is the explicit [style] when given,
/// else the nearest [LatticeThemeScope]'s edge style, else the light
/// default.
///
/// Owns an [EdgePathCache] in the [_LatticeEdgeLayerBody] state so the
/// cache survives rebuilds. On each build the state syncs the cache to
/// the current document and bumps [latticeEdgePaintVersionProvider]
/// only when `recomputeCount` changed since the last build. The painters
/// receive only edges whose cached bounds intersect the visible flow
/// rect (camera matrix + pane size via `MatrixUtils.inverseTransformRect`,
/// same as the cull) and whose endpoints exist; `hidden == true` edges
/// are skipped.
///
/// Visible edges are partitioned by [Edge.animated]: static edges
/// paint in [LatticeEdgePainter], animated ones in
/// [LatticeAnimatedEdgePainter] whose repaint is driven by an owned
/// [AnimationController], so the ticker never rebuilds widgets.
///
/// Edges whose `type` has a registered builder in [edgeBuilders] skip
/// both painters and mount the builder's widget instead
/// ([LatticeCustomEdgeLayer]), using the same cache and cull pass.
class LatticeEdgeLayer extends ConsumerWidget {
  const LatticeEdgeLayer({
    super.key,
    this.style,
    this.edgeBuilders = const <String, EdgeBuilder>{},
  });

  final EdgeStyle? style;

  /// Per-type custom edge builders; built types skip the painters.
  final Map<String, EdgeBuilder> edgeBuilders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LatticeTheme theme =
        LatticeThemeScope.maybeOf(context) ?? LatticeTheme.light();
    return _LatticeEdgeLayerBody(
      style: style ?? theme.resolvedEdge,
      edgeBuilders: edgeBuilders,
    );
  }
}

class _LatticeEdgeLayerBody extends ConsumerStatefulWidget {
  const _LatticeEdgeLayerBody({
    required this.style,
    required this.edgeBuilders,
  });

  final EdgeStyle style;
  final Map<String, EdgeBuilder> edgeBuilders;

  @override
  ConsumerState<_LatticeEdgeLayerBody> createState() =>
      _LatticeEdgeLayerBodyState();
}

class _LatticeEdgeLayerBodyState extends ConsumerState<_LatticeEdgeLayerBody>
    with SingleTickerProviderStateMixin {
  final EdgePathCache _cache = EdgePathCache();

  /// Drives the animated-edge dash phase; one 10px period per cycle.
  late final AnimationController _dash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  bool _dashRunning = false;
  int _lastCount = 0;

  /// Pre-split dashed geometry keyed by edge id: reused across repaints
  /// and equal rebuilds while the cached source path stays identical and
  /// the dash pattern stays equal. Visible-set bounded (pruned each
  /// build), so scrolling an edge out and back in costs one re-split.
  final Map<String, ({Path source, List<double> dash, Path dashed})>
  _dashCache = <String, ({Path source, List<double> dash, Path dashed})>{};

  @override
  void dispose() {
    _dash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Document doc = ref.watch(latticeDocumentProvider);
    final Set<String> selectedEdges = ref.watch(
      latticeSelectionProvider.select((selection) => selection.edges),
    );
    final Size? paneSize = ref.watch(latticePaneSizeProvider);
    ref.watch(latticeEdgePaintVersionProvider);
    ref.watch(latticeViewportRevisionProvider);
    final (Map<String, Offset>, Map<String, Size>, String?) live = ref.watch(
      latticeDragProvider.select(
        (DragState drag) =>
            (drag.livePositions, drag.liveSizes, drag.reconnectEdgeId),
      ),
    );
    final Matrix4 matrix = ref.read(latticeCameraProvider);
    final Map<String, Node> nodes = latticeLiveNodes(
      doc.nodes,
      live.$1,
      live.$2,
    );

    _cache.syncTo(doc, defaultOrigin: Offset.zero, nodes: nodes);
    if (_cache.recomputeCount != _lastCount) {
      _lastCount = _cache.recomputeCount;
      // Riverpod forbids mutating a provider during build; defer the
      // version bump post-frame (same pattern as the canvas pane-size
      // publish). Still exactly one bump per recompute batch: [_lastCount]
      // is updated synchronously, so repeat builds before the callback
      // runs schedule nothing further.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(latticeEdgePaintVersionProvider.notifier).bump();
      });
    }

    Rect? visible;
    if (paneSize != null) {
      final Rect screenRect = Offset.zero & paneSize;
      visible = MatrixUtils.inverseTransformRect(matrix, screenRect);
    }

    final Map<String, Path> staticPaths = <String, Path>{};
    final Map<String, Path> staticDashed = <String, Path>{};
    final Map<LatticeEdgeStroke, List<Path>> staticBuckets =
        <LatticeEdgeStroke, List<Path>>{};
    final Map<String, Path> animatedPaths = <String, Path>{};
    final Map<String, Edge> staticEdges = <String, Edge>{};
    final Map<String, Edge> animatedEdges = <String, Edge>{};
    final Map<String, LatticeEdgeStroke> staticStrokes =
        <String, LatticeEdgeStroke>{};
    final Map<String, LatticeEdgeStroke> animatedStrokes =
        <String, LatticeEdgeStroke>{};
    final Map<String, ({Path? start, Path? end})> staticMarkers =
        <String, ({Path? start, Path? end})>{};
    final Map<String, ({Path? start, Path? end})> animatedMarkers =
        <String, ({Path? start, Path? end})>{};
    final List<({Edge edge, EdgeGeometry geometry})> customEdges =
        <({Edge edge, EdgeGeometry geometry})>[];
    for (final Edge edge in doc.edges.values) {
      if (edge.hidden == true) continue;
      if (live.$3 == edge.id) continue;
      final Node? source = nodes[edge.source.nodeId];
      final Node? target = nodes[edge.target.nodeId];
      if (source == null || target == null) continue;
      if (source.hidden == true || target.hidden == true) continue;
      final Path? path = _cache.pathFor(edge.id);
      final Rect? bounds = _cache.boundsFor(edge.id);
      if (path == null || bounds == null) continue;
      if (visible != null && !bounds.overlaps(visible)) continue;
      if (widget.edgeBuilders.containsKey(edge.type)) {
        final LatticeEdgeEndpointGeometry sourceGeometry =
            latticeEdgeEndpointGeometry(
              nodes,
              source,
              edge.source.handleId,
              isSource: true,
              defaultOrigin: Offset.zero,
            );
        final LatticeEdgeEndpointGeometry targetGeometry =
            latticeEdgeEndpointGeometry(
              nodes,
              target,
              edge.target.handleId,
              isSource: false,
              defaultOrigin: Offset.zero,
            );
        customEdges.add((
          edge: edge,
          geometry: EdgeGeometry(
            sourceAnchor: sourceGeometry.anchor - bounds.topLeft,
            targetAnchor: targetGeometry.anchor - bounds.topLeft,
            sourceNormal: sourceGeometry.normal,
            targetNormal: targetGeometry.normal,
            bounds: bounds,
            path: path.shift(-bounds.topLeft),
          ),
        ));
        continue;
      }
      final bool animated = edge.animated;
      final LatticeEdgeStroke stroke = LatticeEdgeStroke.resolve(
        edge,
        selected: selectedEdges.contains(edge.id),
        style: widget.style,
      );
      (animated ? animatedPaths : staticPaths)[edge.id] = path;
      (animated ? animatedEdges : staticEdges)[edge.id] = edge;
      (animated ? animatedStrokes : staticStrokes)[edge.id] = stroke;
      if (!animated && stroke.dash == null) {
        (staticBuckets[stroke] ??= <Path>[]).add(path);
      } else if (!animated) {
        final List<double> dash = stroke.dash!;
        final ({Path source, List<double> dash, Path dashed})? cached =
            _dashCache[edge.id];
        if (cached != null &&
            identical(cached.source, path) &&
            listEquals(cached.dash, dash)) {
          staticDashed[edge.id] = cached.dashed;
        } else {
          final Path dashed = latticePatternDashedPath(path, dash);
          _dashCache[edge.id] = (source: path, dash: dash, dashed: dashed);
          staticDashed[edge.id] = dashed;
        }
      }
      if (edge.markerStart != null || edge.markerEnd != null) {
        final ({Path? start, Path? end}) markerPaths = latticeEdgeMarkerPaths(
          path: path,
          start: edge.markerStart,
          end: edge.markerEnd,
          size: stroke.width * 10,
        );
        (animated ? animatedMarkers : staticMarkers)[edge.id] = markerPaths;
      }
    }

    _dashCache.removeWhere((String id, _) => !staticDashed.containsKey(id));

    final Map<LatticeEdgeStroke, Path> staticBatches =
        <LatticeEdgeStroke, Path>{
          for (final MapEntry<LatticeEdgeStroke, List<Path>> bucket
              in staticBuckets.entries)
            bucket.key: bucket.value.length == 1
                ? bucket.value.single
                : _mergePaths(bucket.value),
        };

    if (animatedPaths.isNotEmpty != _dashRunning) {
      _dashRunning = animatedPaths.isNotEmpty;
      // Tickers cannot start or stop during build; sync post-frame. The
      // callback reads [_dashRunning], so an intermediate toggle collapses
      // into one controller action.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_dashRunning) {
          _dash.repeat();
        } else {
          _dash.stop();
        }
      });
    }

    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: <Widget>[
          CustomPaint(
            key: const ValueKey<String>('edgeLayerStatic'),
            painter: LatticeEdgePainter(
              paths: staticPaths,
              edges: staticEdges,
              strokes: staticStrokes,
              selectedEdges: selectedEdges,
              style: widget.style,
              markers: staticMarkers,
              batches: staticBatches,
              dashedPaths: staticDashed,
            ),
          ),
          CustomPaint(
            key: const ValueKey<String>('edgeLayerAnimated'),
            painter: LatticeAnimatedEdgePainter(
              paths: animatedPaths,
              edges: animatedEdges,
              strokes: animatedStrokes,
              selectedEdges: selectedEdges,
              style: widget.style,
              markers: animatedMarkers,
              animation: _dash,
            ),
          ),
          LatticeCustomEdgeLayer(
            customEdges: customEdges,
            builders: widget.edgeBuilders,
          ),
        ],
      ),
    );
  }
}
