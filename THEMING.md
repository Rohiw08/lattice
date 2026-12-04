# Theming

The canvas paints built-in chrome from a `LatticeTheme` bundle. Node
*bodies* are your widgets, so they style themselves with the `selected`
flag and your app's own `Theme`/design tokens.

## Applying a theme

```dart
LatticeCanvas(
  controller: controller,
  theme: LatticeTheme.dark(), // default: LatticeTheme.light()
)
```

`LatticeTheme.light()` and `LatticeTheme.dark()` are complete presets.
A `LatticeTheme` may also be partial: unset components resolve to the
light preset through `resolved*` getters. Overlay components with
`merge`:

```dart
final theme = LatticeTheme.light().merge(
  const LatticeTheme(
    edge: EdgeStyle(
      color: Color(0xFFEA580C),
      width: 2.0,
      selectedColor: Color(0xFF2563EB),
      selectedWidth: 3.0,
    ),
  ),
);
```

`merge` is component-level: an overlay component replaces the base
component wholesale, so construct the full style you want.

## Components

| Component | Fields | Used by |
|---|---|---|
| `NodeStyle` | `background`, `border`, `borderWidth`, `borderRadius`, `selectedBorder`, `selectedBorderWidth` | Default node bodies |
| `EdgeStyle` | `color`, `width`, `selectedColor`, `selectedWidth` | Edge layer (per-edge `color`/`width`/`dash` on `Edge` override it) |
| `EdgeLabelStyle` | `textStyle`, `background`, `border`, `borderRadius`, `padding` | Default edge labels (edges without a label builder) |
| `HandleStyle` | `fill`, `border`, `size` (dot diameter) | Connection handles |
| `BackgroundStyle` | `dotColor`, `lineColor`, `dotRadius`, `lineWidth`, `majorEvery`, `majorLineColor`, `majorLineWidth` | `Background` |
| `MinimapStyle` | `background`, `node`, `viewport`, `viewportWidth`, `mask` | `Minimap` |
| `SelectionStyle` | `fill`, `stroke`, `strokeWidth`, `dashLength`, `gapLength` | Marquee rectangle |
| `ResizeHandleStyle` | `fill`, `border`, `borderWidth`, `size` | Resize-handle squares (the `size` drives hit testing too) |
| `ConnectionStyle` | `color`, `width` | In-progress connection/reconnect preview |
| `CursorStyle` | `canvas`, `node`, `handle`, `panning`, `connecting`, `resizeHorizontal`, `resizeVertical`, `resizeTopLeftBottomRight`, `resizeTopRightBottomLeft`, `locked` | Gesture router hover cursors |

Notes:

- **Handles** paint a themed dot inset in a hit area of at least 20px per
  axis. Hovering uses the node style's `selectedBorder` as the accent.
- **Resize handles** come from `ResizeHandleStyle`: `fill` and
  `border` fall back to the node style's `background` and
  `selectedBorder`, `borderWidth: 0` paints no border, and `size` (10px
  default) drives both the painted square and its hit box — what you see
  is what you can grab.
- **Minimap** node fills come from `MinimapStyle.node`. Pass
  `nodeColor` / `nodeStrokeColor` callbacks to `Minimap` to tint
  nodes per element; a stroke callback paints a 2px outline. A
  `nodeBuilder` replaces the painted rects with widgets entirely. The
  area outside the viewport dims with `MinimapStyle.mask`
  (light `0x99F0F0F0`, dark `0x99000000`); `maskColor` overrides it per
  instance.
- **Selection** also uses the node style's `selectedBorder` for the
  selected node body border (via the default body) and for hover accents.
- **Focus ring** — a focused node paints a 2px outline in the node
  style's `selectedBorder`, the same accent as selection; the width is
  structural.
- **Edge labels** — edges with a `label` and no `EdgeLabelBuilder`
  render the default pill from `EdgeLabelStyle`. A custom builder
  replaces the pill entirely and styles itself.
- **Background patterns** are `BackgroundPattern.dots`, `.cross`,
  `.lines`, or `.none`; the pattern choice is a widget argument. Colors
  and dot radius come from `BackgroundStyle`, with per-instance
  overrides.
- **Grid lines** paint at `lineWidth`; with `majorEvery > 0` every Nth
  flow-lattice line uses `majorLineColor` (falls back to `lineColor`) at
  `majorLineWidth` (falls back to `lineWidth`). Majority is keyed to the
  flow line index, so majors stay anchored while panning; past the
  8–96px screen-spacing clamp the pattern drops majors and paints
  uniform minor lines.
- **Dashes** on the marquee derive from `SelectionStyle`; animated
  edges march a structural 5px dash / 5px gap at 10px per 500ms and are
  not themed. Static edges paint solid unless the edge carries its own
  `dash` pattern (e.g. `<double>[6, 3]`); odd-length patterns pair up per
  the SVG dasharray rule, and animated edges ignore the pattern.
- **Cursors** come from `CursorStyle`, resolved in priority order:
  locked, panning, connecting, resize (active, then hovered direction),
  handle, draggable node, canvas default.
- **Minimap** size (180px default) and panel margins are structural
  constants.

## Node bodies

A `NodeBuilder` receives `(context, node, selected)`:

```dart
Widget processNode(BuildContext context, Node node, bool selected) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    decoration: BoxDecoration(
      color: scheme.surface,
      border: Border.all(
        color: selected ? scheme.primary : scheme.outline,
        width: selected ? 2 : 1,
      ),
      borderRadius: BorderRadius.circular(8),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Center(child: Text(node.id)),
  );
}
```

The shell gives the body tight constraints equal to the node rect, so the
body only needs to fill it (`Container`/`DecoratedBox`/`Center`). The
exception is an `autoSize` node with no children: its body lays out
loose so it can choose its intrinsic size, which the shell measures and
writes back after the frame. Resize still wins — a node the user has
just resized keeps that size until measurement replaces it.

## Scope

`LatticeCanvas` wraps its subtree in an internal theme scope; every
built-in layer resolves the nearest theme with a light fallback when
mounted standalone. Custom overlays outside the canvas subtree do not
inherit the lattice theme — pass your own colors or read your app theme.
