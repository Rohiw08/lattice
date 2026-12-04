import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/lattice_camera.dart';
import 'package:lattice/src/canvas/lattice_controller.dart';
import 'package:lattice/src/canvas/lattice_drag_handles.dart';
import 'package:lattice/src/canvas/lattice_input_blockers.dart';
import 'package:lattice/src/canvas/lattice_options.dart';
import 'package:lattice/src/canvas/lattice_scope.dart';
import 'package:lattice/src/canvas/lattice_tap_details.dart';
import 'package:lattice/src/canvas/lattice_theme.dart';
import 'package:lattice/src/document/lattice_edge.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/lattice_viewport_value.dart';
import 'package:lattice/src/document/session_providers.dart';
import 'package:lattice/src/render/node_resizer.dart';

/// Screen-space input router for the lattice pane.
///
/// Lives OUTSIDE the camera transform (mounted above the transformed pane
/// in the canvas stack), so all pointer positions are screen-space and the
/// controller converts to flow coordinates. Wraps the pane with a
/// [Listener] (`HitTestBehavior.translucent`):
///
/// * down on a node records a drag candidate; past a 3px move threshold
///   [LatticeController.beginNodeDrag] starts, otherwise up resolves to
///   [LatticeController.tapAt];
/// * Shift+tap toggles the hit node or edge in the current selection;
///   Shift+tap on empty space keeps the selection;
/// * a second primary tap within 300ms and 20px of the previous tap on
///   the same element fires `callbacks.onDoubleTap` with the hit element
///   and positions, after the second tap's selection update;
/// * a secondary press released within 3px fires
///   `callbacks.onContextMenu` with the hit element and positions; a
///   secondary drag pans the camera and never fires it;
/// * down on empty space records a marquee candidate; past the same
///   threshold [LatticeController.beginMarquee] starts;
/// * secondary-button drags, and drags with exactly two active pointers,
///   pan the camera;
/// * two touch pointers pan by centroid movement and zoom by finger-span
///   ratio, anchored under the centroid and clamped to the option bounds;
/// * mouse wheel zooms the camera about the cursor;
/// * mouse hover sets [latticeHoverProvider] only (never selection);
/// * the pane mouse cursor follows the router state through the theme's
///   [CursorStyle]: locked, panning, connecting, active or hovered
///   resize direction, hovered handle, hovered draggable node, else the
///   canvas default.
///
/// Pinch is driven by raw pointer tracking, not a scale recognizer, so it
/// never enters the gesture arena. It honors the session lock and
/// [NoPan] blockers, and only rewrites the camera matrix.
///
/// A pointer-router route is held while a primary gesture is armed so a
/// pointer-up OUTSIDE the pane still ends the drag/marquee (a raw
/// [Listener] only sees inside-pane ups). Inside-pane events are handled
/// by the [Listener]; the route ignores moves and de-duplicates ups via
/// the state flags, so ends stay idempotent.
class LatticeGestureRouter extends ConsumerWidget {
  const LatticeGestureRouter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _GestureRouterBody(child: child);
  }
}

class _GestureRouterBody extends ConsumerStatefulWidget {
  const _GestureRouterBody({required this.child});

  final Widget child;

  @override
  ConsumerState<_GestureRouterBody> createState() => _GestureRouterBodyState();
}

class _GestureRouterBodyState extends ConsumerState<_GestureRouterBody>
    with SingleTickerProviderStateMixin {
  static const double _moveThreshold = 3.0;

  /// Window for pairing two primary taps into a double tap.
  static const Duration _doubleTapWindow = Duration(milliseconds: 300);

  /// Max distance between two paired taps.
  static const double _doubleTapSlop = 20.0;

  /// Max secondary-button travel that still counts as a context click.
  static const double _contextTapSlop = 3.0;

  late LatticeController _controller;

  /// Regions mounted by [NoWheel]/[NoPan]/[NoDrag]
  /// widgets; consulted before each input class the router owns.
  final LatticeInputBlockerRegistry _blockers = LatticeInputBlockerRegistry();

  /// The router's own box: event `localPosition` space and pane bounds
  /// for auto-pan.
  final GlobalKey _paneKey = GlobalKey();

  late final Ticker _autoPanTicker;

  /// Last pointer position in pane-local space (auto-pan re-anchoring).
  Offset? _lastPointerLocal;
  Duration _lastAutoPanElapsed = Duration.zero;

  /// First tap of a potentially pairing double tap.
  Timer? _doubleTapTimer;
  Offset? _lastTapLocal;
  TapDetails? _lastTapTarget;

  /// Pointer of the active secondary press, if any, with its down
  /// position for the click-vs-drag decision.
  int? _secondaryPointer;
  Offset? _secondaryDownLocal;

  /// Cursor hover state; changes here (and nothing else) trigger the
  /// cursor-only [setState] in [_updateHover].
  Endpoint? _hoveredHandle;
  ResizeHandle? _hoveredResizeHandle;
  String? _hoveredDraggableId;
  ResizeHandle? _activeResizeHandle;
  bool? _gesturesEnabledForCursor;

  final Set<int> _pointers = <int>{};
  final Set<int> _routedPointers = <int>{};
  final Map<int, Offset> _pointerLocal = <int, Offset>{};
  final Map<int, Offset> _pointerGlobal = <int, Offset>{};
  final Map<int, PointerDeviceKind> _pointerKinds = <int, PointerDeviceKind>{};

  int? _primaryPointer;
  Offset? _downPosition;
  String? _downNodeId;
  bool _downAdditive = false;
  bool _downOnNodeBody = false;
  bool _nodeDragging = false;
  bool _resizing = false;
  bool _connecting = false;
  bool _marquee = false;
  bool _panning = false;

  bool _pinching = false;
  int? _pinchFirst;
  int? _pinchSecond;
  double _pinchStartSpan = 1.0;
  double _pinchStartZoom = 1.0;
  Offset _pinchFocalFlow = Offset.zero;

  @override
  void initState() {
    super.initState();
    _autoPanTicker = createTicker(_onAutoPanTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = LatticeScope.of(context);
  }

  @override
  void dispose() {
    _doubleTapTimer?.cancel();
    _autoPanTicker.dispose();
    for (final int pointer in _routedPointers) {
      GestureBinding.instance.pointerRouter.removeRoute(
        pointer,
        _handleRoutedEvent,
      );
    }
    _routedPointers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final LatticeTheme theme =
        LatticeThemeScope.maybeOf(context) ?? LatticeTheme.light();
    return LatticeInputBlockerScope(
      registry: _blockers,
      child: Listener(
        key: _paneKey,
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerCancel,
        onPointerSignal: _onPointerSignal,
        child: MouseRegion(
          key: const ValueKey<String>('latticeCursorRegion'),
          cursor: _resolveCursor(theme.resolvedCursor),
          onHover: (PointerHoverEvent event) =>
              _updateHover(event.localPosition),
          onExit: (_) => _clearHover(),
          child: widget.child,
        ),
      ),
    );
  }

  /// Cursor for the current router state, in priority order: locked,
  /// panning, connecting, resizing (active or hovered), handle hover,
  /// draggable node hover, canvas default.
  MouseCursor _resolveCursor(CursorStyle style) {
    if (!_controller.gesturesEnabled) return style.locked;
    if (_panning) return style.panning;
    if (_connecting) return style.connecting;
    final ResizeHandle? resize = _resizing
        ? _activeResizeHandle
        : _hoveredResizeHandle;
    if (resize != null) return _resizeCursor(style, resize);
    if (_hoveredHandle != null) return style.handle;
    if (_hoveredDraggableId != null) return style.node;
    return style.canvas;
  }

  static MouseCursor _resizeCursor(CursorStyle style, ResizeHandle handle) {
    switch (handle) {
      case ResizeHandle.left:
      case ResizeHandle.right:
        return style.resizeHorizontal;
      case ResizeHandle.top:
      case ResizeHandle.bottom:
        return style.resizeVertical;
      case ResizeHandle.topLeft:
      case ResizeHandle.bottomRight:
        return style.resizeTopLeftBottomRight;
      case ResizeHandle.topRight:
      case ResizeHandle.bottomLeft:
        return style.resizeTopRightBottomLeft;
    }
  }

  /// Mouse wheel zooms about the cursor. Exponential mapping keeps each
  /// notch a constant ratio in both directions; horizontal deltas and
  /// zero-delta events are ignored. Lock/non-interactive sessions ignore
  /// wheel zoom like every other camera verb. Wheel blockers
  /// ([NoWheel]) swallow the zoom so inner scrollables keep the
  /// scroll.
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final double dy = event.scrollDelta.dy;
    if (dy == 0) return;
    if (_blockers.wheelBlockedAt(event.position)) return;
    _controller.zoomBy(math.exp(-dy * 0.001), focal: event.localPosition);
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    _pointerLocal[event.pointer] = event.localPosition;
    _pointerGlobal[event.pointer] = event.position;
    _pointerKinds[event.pointer] = event.kind;
    if (event.buttons == kSecondaryMouseButton) {
      // Pan blockers keep the region's own secondary gestures intact; the
      // press simply never arms the pan state machine or the context menu.
      if (_blockers.panBlockedAt(event.position)) return;
      // Preempt any single-pointer gesture so a later up can't strand it;
      // the pan state machine becomes the only active session.
      _abortActiveGesture();
      _secondaryPointer = event.pointer;
      _secondaryDownLocal = event.localPosition;
      _panning = true;
      _addRoute(event.pointer);
      _refreshCursor();
      return;
    }
    if (_pointers.length == 2) {
      if (_blockers.panBlockedAt(event.position)) return;
      // Second finger parks any single-finger gesture. A touch pair
      // pinches (which subsumes panning); anything else pans by delta.
      _abortActiveGesture();
      if (_canStartPinch()) {
        _startPinch();
      } else {
        _panning = true;
      }
      _addRoute(event.pointer);
      return;
    }
    if (_pointers.length > 2 || _primaryPointer != null) return;
    _primaryPointer = event.pointer;
    _downPosition = event.localPosition;
    _lastPointerLocal = event.localPosition;
    _downAdditive = HardwareKeyboard.instance.isShiftPressed;
    // Resizer handles win over connect handles and node bodies: a press
    // on the single selected resizable node's border starts a resize,
    // never a connect or a node drag.
    final _ResizeHit? resizeHit = _hitResizeHandle(event.localPosition);
    if (resizeHit != null) {
      _clearTapSequence();
      _downNodeId = null;
      _controller.beginResize(resizeHit.id, resizeHit.handle);
      _resizing = true;
      _activeResizeHandle = resizeHit.handle;
      _addRoute(event.pointer);
      _refreshCursor();
      return;
    }
    final Endpoint? handle = _hitHandle(event.localPosition);
    if (handle != null) {
      // Press on a handle starts a connect session instead of a node
      // drag; the threshold branch below never fires for this gesture.
      _clearTapSequence();
      _downNodeId = null;
      _controller.beginConnect(handle);
      _connecting = true;
      _startAutoPan();
      _addRoute(event.pointer);
      _refreshCursor();
      return;
    }
    _downNodeId = _controller.nodeIdAtScreen(
      event.localPosition,
      draggableOnly: true,
    );
    final String? downNodeId = _downNodeId;
    if (downNodeId != null &&
        (_blockers.dragBlockedAt(event.position) ||
            !_dragAllowedAt(downNodeId, event.localPosition))) {
      // Pressed inside a drag blocker, or a `dragHandle` node outside its
      // markers: selectable, but the press must not start a drag or a
      // marquee.
      _downNodeId = null;
      _downOnNodeBody = true;
    }
    _addRoute(event.pointer);
  }

  /// A two-finger session pinches only when both pointers are touch
  /// contacts outside pan-blocked regions. Anything else keeps the
  /// secondary/two-pointer delta pan.
  bool _canStartPinch() {
    if (!_controller.options.pinchToZoom) return false;
    if (_pointers.length != 2) return false;
    for (final int pointer in _pointers) {
      if (_pointerKinds[pointer] != PointerDeviceKind.touch) return false;
      final Offset? global = _pointerGlobal[pointer];
      if (global == null || _blockers.panBlockedAt(global)) return false;
    }
    return true;
  }

  /// Captures the camera state the pinch is measured against: the flow
  /// point under the initial centroid and the starting zoom. Every move
  /// derives its viewport from these, so clamping cannot accumulate drift.
  void _startPinch() {
    final List<int> ids = _pointers.toList(growable: false);
    final Offset? first = _pointerLocal[ids[0]];
    final Offset? second = _pointerLocal[ids[1]];
    if (first == null || second == null) {
      _panning = true;
      return;
    }
    _pinchFirst = ids[0];
    _pinchSecond = ids[1];
    _pinchStartSpan = math.max((first - second).distance, 1.0);
    _pinchStartZoom = _controller.container
        .read(latticeCameraProvider.notifier)
        .viewport
        .zoom;
    _pinchFocalFlow = _controller.screenToFlow((first + second) / 2);
    _pinching = true;
  }

  void _endPinch() {
    _pinching = false;
    _pinchFirst = null;
    _pinchSecond = null;
  }

  void _forgetPointer(int pointer) {
    _pointerLocal.remove(pointer);
    _pointerGlobal.remove(pointer);
    _pointerKinds.remove(pointer);
  }

  /// Whether a press at [screen] may start a node drag for [id].
  ///
  /// `dragHandle` nodes drag only from a mounted
  /// [NodeDragHandle] rect; registered rects are node-local, so
  /// the press is converted to flow space and offset by the node's
  /// absolute top-left. Other nodes drag from anywhere on their body.
  bool _dragAllowedAt(String id, Offset screen) {
    final Map<String, Node> nodes = _controller.container
        .read(latticeDocumentProvider)
        .nodes;
    final Node? node = nodes[id];
    if (node == null || node.dragHandle != true) return true;
    final Set<Rect>? rects = ref.read(latticeDragHandlesProvider)[id];
    if (rects == null || rects.isEmpty) return false;
    final Offset local =
        _controller.screenToFlow(screen) -
        latticeAbsoluteTopLeft(nodes, id, defaultOrigin: Offset.zero);
    return rects.any((Rect rect) => rect.contains(local));
  }

  void _onPointerMove(PointerMoveEvent event) {
    _pointers.add(event.pointer);
    _pointerLocal[event.pointer] = event.localPosition;
    _pointerGlobal[event.pointer] = event.position;
    if (_pinching) {
      // Locked or non-interactive sessions swallow pinch like every other
      // camera gesture; the state machine still runs so the next up ends
      // cleanly.
      if (!_controller.gesturesEnabled) return;
      final Offset? first = _pointerLocal[_pinchFirst];
      final Offset? second = _pointerLocal[_pinchSecond];
      if (first == null || second == null) return;
      final Offset centroid = (first + second) / 2;
      final double ratio = (first - second).distance / _pinchStartSpan;
      final double zoom = (_pinchStartZoom * ratio).clamp(
        _controller.options.minZoom,
        _controller.options.maxZoom,
      );
      _controller.container
          .read(latticeCameraProvider.notifier)
          .setViewport(
            ViewportValue(
              offset: centroid - _pinchFocalFlow * zoom,
              zoom: zoom,
            ),
          );
      return;
    }
    if (_panning) {
      // Locked or non-interactive sessions swallow pan gestures: the
      // `_panning` state machine still runs (so the gesture can't strand
      // a node/marquee session), but the camera write is skipped.
      if (!_controller.gesturesEnabled) return;
      _controller.container
          .read(latticeCameraProvider.notifier)
          .panBy(event.delta);
      return;
    }
    if (event.pointer != _primaryPointer) return;
    _lastPointerLocal = event.localPosition;
    if (_resizing) {
      _controller.updateResize(event.delta);
      return;
    }
    if (_connecting) {
      _controller.updateConnect(event.localPosition);
      return;
    }
    final Offset? down = _downPosition;
    if (down == null) return;
    final Offset position = event.localPosition;
    if (_nodeDragging) {
      _controller.updateNodeDrag(event.delta);
      return;
    }
    if (_marquee) {
      _controller.updateMarquee(position);
      return;
    }
    if ((position - down).distance > _moveThreshold) {
      final String? id = _downNodeId;
      if (id != null) {
        _clearTapSequence();
        _controller.beginNodeDrag(id);
        // Apply the TOTAL displacement from the down position (the
        // controller converts screen→flow), not just this event's
        // incremental delta, so pre-threshold travel isn't lost.
        _controller.updateNodeDrag(position - down);
        _nodeDragging = true;
        _startAutoPan();
      } else if (_downOnNodeBody) {
        // Press started on a `dragHandle` node outside its markers:
        // moving must not turn into a marquee selection.
        return;
      } else {
        _clearTapSequence();
        _controller.beginMarquee(down);
        _controller.updateMarquee(position);
        _marquee = true;
        _startAutoPan();
      }
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _pointers.remove(event.pointer);
    _removeRoute(event.pointer);
    final bool pinchMember =
        event.pointer == _pinchFirst || event.pointer == _pinchSecond;
    _forgetPointer(event.pointer);
    _finishSecondaryIfAny(event);
    if (_pinching) {
      if (pinchMember || _pointers.length < 2) _endPinch();
      return;
    }
    if (_panning) {
      if (_pointers.length < 2) {
        _panning = false;
        _refreshCursor();
      }
      if (event.pointer == _primaryPointer) {
        _primaryPointer = null;
        _downPosition = null;
        _downNodeId = null;
      }
      return;
    }
    if (event.pointer != _primaryPointer) return;
    _primaryPointer = null;
    if (_resizing) {
      _resizing = false;
      _activeResizeHandle = null;
      _controller.endResize();
    } else if (_connecting) {
      _connecting = false;
      _controller.endConnect(_hitHandle(event.localPosition));
    } else if (_nodeDragging) {
      _nodeDragging = false;
      _controller.endNodeDrag();
    } else if (_marquee) {
      _marquee = false;
      _controller.endMarquee();
    } else {
      _controller.tapAtScreen(event.localPosition, additive: _downAdditive);
      _registerTap(event.localPosition, event.position);
    }
    _stopAutoPan();
    _downPosition = null;
    _downNodeId = null;
    _downOnNodeBody = false;
    _downAdditive = false;
    // Re-sync hover state so a fresh selection's resize handles (or the
    // post-release node under the cursor) resolve the cursor immediately,
    // without waiting for the next hover event.
    if (event.kind == PointerDeviceKind.mouse) {
      _updateHover(event.localPosition);
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _pointers.remove(event.pointer);
    _removeRoute(event.pointer);
    final bool pinchMember =
        event.pointer == _pinchFirst || event.pointer == _pinchSecond;
    _forgetPointer(event.pointer);
    _finishSecondaryIfAny(event);
    if (_pinching) {
      if (pinchMember || _pointers.length < 2) _endPinch();
      return;
    }
    if (_panning) {
      if (_pointers.length < 2) _panning = false;
    }
    if (event.pointer != _primaryPointer) return;
    _abortActiveGesture();
  }

  /// Safety net for ups/cancels outside the pane (the [Listener] never
  /// sees those). Moves are intentionally ignored here: inside-pane
  /// moves are handled by the [Listener], and ignoring outside travel
  /// keeps the commit anchored at the last inside position.
  void _handleRoutedEvent(PointerEvent event) {
    if (event is! PointerUpEvent && event is! PointerCancelEvent) return;
    _pointers.remove(event.pointer);
    _removeRoute(event.pointer);
    final bool pinchMember =
        event.pointer == _pinchFirst || event.pointer == _pinchSecond;
    _forgetPointer(event.pointer);
    _finishSecondaryIfAny(event);
    if (_pinching) {
      if (pinchMember || _pointers.length < 2) _endPinch();
      return;
    }
    if (_panning) {
      if (_pointers.length < 2) {
        _panning = false;
        _refreshCursor();
      }
    }
    if (event.pointer != _primaryPointer) return;
    final bool additive = _downAdditive;
    final bool hadSession =
        _resizing || _connecting || _nodeDragging || _marquee;
    _abortActiveGesture();
    if (!hadSession && event is PointerUpEvent) {
      _controller.tapAtScreen(event.localPosition, additive: additive);
      _registerTap(event.localPosition, event.position);
    }
  }

  /// Ends whichever single-pointer session is active and clears its
  /// threshold state. Only one session can be active at a time, so the
  /// check order only decides which (impossible) double-state wins.
  void _abortActiveGesture() {
    _stopAutoPan();
    _endPinch();
    _clearTapSequence();
    _primaryPointer = null;
    _downPosition = null;
    _downNodeId = null;
    _downOnNodeBody = false;
    _downAdditive = false;
    _activeResizeHandle = null;
    if (_resizing) {
      _resizing = false;
      _controller.endResize();
    } else if (_connecting) {
      _connecting = false;
      _controller.endConnect(null);
    } else if (_nodeDragging) {
      _nodeDragging = false;
      _controller.endNodeDrag();
    } else if (_marquee) {
      _marquee = false;
      _controller.endMarquee();
    }
    _refreshCursor();
  }

  /// Whether the active session's auto-pan option is on; false when no
  /// session is active (or the session is a resize/pan, which never
  /// auto-pans).
  bool get _autoPanAllowed {
    if (_nodeDragging) return _controller.options.autoPanOnNodeDrag;
    if (_connecting) return _controller.options.autoPanOnConnect;
    if (_marquee) return _controller.options.autoPanOnSelection;
    return false;
  }

  /// Starts the auto-pan ticker for the freshly armed session. Idempotent;
  /// re-checks the option so a mid-gesture options change is honored on
  /// the next tick as well.
  void _startAutoPan() {
    if (_autoPanTicker.isActive || !_autoPanAllowed) return;
    _lastAutoPanElapsed = Duration.zero;
    _autoPanTicker.start();
  }

  void _stopAutoPan() {
    if (_autoPanTicker.isActive) _autoPanTicker.stop();
  }

  /// Pans the camera each frame while the pointer rests in the
  /// [LatticeOptions.autoPanEdgePadding]-deep edge band, keeping the live
  /// gesture anchored under the stationary pointer: the node (drag) or
  /// the free end (connect/marquee) is re-projected after the camera
  /// moves. Movement is scaled by the frame time so the speed is
  /// wall-clock stable across refresh rates ([LatticeOptions.autoPanSpeed]
  /// is px per 60fps frame).
  void _onAutoPanTick(Duration elapsed) {
    final Duration delta = elapsed - _lastAutoPanElapsed;
    _lastAutoPanElapsed = elapsed;
    if (!_autoPanAllowed) {
      _stopAutoPan();
      return;
    }
    final Offset? pointer = _lastPointerLocal;
    final RenderBox? pane = _paneBox();
    if (pointer == null || pane == null || !_controller.gesturesEnabled) {
      return;
    }
    final double frames = delta.inMicroseconds / _frameDuration;
    if (frames <= 0) return;
    final Offset movement = _autoPanVelocity(pointer, pane.size) * frames;
    if (movement == Offset.zero) return;
    final Offset pan = _nodeDragging ? _constrainAutoPan(movement) : movement;
    if (pan == Offset.zero) return;
    _controller.container.read(latticeCameraProvider.notifier).panBy(pan);
    if (_nodeDragging) {
      // Camera shift and node shift cancel on screen, so the dragged
      // node stays under the cursor while the viewport reveals space.
      _controller.updateNodeDrag(-pan);
    } else if (_marquee) {
      _controller.updateMarquee(pointer);
    } else if (_connecting) {
      _controller.updateConnect(pointer);
    }
  }

  RenderBox? _paneBox() {
    final RenderObject? box = _paneKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  /// Per-axis edge velocity as a fraction of the speed ceiling, sign in
  /// screen space (positive pans content right/down, revealing the left
  /// or top). Depth into the band clamps to 1..padding px and scales
  /// linearly to 1/padding..1.
  Offset _autoPanVelocity(Offset pointer, Size extent) {
    final double speed = _controller.options.autoPanSpeed;
    final double edge = _controller.options.autoPanEdgePadding;
    return Offset(
      _axisAutoPanVelocity(pointer.dx, extent.width, edge) * speed,
      _axisAutoPanVelocity(pointer.dy, extent.height, edge) * speed,
    );
  }

  static double _axisAutoPanVelocity(double value, double extent, double edge) {
    if (value < edge) {
      return (value - edge).abs().clamp(1.0, edge) / edge;
    }
    final double max = extent - edge;
    if (value > max) {
      return -(value - max).abs().clamp(1.0, edge) / edge;
    }
    return 0.0;
  }

  /// Drops pan axes on which no dragged node can follow the camera.
  ///
  /// A node pinned at its allowed extent cannot move in the pan direction;
  /// panning anyway would slide the canvas — and the pinned node — out
  /// from under the stationary pointer. Mirrors React Flow's
  /// `constrainAutoPan`; nodes without an extent are unbounded and always
  /// allow panning.
  Offset _constrainAutoPan(Offset movement) {
    final DragState drag = _controller.container.read(latticeDragProvider);
    final Map<String, Node> nodes = _controller.container
        .read(latticeDocumentProvider)
        .nodes;
    var dx = movement.dx;
    var dy = movement.dy;
    if (dx != 0 &&
        !_anyDraggedNodeCanMove(
          drag,
          nodes,
          horizontal: true,
          increase: dx < 0,
        )) {
      dx = 0;
    }
    if (dy != 0 &&
        !_anyDraggedNodeCanMove(
          drag,
          nodes,
          horizontal: false,
          increase: dy < 0,
        )) {
      dy = 0;
    }
    return Offset(dx, dy);
  }

  /// Whether any dragged node can still move along one axis. [increase]
  /// is the flow-coordinate direction the compensating drag shift (a
  /// negative pan) would produce.
  bool _anyDraggedNodeCanMove(
    DragState drag,
    Map<String, Node> nodes, {
    required bool horizontal,
    required bool increase,
  }) {
    for (final String id in drag.ids) {
      final Node? node = nodes[id];
      final Offset? live = drag.livePositions[id];
      if (node == null || live == null) continue;
      final Rect? allowed = latticeAllowedExtentRect(nodes, node);
      if (allowed == null) return true;
      final Offset origin = node.origin ?? Offset.zero;
      final double topLeft = horizontal
          ? live.dx - origin.dx * node.size.width
          : live.dy - origin.dy * node.size.height;
      final double bound = horizontal
          ? increase
                ? allowed.right - node.size.width
                : allowed.left
          : increase
          ? allowed.bottom - node.size.height
          : allowed.top;
      if (increase ? topLeft < bound : topLeft > bound) return true;
    }
    return false;
  }

  static const double _frameDuration = Duration.microsecondsPerSecond / 60.0;

  void _addRoute(int pointer) {
    if (_routedPointers.add(pointer)) {
      GestureBinding.instance.pointerRouter.addRoute(
        pointer,
        _handleRoutedEvent,
      );
    }
  }

  void _removeRoute(int pointer) {
    // Deferred: removal can race in-flight dispatch of the same event
    // (route fires before the Listener for inside-pane ups).
    if (_routedPointers.remove(pointer)) {
      Future.microtask(() {
        if (!_pointers.contains(pointer) && _primaryPointer != pointer) {
          GestureBinding.instance.pointerRouter.removeRoute(
            pointer,
            _handleRoutedEvent,
          );
        }
      });
    }
  }

  /// Router-side resizer hit test (no selection side effects): when the
  /// selection is exactly one resizable node, the handle whose square
  /// contains the flow point, or `null`. Callers probe this BEFORE
  /// [_hitHandle]/[_hitNode] so border presses resize instead of
  /// connecting or dragging.
  _ResizeHit? _hitResizeHandle(Offset screenPosition) {
    if (!_controller.gesturesEnabled) return null;
    final ProviderContainer container = _controller.container;
    final Set<String> selected = container.read(latticeSelectionProvider).nodes;
    if (selected.length != 1) return null;
    final String id = selected.single;
    final Map<String, Node> nodes = container
        .read(latticeDocumentProvider)
        .nodes;
    final Node? node = nodes[id];
    if (node == null ||
        node.hidden == true ||
        node.resizable != true ||
        node.locked == true) {
      return null;
    }
    final DragState drag = container.read(latticeDragProvider);
    final Rect rect = latticeResizeNodeRect(nodes, drag, id);
    final double handleSize =
        (LatticeThemeScope.maybeOf(context) ?? LatticeTheme.light())
            .resolvedResizeHandle
            .size;
    final ResizeHandle? handle = hitTestResizeHandle(
      _controller.screenToFlow(screenPosition),
      rect,
      size: handleSize,
    );
    if (handle == null) return null;
    return _ResizeHit(id: id, handle: handle);
  }

  /// Router-side handle hit test: the topmost connectable handle under
  /// [screenPosition], or `null`. Delegates to the controller because
  /// handle hit boxes straddle the node border and must not be gated on
  /// the node body rect.
  Endpoint? _hitHandle(Offset screenPosition) =>
      _controller.handleAtScreen(screenPosition);

  /// Cursor-only rebuild; every cursor input is read in [build].
  void _refreshCursor() {
    if (!mounted) return;
    setState(() {});
  }

  /// Fires `onDoubleTap` when this tap lands within the pairing window and
  /// slop of the previous tap on the same element; otherwise makes this
  /// tap the new first tap of a pair.
  void _registerTap(Offset local, Offset global) {
    final TapDetails details = _resolveTapDetails(local, global);
    final TapDetails? last = _lastTapTarget;
    final Offset? lastLocal = _lastTapLocal;
    final bool isDouble =
        last != null &&
        lastLocal != null &&
        (local - lastLocal).distance <= _doubleTapSlop &&
        _sameTapTarget(last, details);
    _doubleTapTimer?.cancel();
    _doubleTapTimer = null;
    if (isDouble) {
      _lastTapTarget = null;
      _lastTapLocal = null;
      _controller.callbacks?.onDoubleTap?.call(details);
      return;
    }
    _lastTapTarget = details;
    _lastTapLocal = local;
    _doubleTapTimer = Timer(_doubleTapWindow, _clearTapSequence);
  }

  void _clearTapSequence() {
    _doubleTapTimer?.cancel();
    _doubleTapTimer = null;
    _lastTapTarget = null;
    _lastTapLocal = null;
  }

  static bool _sameTapTarget(TapDetails a, TapDetails b) {
    return a.target == b.target &&
        a.nodeId == b.nodeId &&
        a.handleId == b.handleId &&
        a.edgeId == b.edgeId;
  }

  /// Resolves the element under [local]: handle, then node, then edge,
  /// else pane — the same precedence the press path uses.
  TapDetails _resolveTapDetails(Offset local, Offset global) {
    final Endpoint? handle = _hitHandle(local);
    final String? nodeId = handle == null
        ? _controller.nodeIdAtScreen(local)
        : null;
    final String? edgeId = handle == null && nodeId == null
        ? _controller.edgeIdAtScreen(local)
        : null;
    return TapDetails(
      target: handle != null
          ? TapTarget.handle
          : nodeId != null
          ? TapTarget.node
          : edgeId != null
          ? TapTarget.edge
          : TapTarget.pane,
      nodeId: handle?.nodeId ?? nodeId,
      handleId: handle?.handleId,
      edgeId: edgeId,
      globalPosition: global,
      localPosition: local,
      flowPosition: _controller.screenToFlow(local),
    );
  }

  /// Fires `onContextMenu` for a secondary press released within
  /// [_contextTapSlop] of its down point. Called from inside-pane and
  /// routed ups; cancels never fire.
  void _finishSecondaryIfAny(PointerEvent event) {
    if (event.pointer != _secondaryPointer) return;
    final Offset? down = _secondaryDownLocal;
    _secondaryPointer = null;
    _secondaryDownLocal = null;
    if (event is PointerUpEvent &&
        down != null &&
        (event.localPosition - down).distance <= _contextTapSlop) {
      final Offset local = event.localPosition;
      _controller.callbacks?.onContextMenu?.call(
        _resolveTapDetails(local, event.position),
      );
    }
  }

  /// Updates the hover provider (hoverable nodes only, never selection)
  /// and the cursor hover state. Rebuilds only when the hovered node, its
  /// handle, the hovered resize handle, the draggable node, or the lock
  /// state changed.
  void _updateHover(Offset screenPosition) {
    final ProviderContainer container = _controller.container;
    final Map<String, Node> nodes = container
        .read(latticeDocumentProvider)
        .nodes;
    final String? nodeId = _controller.nodeIdAtScreen(screenPosition);
    final Node? node = nodeId == null ? null : nodes[nodeId];

    final String? hover = node != null && node.hoverable != false
        ? nodeId
        : null;
    if (container.read(latticeHoverProvider) != hover) {
      container.read(latticeHoverProvider.notifier).set(hover);
    }

    final ResizeHandle? resizeHandle = _hitResizeHandle(screenPosition)?.handle;
    // Handles straddle the node border. Over a node body, its own handles
    // cover that case in O(1)-ish time; over empty space, probe globally
    // so detached custom handles still preview their cursor.
    final Endpoint? handle = resizeHandle != null
        ? null
        : node != null
        ? _controller.handleAtScreenForNode(node.id, screenPosition)
        : _hitHandle(screenPosition);
    final String? draggableId =
        node != null &&
            node.draggable != false &&
            node.locked != true &&
            (node.dragHandle != true || _dragAllowedAt(node.id, screenPosition))
        ? nodeId
        : null;
    final bool enabled = _controller.gesturesEnabled;

    final bool changed =
        enabled != _gesturesEnabledForCursor ||
        resizeHandle != _hoveredResizeHandle ||
        draggableId != _hoveredDraggableId ||
        handle != _hoveredHandle;
    _hoveredHandle = handle;
    _hoveredResizeHandle = resizeHandle;
    _hoveredDraggableId = draggableId;
    _gesturesEnabledForCursor = enabled;
    if (changed) _refreshCursor();
  }

  void _clearHover() {
    final ProviderContainer container = _controller.container;
    if (container.read(latticeHoverProvider) != null) {
      container.read(latticeHoverProvider.notifier).set(null);
    }
    if (_hoveredHandle != null ||
        _hoveredResizeHandle != null ||
        _hoveredDraggableId != null) {
      _hoveredHandle = null;
      _hoveredResizeHandle = null;
      _hoveredDraggableId = null;
      _refreshCursor();
    }
  }
}

/// Node + handle struck by [_GestureRouterBodyState._hitResizeHandle].
class _ResizeHit {
  const _ResizeHit({required this.id, required this.handle});

  final String id;
  final ResizeHandle handle;
}
