import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/lattice_camera.dart';
import 'package:lattice/src/canvas/lattice_cull.dart';
import 'package:lattice/src/canvas/lattice_options.dart';
import 'package:lattice/src/canvas/lattice_scope.dart';
import 'package:lattice/src/canvas/lattice_theme.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_viewport_value.dart';
import 'package:lattice/src/document/session_providers.dart';

/// Builds a custom minimap node visual replacing the default rect fill.
///
/// The widget receives tight constraints of the node's scaled minimap
/// rect ([Rect]), so it can size itself proportionally to the node.
typedef MinimapNodeBuilder = Widget Function(BuildContext context, Node node);

/// Canvas minimap: paints every document node rect plus the current
/// viewport rect into a [size] square. Mounts ZERO node widgets (pure
/// `CustomPaint`, single-paint discipline: one `drawRect` per node).
///
/// Content bounds are the union of the document absolute rects (per-node
/// `origin` overrides honored, top-left otherwise). Bounds fit the square
/// with a uniform scale and centering.
///
/// Node fills default to [MinimapStyle.node]; [nodeColor] overrides
/// the fill per node and [nodeStrokeColor] adds a 2px outline per node
/// (null paints none). Both callbacks receive the document node, so hosts
/// can tint minimap nodes by type.
/// [nodeBuilder] goes further and replaces the painted rects with widgets
/// (one per visible node, positioned at its scaled rect).
///
/// Everything outside the viewport rect dims with
/// [MinimapStyle.mask] (override per instance with [maskColor]),
/// to the mask color.
///
/// Dragging inside the minimap pans the camera so the pressed content
/// point lands at the pane center ([pannable]); the wheel zooms about the
/// content point under the pointer ([zoomable], [zoomStep]); a tap fires
/// [onNodeTap] for the node under the pointer when the callback is set,
/// and otherwise centers on the content point. All writes go to the
/// camera matrix only — never the document, so zero document
/// notifications. Input is ignored while the session is locked or
/// non-interactive. [onViewportChange] fires on drag end with the
/// current viewport value (null-safe: ignored when null).
class Minimap extends ConsumerWidget {
  /// Creates a minimap; the square defaults to 180px, pan and zoom are on.
  const Minimap({
    super.key,
    this.size = 180,
    this.nodeColor,
    this.nodeStrokeColor,
    this.nodeBuilder,
    this.maskColor,
    this.pannable = true,
    this.zoomable = true,
    this.zoomStep = 1.2,
    this.onNodeTap,
    this.onViewportChange,
  }) : assert(zoomStep > 1, 'zoomStep must be greater than 1');

  /// Edge length of the square minimap in logical px.
  final double size;

  /// Per-node minimap fill; null falls back to [MinimapStyle.node].
  final Color Function(Node node)? nodeColor;

  /// Per-node minimap outline; null paints no outline.
  final Color Function(Node node)? nodeStrokeColor;

  /// Per-node custom visual replacing the painted rect fill.
  final MinimapNodeBuilder? nodeBuilder;

  /// Mask fill override for the area outside the viewport; null inherits
  /// [MinimapStyle.mask].
  final Color? maskColor;

  /// Whether drags pan the main camera.
  final bool pannable;

  /// Whether the wheel zooms the main camera.
  final bool zoomable;

  /// Multiplicative zoom change per wheel notch; must be > 1.
  final double zoomStep;

  /// Called on tap when a node sits under the pointer.
  final ValueChanged<Node>? onNodeTap;

  /// Called on drag end with the resulting viewport, if set.
  final ValueChanged<ViewportValue>? onViewportChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LatticeTheme theme =
        LatticeThemeScope.maybeOf(context) ?? LatticeTheme.light();
    final MinimapStyle style = theme.resolvedMinimap;

    return SizedBox(
      width: size,
      height: size,
      child: Listener(
        onPointerSignal: zoomable
            ? (PointerSignalEvent event) =>
                  _handlePointerSignal(context, ref, event)
            : null,
        child: GestureDetector(
          onTapUp: (TapUpDetails details) =>
              _handleTap(context, ref, details.localPosition),
          onPanStart: pannable
              ? (DragStartDetails details) =>
                    _centerOn(context, ref, details.localPosition)
              : null,
          onPanUpdate: pannable
              ? (DragUpdateDetails details) =>
                    _centerOn(context, ref, details.localPosition)
              : null,
          onPanEnd: pannable ? (_) => _fireViewportChanged(context, ref) : null,
          // The viewport rect can be larger than the content bounds (a
          // pane zoomed out past the graph); clip so it never paints
          // outside the minimap square.
          child: ClipRect(
            // Split rebuild scopes: node geometry (O(nodes)) rebuilds only
            // when the document changes; camera ticks rebuild only the
            // inner scope below, which reuses the identical node painter
            // instance and so never repaints the node rects.
            child: Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? _) {
                final Map<String, Node> nodes = ref.watch(latticeNodesProvider);
                final _MinimapMapping mapping = _MinimapMapping.fit(
                  _contentBounds(nodes),
                  size,
                );
                final MinimapNodeBuilder? builder = nodeBuilder;
                final List<Widget> nodeWidgets = <Widget>[];
                if (builder != null) {
                  for (final Node node in nodes.values) {
                    if (node.hidden == true) continue;
                    final Rect mini = mapping.flowToMini(
                      latticeAbsoluteRect(
                        nodes,
                        node.id,
                        defaultOrigin: Offset.zero,
                      ),
                    );
                    nodeWidgets.add(
                      Positioned(
                        key: ValueKey<String>('minimapNode-${node.id}'),
                        left: mini.left,
                        top: mini.top,
                        width: mini.width,
                        height: mini.height,
                        child: builder(context, node),
                      ),
                    );
                  }
                }
                final _MinimapNodePainter nodePainter = _MinimapNodePainter(
                  nodes: builder != null
                      ? const <_MiniNode>[]
                      : <_MiniNode>[
                          for (final Node node in nodes.values)
                            if (node.hidden != true)
                              _MiniNode(
                                mapping.flowToMini(
                                  latticeAbsoluteRect(
                                    nodes,
                                    node.id,
                                    defaultOrigin: Offset.zero,
                                  ),
                                ),
                                nodeColor?.call(node) ?? style.node,
                                nodeStrokeColor?.call(node),
                              ),
                        ],
                  background: style.background,
                );
                return Consumer(
                  builder: (BuildContext context, WidgetRef ref, Widget? _) {
                    final Matrix4 matrix = ref.watch(latticeCameraProvider);
                    final Size? paneSize = ref.watch(latticePaneSizeProvider);
                    Rect? viewportRect;
                    if (paneSize != null) {
                      final Rect flowRect = MatrixUtils.inverseTransformRect(
                        matrix,
                        Offset.zero & paneSize,
                      );
                      if (flowRect.isFinite) {
                        viewportRect = mapping.flowToMini(flowRect);
                      }
                    }
                    return Stack(
                      children: <Widget>[
                        CustomPaint(
                          key: const ValueKey<String>('minimapNodes'),
                          size: Size.square(size),
                          painter: nodePainter,
                        ),
                        ...nodeWidgets,
                        CustomPaint(
                          key: const ValueKey<String>('minimapViewport'),
                          size: Size.square(size),
                          painter: _MinimapViewportPainter(
                            rect: viewportRect,
                            color: style.viewport,
                            strokeWidth: style.viewportWidth,
                            maskColor: maskColor ?? style.mask,
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Maps [local] back to flow space and centers the pane on it. Bounds
  /// are read fresh from the document so the mapping can't go stale
  /// between builds (nodes may change mid-drag).
  void _centerOn(BuildContext context, WidgetRef ref, Offset local) {
    if (!LatticeScope.of(context).gesturesEnabled) return;
    final Size? pane = ref.read(latticePaneSizeProvider);
    if (pane == null) return;
    final Map<String, Node> nodes = ref.read(latticeNodesProvider);
    final _MinimapMapping mapping = _MinimapMapping.fit(
      _contentBounds(nodes),
      size,
    );
    final LatticeCameraController camera = ref.read(
      latticeCameraProvider.notifier,
    );
    final ViewportValue viewport = camera.viewport;
    final Offset flow = mapping.miniToFlow(local);
    final Offset center = Offset(pane.width / 2, pane.height / 2);
    camera.setViewport(
      viewport.copyWith(offset: center - flow * viewport.zoom),
    );
  }

  /// Wheel zoom about the flow point under the pointer, clamped to the
  /// session zoom limits.
  void _handlePointerSignal(
    BuildContext context,
    WidgetRef ref,
    PointerSignalEvent event,
  ) {
    if (event is! PointerScrollEvent) return;
    if (!LatticeScope.of(context).gesturesEnabled) return;
    if (ref.read(latticePaneSizeProvider) == null) return;
    final Map<String, Node> nodes = ref.read(latticeNodesProvider);
    final _MinimapMapping mapping = _MinimapMapping.fit(
      _contentBounds(nodes),
      size,
    );
    final LatticeCameraController camera = ref.read(
      latticeCameraProvider.notifier,
    );
    final ViewportValue viewport = camera.viewport;
    final LatticeOptions options = LatticeScope.of(context).options;
    final double factor = event.scrollDelta.dy < 0 ? zoomStep : 1 / zoomStep;
    final double target = (viewport.zoom * factor).clamp(
      options.minZoom,
      options.maxZoom,
    );
    if (target == viewport.zoom) return;
    final Offset flow = mapping.miniToFlow(event.localPosition);
    final Offset focal = viewport.offset + flow * viewport.zoom;
    camera.zoomBy(target / viewport.zoom, focal: focal);
  }

  /// Taps fire [onNodeTap] when a node is under the pointer and a
  /// callback is set; otherwise (and on empty space) they center the
  /// camera when panning is enabled.
  void _handleTap(BuildContext context, WidgetRef ref, Offset local) {
    if (!LatticeScope.of(context).gesturesEnabled) return;
    final Map<String, Node> nodes = ref.read(latticeNodesProvider);
    final _MinimapMapping mapping = _MinimapMapping.fit(
      _contentBounds(nodes),
      size,
    );
    final Offset flow = mapping.miniToFlow(local);
    Node? hit;
    for (final Node node in nodes.values) {
      if (node.hidden == true) continue;
      if (latticeAbsoluteRect(
        nodes,
        node.id,
        defaultOrigin: Offset.zero,
      ).contains(flow)) {
        hit = node;
      }
    }
    final ValueChanged<Node>? onTap = onNodeTap;
    if (hit != null && onTap != null) {
      onTap(hit);
      return;
    }
    if (pannable) _centerOn(context, ref, local);
  }

  void _fireViewportChanged(BuildContext context, WidgetRef ref) {
    if (!LatticeScope.of(context).gesturesEnabled) return;
    onViewportChange?.call(ref.read(latticeCameraProvider.notifier).viewport);
  }
}

/// Union of the document absolute rects (default origin [Offset.zero];
/// see [Minimap] docs). Falls back to a 1x1 rect at the origin
/// when the document has no nodes, so the fit scale stays finite.
Rect _contentBounds(Map<String, Node> nodes) {
  Rect? bounds;
  for (final Node node in nodes.values) {
    if (node.hidden == true) continue;
    final Rect rect = latticeAbsoluteRect(
      nodes,
      node.id,
      defaultOrigin: Offset.zero,
    );
    bounds = bounds == null ? rect : bounds.expandToInclude(rect);
  }
  return bounds ?? const Rect.fromLTWH(0, 0, 1, 1);
}

/// Uniform-fit mapping between flow space and the minimap square.
class _MinimapMapping {
  const _MinimapMapping._(this._scale, this._offset);

  factory _MinimapMapping.fit(Rect bounds, double size) {
    final double w = bounds.width == 0 ? 1 : bounds.width;
    final double h = bounds.height == 0 ? 1 : bounds.height;
    final double scale = size / (w > h ? w : h);
    return _MinimapMapping._(
      scale,
      Offset(
        (size - w * scale) / 2 - bounds.left * scale,
        (size - h * scale) / 2 - bounds.top * scale,
      ),
    );
  }

  final double _scale;
  final Offset _offset;

  Rect flowToMini(Rect rect) {
    return Rect.fromLTWH(
      _offset.dx + rect.left * _scale,
      _offset.dy + rect.top * _scale,
      rect.width * _scale,
      rect.height * _scale,
    );
  }

  Offset miniToFlow(Offset local) {
    return Offset(
      (local.dx - _offset.dx) / _scale,
      (local.dy - _offset.dy) / _scale,
    );
  }
}

/// Resolved fill + optional outline for one node rect.
class _MiniNode {
  const _MiniNode(this.rect, this.fill, this.stroke);

  final Rect rect;
  final Color fill;
  final Color? stroke;

  @override
  bool operator ==(Object other) {
    return other is _MiniNode &&
        other.rect == rect &&
        other.fill == fill &&
        other.stroke == stroke;
  }

  @override
  int get hashCode => Object.hash(rect, fill, stroke);
}

/// Paints the minimap surface fill, then each node fill + optional outline.
class _MinimapNodePainter extends CustomPainter {
  _MinimapNodePainter({required this.nodes, required this.background});

  final List<_MiniNode> nodes;
  final Color background;

  static const double _strokeWidth = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    for (final _MiniNode node in nodes) {
      canvas.drawRect(node.rect, Paint()..color = node.fill);
      final Color? stroke = node.stroke;
      if (stroke != null) {
        canvas.drawRect(
          node.rect,
          Paint()
            ..color = stroke
            ..style = PaintingStyle.stroke
            ..strokeWidth = _strokeWidth,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MinimapNodePainter oldDelegate) {
    if (background != oldDelegate.background) return true;
    if (nodes.length != oldDelegate.nodes.length) return true;
    for (var i = 0; i < nodes.length; i++) {
      if (nodes[i] != oldDelegate.nodes[i]) return true;
    }
    return false;
  }
}

/// Paints the mask outside the viewport rect, then the rect outline.
class _MinimapViewportPainter extends CustomPainter {
  _MinimapViewportPainter({
    required this.rect,
    required this.color,
    required this.strokeWidth,
    required this.maskColor,
  });

  final Rect? rect;
  final Color color;
  final double strokeWidth;
  final Color maskColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect? target = rect;
    if (target == null) return;
    if (maskColor.a > 0) {
      // Four clamped bands around the viewport rect: no Path allocation
      // on the camera-tick path (this painter runs on every tick).
      final Paint maskPaint = Paint()..color = maskColor;
      final Rect full = Offset.zero & size;
      final Rect view = target.intersect(full);
      if (view.isEmpty) {
        canvas.drawRect(full, maskPaint);
      } else {
        canvas.drawRect(
          Rect.fromLTRB(full.left, full.top, full.right, view.top),
          maskPaint,
        );
        canvas.drawRect(
          Rect.fromLTRB(full.left, view.bottom, full.right, full.bottom),
          maskPaint,
        );
        canvas.drawRect(
          Rect.fromLTRB(full.left, view.top, view.left, view.bottom),
          maskPaint,
        );
        canvas.drawRect(
          Rect.fromLTRB(view.right, view.top, full.right, view.bottom),
          maskPaint,
        );
      }
    }
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawRect(target, paint);
  }

  @override
  bool shouldRepaint(covariant _MinimapViewportPainter oldDelegate) {
    return rect != oldDelegate.rect ||
        color != oldDelegate.color ||
        strokeWidth != oldDelegate.strokeWidth ||
        maskColor != oldDelegate.maskColor;
  }
}
