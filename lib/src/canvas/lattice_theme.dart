import 'package:flutter/widgets.dart';

/// Paint-ready style for default node bodies.
///
/// Plain const value class: paint values only, no behavior.
@immutable
class NodeStyle {
  /// Creates a node style; border defaults to 1px wide with a 4px radius.
  const NodeStyle({
    required this.background,
    required this.border,
    this.borderWidth = 1,
    this.borderRadius = 4,
    required this.selectedBorder,
    this.selectedBorderWidth = 2,
  });

  /// Body fill.
  final Color background;

  /// Border color of an unselected node.
  final Color border;

  /// Border stroke width of an unselected node.
  final double borderWidth;

  /// Corner radius of the body and its border.
  final double borderRadius;

  /// Border color while the node is selected.
  final Color selectedBorder;

  /// Border stroke width while the node is selected.
  final double selectedBorderWidth;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NodeStyle &&
        other.background == background &&
        other.border == border &&
        other.borderWidth == borderWidth &&
        other.borderRadius == borderRadius &&
        other.selectedBorder == selectedBorder &&
        other.selectedBorderWidth == selectedBorderWidth;
  }

  @override
  int get hashCode => Object.hash(
    background,
    border,
    borderWidth,
    borderRadius,
    selectedBorder,
    selectedBorderWidth,
  );
}

/// Paint-ready style for edge strokes.
///
/// Selected and unselected edges resolve their width/color from the same
/// pair of fields.
@immutable
class EdgeStyle {
  /// Creates an edge style; the overlay uses neutral grey strokes.
  const EdgeStyle({
    this.color = const Color(0xFFB1B1B7),
    this.width = 1.0,
    this.selectedColor = const Color(0xFF555555),
    this.selectedWidth = 1.0,
  });

  /// Stroke color of an unselected edge.
  final Color color;

  /// Stroke width of an unselected edge.
  final double width;

  /// Stroke color while the edge is selected.
  final Color selectedColor;

  /// Stroke width while the edge is selected.
  final double selectedWidth;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EdgeStyle &&
        other.color == color &&
        other.width == width &&
        other.selectedColor == selectedColor &&
        other.selectedWidth == selectedWidth;
  }

  @override
  int get hashCode => Object.hash(color, width, selectedColor, selectedWidth);
}

/// Widget-level style for default edge label pills.
///
/// Used when an edge has a [Edge.label] but its type has no
/// registered [EdgeLabelBuilder]. Defaults match the light
/// edge-label pill.
@immutable
class EdgeLabelStyle {
  /// Creates a label pill style; defaults are a white pill with a hairline
  /// border and 4px corners.
  const EdgeLabelStyle({
    this.textStyle = const TextStyle(color: Color(0xFF1A192B), fontSize: 12),
    this.background = const Color(0xFFFFFFFF),
    this.border = const Color(0xFFE5E7EB),
    this.borderRadius = 4,
    this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
  });

  /// Text style of the label.
  final TextStyle textStyle;

  /// Pill fill.
  final Color background;

  /// Pill border color.
  final Color border;

  /// Pill corner radius.
  final double borderRadius;

  /// Space between the pill edge and the text.
  final EdgeInsets padding;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EdgeLabelStyle &&
        other.textStyle == textStyle &&
        other.background == background &&
        other.border == border &&
        other.borderRadius == borderRadius &&
        other.padding == padding;
  }

  @override
  int get hashCode =>
      Object.hash(textStyle, background, border, borderRadius, padding);
}

/// Paint-ready style for connection handle dots.
@immutable
class HandleStyle {
  /// Creates a handle dot style; the dot defaults to 6px across.
  const HandleStyle({required this.fill, required this.border, this.size = 6});

  /// Dot fill.
  final Color fill;

  /// Dot ring (border) color.
  final Color border;

  /// Dot diameter in logical px.
  final double size;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is HandleStyle &&
        other.fill == fill &&
        other.border == border &&
        other.size == size;
  }

  @override
  int get hashCode => Object.hash(fill, border, size);
}

/// Paint-ready style for the canvas background pattern.
@immutable
class BackgroundStyle {
  /// Creates a background style; strokes default to 1px and no lines are
  /// major.
  const BackgroundStyle({
    required this.dotColor,
    required this.lineColor,
    required this.dotRadius,
    this.lineWidth = 1.0,
    this.majorEvery = 0,
    this.majorLineColor,
    this.majorLineWidth,
  }) : assert(lineWidth > 0, 'lineWidth must be positive'),
       assert(majorEvery >= 0, 'majorEvery must be >= 0'),
       assert(
         majorLineWidth == null || majorLineWidth > 0,
         'majorLineWidth must be positive',
       );

  /// Dot fill, also used for cross arms.
  final Color dotColor;

  /// Grid line stroke.
  final Color lineColor;

  /// Dot radius in screen px.
  final double dotRadius;

  /// Stroke width of grid lines and cross arms, in screen px.
  final double lineWidth;

  /// Every Nth flow-lattice line is painted with the major paint; 0 (the
  /// default) keeps all lines minor.
  final int majorEvery;

  /// Major line stroke override; null falls back to [lineColor].
  final Color? majorLineColor;

  /// Major line stroke width override; null falls back to [lineWidth].
  final double? majorLineWidth;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BackgroundStyle &&
        other.dotColor == dotColor &&
        other.lineColor == lineColor &&
        other.dotRadius == dotRadius &&
        other.lineWidth == lineWidth &&
        other.majorEvery == majorEvery &&
        other.majorLineColor == majorLineColor &&
        other.majorLineWidth == majorLineWidth;
  }

  @override
  int get hashCode => Object.hash(
    dotColor,
    lineColor,
    dotRadius,
    lineWidth,
    majorEvery,
    majorLineColor,
    majorLineWidth,
  );
}

/// Paint-ready style for the [Minimap] overlay.
@immutable
class MinimapStyle {
  /// Creates a minimap style; the viewport mask defaults to fully
  /// transparent.
  const MinimapStyle({
    required this.background,
    required this.node,
    required this.viewport,
    required this.viewportWidth,
    this.mask = const Color(0x00000000),
  });

  /// Minimap surface fill; a transparent value paints nothing visible.
  final Color background;

  /// Node rect fill.
  final Color node;

  /// Viewport outline color.
  final Color viewport;

  /// Viewport outline stroke width.
  final double viewportWidth;

  /// Fill for everything outside the viewport rect; a transparent value
  /// (the default) dims nothing.
  final Color mask;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MinimapStyle &&
        other.background == background &&
        other.node == node &&
        other.viewport == viewport &&
        other.viewportWidth == viewportWidth &&
        other.mask == mask;
  }

  @override
  int get hashCode =>
      Object.hash(background, node, viewport, viewportWidth, mask);
}

/// Paint-ready style for the selection chrome (marquee + resize handles).
@immutable
class SelectionStyle {
  /// Creates a selection style for the marquee fill and its dashed outline.
  const SelectionStyle({
    required this.fill,
    required this.stroke,
    required this.strokeWidth,
    required this.dashLength,
    required this.gapLength,
  });

  /// Marquee fill.
  final Color fill;

  /// Marquee outline color.
  final Color stroke;

  /// Marquee outline stroke width.
  final double strokeWidth;

  /// Length of each drawn dash.
  final double dashLength;

  /// Length of the gap between dashes.
  final double gapLength;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SelectionStyle &&
        other.fill == fill &&
        other.stroke == stroke &&
        other.strokeWidth == strokeWidth &&
        other.dashLength == dashLength &&
        other.gapLength == gapLength;
  }

  @override
  int get hashCode =>
      Object.hash(fill, stroke, strokeWidth, dashLength, gapLength);
}

/// Paint-ready style for the 8 selection resize handles.
///
/// [fill] and [border] fall back to the node surface and the selected
/// border from [NodeStyle] when null. [size] is the square edge
/// length in flow px and drives hit testing too, so what you see is what
/// you can grab.
@immutable
class ResizeHandleStyle {
  /// Creates a resize handle style; squares default to 10px with a 1px
  /// border.
  const ResizeHandleStyle({
    this.fill,
    this.border,
    this.borderWidth = 1.0,
    this.size = 10.0,
  }) : assert(borderWidth >= 0, 'borderWidth must be >= 0'),
       assert(size > 0, 'size must be positive');

  /// Square fill; null uses the node surface fill.
  final Color? fill;

  /// Square border color; null uses the node's selected border.
  final Color? border;

  /// Border stroke width in flow px; 0 removes the border.
  final double borderWidth;

  /// Square edge length in flow px.
  final double size;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ResizeHandleStyle &&
        other.fill == fill &&
        other.border == border &&
        other.borderWidth == borderWidth &&
        other.size == size;
  }

  @override
  int get hashCode => Object.hash(fill, border, borderWidth, size);
}

/// Paint-ready style for the in-progress connection preview line.
@immutable
class ConnectionStyle {
  /// Creates a connection preview style.
  const ConnectionStyle({required this.color, required this.width});

  /// Preview line color.
  final Color color;

  /// Preview line stroke width.
  final double width;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ConnectionStyle &&
        other.color == color &&
        other.width == width;
  }

  @override
  int get hashCode => Object.hash(color, width);
}

/// Mouse cursors for each router state of the canvas pane.
///
/// The gesture router resolves one cursor per pointer state, in priority
/// order: [locked] when input is disabled, [panning] while a pan is
/// active, [connecting] while a connection drag is active, the
/// [resizeHorizontal], [resizeVertical] and corner resize cursors while
/// resizing, [handle] when a connection handle is hovered, [node] when a
/// draggable node is hovered, and [canvas] otherwise.
@immutable
class CursorStyle {
  /// Creates a cursor set; every state defaults to a system cursor.
  const CursorStyle({
    this.canvas = SystemMouseCursors.basic,
    this.node = SystemMouseCursors.move,
    this.handle = SystemMouseCursors.precise,
    this.panning = SystemMouseCursors.grabbing,
    this.connecting = SystemMouseCursors.precise,
    this.resizeHorizontal = SystemMouseCursors.resizeLeftRight,
    this.resizeVertical = SystemMouseCursors.resizeUpDown,
    this.resizeTopLeftBottomRight = SystemMouseCursors.resizeUpLeftDownRight,
    this.resizeTopRightBottomLeft = SystemMouseCursors.resizeUpRightDownLeft,
    this.locked = SystemMouseCursors.forbidden,
  });

  /// Empty pane; also the fallback for every other idle state.
  final MouseCursor canvas;

  /// Hovering a draggable node body.
  final MouseCursor node;

  /// Hovering a connection handle.
  final MouseCursor handle;

  /// While a pan drag is active.
  final MouseCursor panning;

  /// While a connection drag is active.
  final MouseCursor connecting;

  /// Active or hovered left/right resize edge.
  final MouseCursor resizeHorizontal;

  /// Active or hovered top/bottom resize edge.
  final MouseCursor resizeVertical;

  /// Active or hovered top-left/bottom-right resize corner.
  final MouseCursor resizeTopLeftBottomRight;

  /// Active or hovered top-right/bottom-left resize corner.
  final MouseCursor resizeTopRightBottomLeft;

  /// While [LatticeOptions.interactive] is false.
  final MouseCursor locked;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CursorStyle &&
        other.canvas == canvas &&
        other.node == node &&
        other.handle == handle &&
        other.panning == panning &&
        other.connecting == connecting &&
        other.resizeHorizontal == resizeHorizontal &&
        other.resizeVertical == resizeVertical &&
        other.resizeTopLeftBottomRight == resizeTopLeftBottomRight &&
        other.resizeTopRightBottomLeft == resizeTopRightBottomLeft &&
        other.locked == locked;
  }

  @override
  int get hashCode => Object.hash(
    canvas,
    node,
    handle,
    panning,
    connecting,
    resizeHorizontal,
    resizeVertical,
    resizeTopLeftBottomRight,
    resizeTopRightBottomLeft,
    locked,
  );
}

/// Complete or partial paint theme for a lattice canvas.
///
/// Every component is optional: a theme with only some components set is a
/// PARTIAL theme. [merge] applies the overlay's set components and keeps the
/// base values for every component the overlay leaves null — a partial
/// overlay never resets unset fields.
///
/// Widgets read the theme from the nearest [LatticeThemeScope]; components a
/// theme leaves unset resolve to their light values via the `resolved*`
/// getters (also the fallback when no scope is present).
@immutable
class LatticeTheme {
  /// Creates a theme; every component is optional and unset components fall
  /// back to the light default.
  const LatticeTheme({
    this.node,
    this.edge,
    this.handle,
    this.background,
    this.minimap,
    this.selection,
    this.resizeHandle,
    this.connection,
    this.label,
    this.cursor,
  });

  /// Paint for default node bodies.
  final NodeStyle? node;

  /// Paint for edge strokes.
  final EdgeStyle? edge;

  /// Paint for connection handle dots.
  final HandleStyle? handle;

  /// Paint for the background pattern.
  final BackgroundStyle? background;

  /// Paint for the minimap overlay.
  final MinimapStyle? minimap;

  /// Paint for the marquee and selection chrome.
  final SelectionStyle? selection;

  /// Paint for the resize handle squares.
  final ResizeHandleStyle? resizeHandle;

  /// Paint for the in-progress connection preview line.
  final ConnectionStyle? connection;

  /// Paint for default edge label pills.
  final EdgeLabelStyle? label;

  /// Cursors per gesture router state.
  final CursorStyle? cursor;

  /// The default light theme. Every component is defined and matches the
  /// widget fallback visuals. Values follow the default light palette
  /// (card, border, edge, handle, dot, minimap and selection tokens).
  static LatticeTheme light() => _light;

  /// The dark theme. Every component is defined. Values follow the
  /// default dark palette.
  static LatticeTheme dark() => _dark;

  static const NodeStyle _lightNode = NodeStyle(
    background: Color(0xFFFFFFFF),
    border: Color(0xFF1A192B),
    borderRadius: 3,
    selectedBorder: Color(0xFF1A192B),
    selectedBorderWidth: 1.5,
  );
  static const EdgeStyle _lightEdge = EdgeStyle();
  static const HandleStyle _lightHandle = HandleStyle(
    fill: Color(0xFF1A192B),
    border: Color(0xFFFFFFFF),
  );
  static const BackgroundStyle _lightBackground = BackgroundStyle(
    dotColor: Color(0xFF91919A),
    lineColor: Color(0xFFEEEEEE),
    dotRadius: 1.0,
  );
  static const MinimapStyle _lightMinimap = MinimapStyle(
    background: Color(0xFFFFFFFF),
    node: Color(0xFFE2E2E2),
    viewport: Color(0xFF1A192B),
    viewportWidth: 1.0,
    mask: Color(0x99F0F0F0),
  );
  static const SelectionStyle _lightSelection = SelectionStyle(
    fill: Color(0x140059DC),
    stroke: Color(0xCC0059DC),
    strokeWidth: 1.0,
    dashLength: 2.0,
    gapLength: 2.0,
  );
  static const ResizeHandleStyle _defaultResizeHandle = ResizeHandleStyle();
  static const ConnectionStyle _lightConnection = ConnectionStyle(
    color: Color(0xFFB1B1B7),
    width: 1.0,
  );
  static const EdgeLabelStyle _lightLabel = EdgeLabelStyle();
  static const CursorStyle _defaultCursor = CursorStyle();

  static const NodeStyle _darkNode = NodeStyle(
    background: Color(0xFF1E1E1E),
    border: Color(0xFF3C3C3C),
    borderRadius: 3,
    selectedBorder: Color(0xFF999999),
    selectedBorderWidth: 1.5,
  );
  static const EdgeStyle _darkEdge = EdgeStyle(
    color: Color(0xFF3E3E3E),
    selectedColor: Color(0xFF727272),
  );
  static const HandleStyle _darkHandle = HandleStyle(
    fill: Color(0xFFBEBEBE),
    border: Color(0xFF1E1E1E),
  );
  static const BackgroundStyle _darkBackground = BackgroundStyle(
    dotColor: Color(0xFF555555),
    lineColor: Color(0xFF333333),
    dotRadius: 1.0,
  );
  static const MinimapStyle _darkMinimap = MinimapStyle(
    background: Color(0xFF141414),
    node: Color(0xFF2B2B2B),
    viewport: Color(0xFF999999),
    viewportWidth: 1.0,
    mask: Color(0x99000000),
  );
  static const SelectionStyle _darkSelection = SelectionStyle(
    fill: Color(0x14C8C8DC),
    stroke: Color(0xCCC8C8DC),
    strokeWidth: 1.0,
    dashLength: 2.0,
    gapLength: 2.0,
  );
  static const ConnectionStyle _darkConnection = ConnectionStyle(
    color: Color(0xFFB1B1B7),
    width: 1.0,
  );
  static const EdgeLabelStyle _darkLabel = EdgeLabelStyle(
    textStyle: TextStyle(color: Color(0xFFF8F8F8), fontSize: 12),
    background: Color(0xFF1E1E1E),
    border: Color(0xFF3C3C3C),
  );

  static const LatticeTheme _light = LatticeTheme(
    node: _lightNode,
    edge: _lightEdge,
    handle: _lightHandle,
    background: _lightBackground,
    minimap: _lightMinimap,
    selection: _lightSelection,
    resizeHandle: _defaultResizeHandle,
    connection: _lightConnection,
    label: _lightLabel,
    cursor: _defaultCursor,
  );

  static const LatticeTheme _dark = LatticeTheme(
    node: _darkNode,
    edge: _darkEdge,
    handle: _darkHandle,
    background: _darkBackground,
    minimap: _darkMinimap,
    selection: _darkSelection,
    resizeHandle: _defaultResizeHandle,
    connection: _darkConnection,
    label: _darkLabel,
    cursor: _defaultCursor,
  );

  /// This theme with [overlay]'s set components applied. Null [overlay]
  /// returns this theme; null overlay fields keep the base value.
  LatticeTheme merge(LatticeTheme? overlay) {
    if (overlay == null) return this;
    return LatticeTheme(
      node: overlay.node ?? node,
      edge: overlay.edge ?? edge,
      handle: overlay.handle ?? handle,
      background: overlay.background ?? background,
      minimap: overlay.minimap ?? minimap,
      selection: overlay.selection ?? selection,
      resizeHandle: overlay.resizeHandle ?? resizeHandle,
      connection: overlay.connection ?? connection,
      label: overlay.label ?? label,
      cursor: overlay.cursor ?? cursor,
    );
  }

  /// [node] resolved against the light default when unset.
  NodeStyle get resolvedNode => node ?? _lightNode;

  /// [edge] resolved against the light default when unset.
  EdgeStyle get resolvedEdge => edge ?? _lightEdge;

  /// [handle] resolved against the light default when unset.
  HandleStyle get resolvedHandle => handle ?? _lightHandle;

  /// [background] resolved against the light default when unset.
  BackgroundStyle get resolvedBackground => background ?? _lightBackground;

  /// [minimap] resolved against the light default when unset.
  MinimapStyle get resolvedMinimap => minimap ?? _lightMinimap;

  /// [selection] resolved against the light default when unset.
  SelectionStyle get resolvedSelection => selection ?? _lightSelection;

  /// [resizeHandle] resolved against the default style when unset.
  ResizeHandleStyle get resolvedResizeHandle =>
      resizeHandle ?? _defaultResizeHandle;

  /// [connection] resolved against the light default when unset.
  ConnectionStyle get resolvedConnection => connection ?? _lightConnection;

  /// [label] resolved against the light default when unset.
  EdgeLabelStyle get resolvedLabel => label ?? _lightLabel;

  /// [cursor] resolved against the default cursors when unset.
  CursorStyle get resolvedCursor => cursor ?? _defaultCursor;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LatticeTheme &&
        other.node == node &&
        other.edge == edge &&
        other.handle == handle &&
        other.background == background &&
        other.minimap == minimap &&
        other.selection == selection &&
        other.resizeHandle == resizeHandle &&
        other.connection == connection &&
        other.label == label &&
        other.cursor == cursor;
  }

  @override
  int get hashCode => Object.hash(
    node,
    edge,
    handle,
    background,
    minimap,
    selection,
    resizeHandle,
    connection,
    label,
    cursor,
  );
}

/// Exposes a [LatticeTheme] to the canvas subtree.
///
/// [LatticeCanvas] provides the scope around every layer; widgets read it
/// through [maybeOf] so they can be mounted standalone (tests, custom hosts)
/// with a light-theme fallback.
class LatticeThemeScope extends InheritedWidget {
  /// Creates a scope exposing [theme] to the subtree.
  const LatticeThemeScope({
    super.key,
    required this.theme,
    required super.child,
  });

  /// Theme every descendant layer resolves its paint from.
  final LatticeTheme theme;

  /// Returns the nearest theme, asserting in debug builds when no
  /// [LatticeThemeScope] is present. Prefer [maybeOf] for fallback support.
  static LatticeTheme of(BuildContext context) {
    final LatticeThemeScope? scope = context
        .dependOnInheritedWidgetOfExactType<LatticeThemeScope>();
    assert(
      scope != null,
      'LatticeThemeScope.of() called outside a LatticeThemeScope subtree. '
      'Place the caller under a LatticeCanvas or use maybeOf() for the '
      'light-theme fallback.',
    );
    return scope!.theme;
  }

  /// Returns the nearest theme, or null when no scope is present.
  static LatticeTheme? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<LatticeThemeScope>()
        ?.theme;
  }

  @override
  bool updateShouldNotify(LatticeThemeScope oldWidget) =>
      theme != oldWidget.theme;
}
