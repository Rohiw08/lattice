import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';

import 'package:lattice/src/document/lattice_connection.dart';
import 'package:lattice/src/document/lattice_viewport_value.dart';

const Object _unset = Object();

/// User-facing canvas options, read at build time.
@immutable
class LatticeOptions {
  /// Creates options; every field defaults to the documented behavior.
  const LatticeOptions({
    this.defaultViewport,
    this.minZoom = 0.05,
    this.maxZoom = 4.0,
    this.resizeMinSize = 40,
    this.resizeMaxSize = 2000,
    this.interactive = true,
    this.pinchToZoom = true,
    this.connectionValidator,
    this.fitViewOnInit = false,
    this.snapToGrid = false,
    this.snapGrid = const Size(15, 15),
    this.autoPanOnNodeDrag = true,
    this.autoPanOnConnect = true,
    this.autoPanOnSelection = true,
    this.autoPanSpeed = 15.0,
    this.autoPanEdgePadding = 40.0,
  }) : assert(minZoom > 0, 'minZoom must be positive'),
       assert(maxZoom >= minZoom, 'maxZoom must be >= minZoom'),
       assert(resizeMinSize > 0, 'resizeMinSize must be positive'),
       assert(
         resizeMaxSize >= resizeMinSize,
         'resizeMaxSize must be >= resizeMinSize',
       ),
       assert(autoPanEdgePadding > 0, 'autoPanEdgePadding must be positive');

  /// Camera applied once at mount; null starts at the identity viewport or,
  /// with [fitViewOnInit], on the fitted content.
  final ViewportValue? defaultViewport;

  /// Smallest zoom the camera verbs and gestures reach; must be positive.
  final double minZoom;

  /// Largest zoom the camera verbs and gestures reach; must be at least
  /// [minZoom].
  final double maxZoom;

  /// Floor for node resize gestures, used when the node has no `minSize`.
  final double resizeMinSize;

  /// Ceiling for node resize gestures, used when the node has no `maxSize`.
  final double resizeMaxSize;

  /// Whether pointer gestures (drag, resize, connect, marquee, pan) and the
  /// camera verbs are enabled. Distinct from the session lock: `false` makes
  /// the canvas render-only while selection taps still work.
  final bool interactive;

  /// Whether two touch pointers pinch-zoom about their centroid while
  /// panning by centroid movement. When false, two-finger gestures keep
  /// the per-pointer delta pan and never zoom. On by default.
  final bool pinchToZoom;

  /// Optional domain rule checked after every structural connection
  /// check passes. Return `null` to allow the connect/reconnect, or a
  /// non-empty reason to deny it; denials cancel silently and fire
  /// [LatticeCallbacks.onConnectionRejected] with the reason. Structural
  /// failures never reach the validator. `null` (default) allows every
  /// structurally valid connection.
  final ConnectionValidator? connectionValidator;

  /// When true (and no [defaultViewport] is set), the canvas fits the
  /// document content to the pane once, after the first layout.
  final bool fitViewOnInit;

  /// Snaps drag positions and resize edges to [snapGrid]. Off by default.
  final bool snapToGrid;

  /// Grid cell used by [snapToGrid]: width is the x step, height the y
  /// step. Defaults to 15x15.
  final Size snapGrid;

  /// Pans the camera while a node drag keeps the pointer in the
  /// [autoPanEdgePadding]-deep edge band of the pane. On by default.
  final bool autoPanOnNodeDrag;

  /// Pans the camera while a connection drag keeps the pointer in the
  /// edge band. On by default.
  final bool autoPanOnConnect;

  /// Pans the camera while a selection marquee keeps the pointer in the
  /// edge band. On by default.
  final bool autoPanOnSelection;

  /// Ceiling for auto-pan speed, in screen pixels per 60fps frame; speed
  /// scales linearly with how deep the pointer sits in the
  /// [autoPanEdgePadding]-deep edge band. Defaults to 15.
  final double autoPanSpeed;

  /// Depth of the pane edge band that triggers auto-pan for node drags,
  /// connections, and marquee selection, in screen px. Defaults to 40.
  final double autoPanEdgePadding;

  /// Returns a copy. [defaultViewport] and [connectionValidator] are
  /// cleared by passing `null` explicitly; omitted fields keep their
  /// current value.
  LatticeOptions copyWith({
    Object? defaultViewport = _unset,
    double? minZoom,
    double? maxZoom,
    double? resizeMinSize,
    double? resizeMaxSize,
    bool? interactive,
    bool? pinchToZoom,
    Object? connectionValidator = _unset,
    bool? fitViewOnInit,
    bool? snapToGrid,
    Size? snapGrid,
    bool? autoPanOnNodeDrag,
    bool? autoPanOnConnect,
    bool? autoPanOnSelection,
    double? autoPanSpeed,
    double? autoPanEdgePadding,
  }) {
    return LatticeOptions(
      defaultViewport: identical(defaultViewport, _unset)
          ? this.defaultViewport
          : defaultViewport as ViewportValue?,
      minZoom: minZoom ?? this.minZoom,
      maxZoom: maxZoom ?? this.maxZoom,
      resizeMinSize: resizeMinSize ?? this.resizeMinSize,
      resizeMaxSize: resizeMaxSize ?? this.resizeMaxSize,
      interactive: interactive ?? this.interactive,
      pinchToZoom: pinchToZoom ?? this.pinchToZoom,
      connectionValidator: identical(connectionValidator, _unset)
          ? this.connectionValidator
          : connectionValidator as ConnectionValidator?,
      fitViewOnInit: fitViewOnInit ?? this.fitViewOnInit,
      snapToGrid: snapToGrid ?? this.snapToGrid,
      snapGrid: snapGrid ?? this.snapGrid,
      autoPanOnNodeDrag: autoPanOnNodeDrag ?? this.autoPanOnNodeDrag,
      autoPanOnConnect: autoPanOnConnect ?? this.autoPanOnConnect,
      autoPanOnSelection: autoPanOnSelection ?? this.autoPanOnSelection,
      autoPanSpeed: autoPanSpeed ?? this.autoPanSpeed,
      autoPanEdgePadding: autoPanEdgePadding ?? this.autoPanEdgePadding,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LatticeOptions &&
        other.defaultViewport == defaultViewport &&
        other.minZoom == minZoom &&
        other.maxZoom == maxZoom &&
        other.resizeMinSize == resizeMinSize &&
        other.resizeMaxSize == resizeMaxSize &&
        other.interactive == interactive &&
        other.pinchToZoom == pinchToZoom &&
        other.connectionValidator == connectionValidator &&
        other.fitViewOnInit == fitViewOnInit &&
        other.snapToGrid == snapToGrid &&
        other.snapGrid == snapGrid &&
        other.autoPanOnNodeDrag == autoPanOnNodeDrag &&
        other.autoPanOnConnect == autoPanOnConnect &&
        other.autoPanOnSelection == autoPanOnSelection &&
        other.autoPanSpeed == autoPanSpeed &&
        other.autoPanEdgePadding == autoPanEdgePadding;
  }

  @override
  int get hashCode => Object.hash(
    defaultViewport,
    minZoom,
    maxZoom,
    resizeMinSize,
    resizeMaxSize,
    interactive,
    pinchToZoom,
    connectionValidator,
    fitViewOnInit,
    snapToGrid,
    snapGrid,
    autoPanOnNodeDrag,
    autoPanOnConnect,
    autoPanOnSelection,
    autoPanSpeed,
    autoPanEdgePadding,
  );
}
