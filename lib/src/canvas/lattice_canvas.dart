import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/gesture_router.dart';
import 'package:lattice/src/canvas/lattice_callbacks.dart';
import 'package:lattice/src/canvas/lattice_camera.dart';
import 'package:lattice/src/canvas/lattice_controller.dart';
import 'package:lattice/src/canvas/lattice_cull.dart';
import 'package:lattice/src/canvas/lattice_options.dart';
import 'package:lattice/src/canvas/lattice_scope.dart';
import 'package:lattice/src/canvas/lattice_theme.dart';
import 'package:lattice/src/render/canvas_background.dart';
import 'package:lattice/src/render/custom_edge_layer.dart';
import 'package:lattice/src/render/edge_label_layer.dart';
import 'package:lattice/src/render/edge_layer.dart';
import 'package:lattice/src/render/handle_widget.dart';
import 'package:lattice/src/render/interaction_overlay.dart';
import 'package:lattice/src/render/node_layer.dart';

/// Mounts a [LatticeController] session as a widget.
///
/// Attaches to [controller] in `initState` and detaches in `dispose`.
/// Mounting a second canvas while [controller] is already attached throws
/// a [StateError] (one container, one canvas).
///
/// [theme] (default [LatticeTheme.light]) is provided to the subtree via
/// [LatticeThemeScope]; [callbacks] are attached to the controller and
/// observed from the controller verbs.
class LatticeCanvas extends StatefulWidget {
  /// Creates a canvas hosting [controller]; builders and overlays are
  /// optional.
  const LatticeCanvas({
    super.key,
    required this.controller,
    this.theme,
    this.callbacks,
    this.overlays = const [],
    this.nodeBuilders = const {},
    this.labelBuilders = const {},
    this.edgeBuilders = const {},
    this.handleBuilder,
    this.connectionLineBuilder,
  });

  /// Session the canvas renders and mutates; it must not already be attached.
  final LatticeController controller;

  /// Paint theme for every layer; null means [LatticeTheme.light].
  final LatticeTheme? theme;

  /// Optional session observation hooks, attached in `initState`.
  /// Null leaves any callbacks pre-attached on the controller untouched.
  final LatticeCallbacks? callbacks;

  /// Widgets stacked above the lattice pane.
  final List<Widget> overlays;

  /// Per-type node body builders for the node layer. Unknown types fall
  /// back to a default bordered box.
  final Map<String, NodeBuilder> nodeBuilders;

  /// Per-type edge label builders for the edge label layer. Edges whose
  /// type has no builder render no label.
  final Map<String, EdgeLabelBuilder> labelBuilders;

  /// Per-type custom edge builders. An edge whose type has a builder
  /// skips the painter and the default label layer entirely; the builder
  /// widget is mounted at the edge path bounds with resolved geometry.
  final Map<String, EdgeBuilder> edgeBuilders;

  /// Optional per-handle visual builder replacing the default dot.
  /// Hit areas and connect behavior stay geometric.
  final HandleBuilder? handleBuilder;

  /// Optional builder replacing the painted in-progress connection line
  /// with a widget. The widget mounts inside the camera transform and
  /// receives the flow-space [ConnectionLine]; the marquee preview
  /// stays painted.
  final ConnectionLineBuilder? connectionLineBuilder;

  @override
  State<LatticeCanvas> createState() => _LatticeCanvasState();
}

class _LatticeCanvasState extends State<LatticeCanvas> {
  Size? _publishedSize;
  bool _onInitFired = false;
  bool _initialFitResolved = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller.isAttached) {
      throw StateError(
        'LatticeCanvas: a second canvas was mounted on the same '
        'LatticeController. One controller owns one canvas; create a '
        'separate LatticeController per canvas.',
      );
    }
    widget.controller.attach();
    if (widget.callbacks != null) {
      widget.controller.attachCallbacks(widget.callbacks);
    }
    widget.controller.container
        .read(latticeCameraProvider.notifier)
        .setViewport(widget.controller.document.viewport);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The LayoutBuilder has already recorded its size by the time the
      // first post-frame flush runs; publish it here so the forced cull
      // refresh and the optional initial fit see it without waiting for
      // the build-scheduled publish.
      _publishRecordedSize();
      widget.controller.container
          .read(latticeCullProvider.notifier)
          .refresh(force: true);
      _applyInitialFit();
      _fireOnInit();
    });
  }

  @override
  void didUpdateWidget(covariant LatticeCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.detach();
      widget.controller.attach();
      widget.controller.container
          .read(latticeCameraProvider.notifier)
          .setViewport(widget.controller.document.viewport);
      _publishedSize = null;
      _onInitFired = false;
      _initialFitResolved = false;
    }
    if (widget.callbacks != null &&
        (!identical(oldWidget.callbacks, widget.callbacks) ||
            !identical(oldWidget.controller, widget.controller))) {
      widget.controller.attachCallbacks(widget.callbacks);
    }
  }

  @override
  void dispose() {
    widget.controller.detach();
    super.dispose();
  }

  /// Publishes the last size recorded by [build]'s [LayoutBuilder] (if
  /// any) to [latticePaneSizeProvider]. Idempotent: the publish scheduled
  /// from `build` writes the same value, which the notifier dedupes.
  void _publishRecordedSize() {
    final Size? size = _publishedSize;
    if (size == null) return;
    widget.controller.container
        .read(latticePaneSizeProvider.notifier)
        .set(size);
  }

  /// Fires `options.fitViewOnInit` once, as soon as a pane size exists.
  /// Deferred to the pane-size publish path when the first post-frame
  /// flush cannot see a size yet.
  void _applyInitialFit() {
    if (_initialFitResolved) return;
    final LatticeOptions options = widget.controller.options;
    if (!options.fitViewOnInit || options.defaultViewport != null) {
      _initialFitResolved = true;
      return;
    }
    if (widget.controller.container.read(latticePaneSizeProvider) == null) {
      return;
    }
    _initialFitResolved = true;
    widget.controller.fitView();
  }

  /// Fires `callbacks.onInit` exactly once, post-frame.
  void _fireOnInit() {
    if (_onInitFired) return;
    _onInitFired = true;
    widget.controller.callbacks?.onInit?.call(widget.controller);
  }

  @override
  Widget build(BuildContext context) {
    return UncontrolledProviderScope(
      container: widget.controller.container,
      child: LatticeThemeScope(
        theme: widget.theme ?? LatticeTheme.light(),
        child: LatticeScope(
          controller: widget.controller,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final Size size = Size(
                constraints.maxWidth,
                constraints.maxHeight,
              );
              if (size != _publishedSize &&
                  size.width.isFinite &&
                  size.height.isFinite) {
                _publishedSize = size;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  widget.controller.container
                      .read(latticePaneSizeProvider.notifier)
                      .set(size);
                  // Covers the deferred initial fit when the first
                  // post-frame flush had no size to fit against.
                  _applyInitialFit();
                  _fireOnInit();
                });
              }
              // Backgrounds sit below the camera-transformed content; all
              // other overlays sit above the router so their taps never
              // reach the canvas gesture surface.
              final List<Widget> backgrounds = <Widget>[];
              final List<Widget> foreground = <Widget>[];
              for (final Widget overlay in widget.overlays) {
                (overlay is Background ? backgrounds : foreground).add(overlay);
              }
              final Widget content = Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  const SizedBox.expand(),
                  LatticeEdgeLayer(edgeBuilders: widget.edgeBuilders),
                  LatticeEdgeLabelLayer(
                    labelBuilders: widget.labelBuilders,
                    customEdgeTypes: widget.edgeBuilders.keys.toSet(),
                  ),
                  LatticeNodeLayer(
                    nodeBuilders: widget.nodeBuilders,
                    handleBuilder: widget.handleBuilder,
                  ),
                  LatticeInteractionOverlay(
                    connectionLineBuilder: widget.connectionLineBuilder,
                  ),
                ],
              );
              return ClipRect(
                child: Stack(
                  key: const ValueKey<String>('latticePane'),
                  children: <Widget>[
                    const SizedBox.expand(),
                    ...backgrounds,
                    Positioned.fill(
                      child: LatticeGestureRouter(
                        child: Consumer(
                          builder:
                              (
                                BuildContext context,
                                WidgetRef ref,
                                Widget? child,
                              ) {
                                final Matrix4 matrix = ref.watch(
                                  latticeCameraProvider,
                                );
                                return Transform(
                                  transform: matrix,
                                  alignment: Alignment.topLeft,
                                  child: child,
                                );
                              },
                          // Own paint layer: a camera tick rewrites the
                          // transform layer's matrix instead of re-recording
                          // the whole scene (node shells, edges, labels)
                          // every tick.
                          child: RepaintBoundary(child: content),
                        ),
                      ),
                    ),
                    ...foreground,
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
