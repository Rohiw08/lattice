# Changelog

## 0.6.0 — 2026-11-27

- Public API naming: entry points keep the `Lattice` prefix (`LatticeCanvas`,
  `LatticeController`, `LatticeScope`, `LatticeTheme`, `LatticeShortcuts`,
  `LatticeOptions`, `LatticeCallbacks`, and every `lattice…Provider`); all
  other exported types use plain names (`Node`, `Edge`, `Handle`,
  `Document`, `Panel`, `Minimap`, …).
- Custom connection rules: `LatticeOptions.connectionValidator`
  (`ConnectionValidator`) runs after every structural check passes
  and returns `null` to allow or a reason string to deny. Denials cancel
  silently — no edge, no history — and fire
  `LatticeCallbacks.onConnectionRejected` with a
  `ConnectionRejected` payload (`source`, `target`, `reason`,
  orientation already resolved). Structural failures never reach the
  validator; `endConnect` and `endReconnect` both honor it.
- Graph utilities: `LatticeController.orphanNodes` (nodes with no
  incident edges), `hasCycles` / `findCycles()` (Tarjan SCCs, self-loops
  included), and `deleteAllConnectionsForNode(nodeId)` (one undoable
  step, fires `onEdgesRemoved`, returns the removed count). All
  visibility-independent: hidden nodes and edges participate.
- `LatticeController.portWorldPosition(nodeId, handleId)` returns the
  flow-space handle center (explicit and synthesized handles, parent
  offsets included) or `null` for unknown nodes/handles.
- Editor verbs: `setNodesHidden(ids, hidden:)` for hide/show, and
  `bringNodesToFront` / `sendNodesToBack` / `bringNodesForward` /
  `sendNodesBackward` for z-order (groups move as a block; one undoable
  step each; no-op when the order is unchanged).
- `Node.locked` (serialized): a pinned node still selects and
  taps, but drag, resize, connect, arrow-key nudge, and deletion are
  blocked.

## 0.5.0 — 2026-11-27

- Controller selection verbs: `isNodeSelected`, `isEdgeSelected`,
  `toggleNodeSelection`, `toggleEdgeSelection`, `invertSelection`,
  `selectAllConnections`, `selectByType`, and `selectNodesWhere` — all
  visibility-aware and notification-silent on no-ops.
- Controller camera verbs: `fitSelectedNodes`, `centerOnNode`,
  `centerOnSelection`, and `resetViewport` (optional zoom targets),
  respecting `minZoom`/`maxZoom`, the session lock, and
  `LatticeOptions.interactive`.
- Viewport and spatial queries: `visibleFlowBounds`, `isPointVisible`,
  `isRectVisible`, `nodesInRect`, `nodeAt`, `edgesInBounds`, and `edgeAt`.
  Point/reach queries run in flow space against painted edge geometry;
  hidden elements are excluded, and `nodeAt`/`edgeAt` also target
  `selectable: false` elements.
- `LatticeOptions.autoPanEdgePadding` configures the auto-pan activation
  band in screen px (default 40).
- `ResizeHandleStyle` (`fill`, `border`, `borderWidth`, `size`)
  themes the 8 resize handles; the square size drives hit testing too, so
  larger handles are easier to grab.
- Grid styling: `BackgroundStyle.lineWidth` plus major/minor grid
  lines via `majorEvery`, `majorLineColor`, and `majorLineWidth`. Majority
  follows the flow-lattice index, so majors stay anchored to the flow
  while panning; past the screen-spacing clamp majors drop to minor.
  `Background` exposes matching per-instance overrides.
- `Document.metadata` carries an opaque JSON-safe document payload
  and serializes with the document (node-data codecs never touch it).
  `LatticeController.updateMetadata` replaces it without pushing history.

## 0.4.0 — 2026-11-27

- Touch pinch: two touch pointers pan by centroid movement and zoom by
  finger-span ratio about the centroid, clamped to `minZoom`/`maxZoom` and
  anchored under the initial focal point. `LatticeOptions.pinchToZoom`
  (default `true`) disables it; pinch respects the session lock and
  `NoPan`. Two-finger pan no longer double-applies per-finger
  deltas.
- Content-sized nodes (`Node.autoSize`),
  `NoWheel`/`NoPan`/`NoDrag` input opt-outs,
  snap-to-grid (`snapToGrid`, `snapGrid`), and auto-pan during node drags,
  connections, and marquee selection (`autoPanOnNodeDrag`,
  `autoPanOnConnect`, `autoPanOnSelection`, `autoPanSpeed`).
- `autoSize` nodes measure their body after layout and store the size in
  the document without a history entry; a user resize pins the size and
  clears the flag for that node.
- Per-edge style overrides: `Edge.color`, `width`, `dash`,
  `labelColor`, and `labelBackground` serialize with the document and
  fall back to the theme stroke (including selection variants).
- Static edges paint as one merged multi-contour path per resolved
  stroke, so camera frames issue one `drawPath` per stroke instead of one
  per edge; dashed, animated, and custom edges keep per-edge paths.
- Dashed edge splits are cached per (path, dash pattern) in the edge
  layer state, so repaints and equal rebuilds reuse the dotted geometry
  instead of re-segmenting the path.
- Camera ticks no longer re-record the scene: the transformed content is
  isolated in a `RepaintBoundary`, so pan/zoom rewrites the transform
  layer's matrix and replays the retained picture instead of rerunning
  layer builds and widget paint.
- Custom edge components via `LatticeCanvas.edgeBuilders`: types map to
  an `EdgeBuilder` that receives an edge-local
  `EdgeGeometry`; builder-owned types skip the painter and default
  label pill while the rest of the document stays batched.
- Custom handle visuals via `LatticeCanvas.handleBuilder`
  (`HandleBuilder`); hit testing stays geometric.
- `BackgroundPattern.cross` background variant, and
  `Controls` visibility flags (`showUndo`, `showRedo`, `showZoom`,
  `showFitView`, `showInteractive`) that mount nothing when false.
- Per-instance `Background` overrides (`dotColor`, `lineColor`,
  `dotRadius`) that fall back to the theme.
- `Edge.markerColor` isolates arrow colors from the stroke color;
  it serializes and both `markerStart` and `markerEnd` honor it.
- `LatticeCanvas.connectionLineBuilder` replaces the painted connection
  preview with a widget inside the camera transform, receiving a
  flow-space `ConnectionLine` (`path`, anchors, normals, bounds).
- `Minimap` customization: `maskColor` (defaulting to the new
  `MinimapStyle.mask`), `nodeBuilder` (`MinimapNodeBuilder`)
  replacing painted node rects with widgets, `pannable`/`zoomable` input
  flags with `zoomStep` wheel zoom about the pointer, and `onNodeTap`
  (taps without a callback, or on empty space, center the camera).
- `NodeToolbar` / `EdgeToolbar` overlay toolbars anchored
  to live canvas geometry: selection-driven by default, explicit
  `nodeId`/`nodeIds`/`edgeId`/`edgeIds` pinning, `position`, `align`,
  `offset`, `isVisible`, per-frame drag/resize tracking, and
  hit-transparent empty areas.
- Pointer callbacks: `LatticeCallbacks.onDoubleTap` fires on the second
  primary tap within 300 ms and 20 px of the previous tap on the same
  pane/node/edge, after that tap's selection update (single taps stay
  immediate). `LatticeCallbacks.onContextMenu` fires when the secondary
  button is released within 3 px of the press; a secondary drag still
  pans and pan-blocked regions stay silent. Both deliver a
  `TapDetails` (target, node/handle/edge ids, global, pane-local,
  and flow positions) and never mutate the selection; menus can target
  `selectable: false` edges that taps skip.
- Cursor theming: `LatticeTheme.cursor` (`CursorStyle`) maps every
  pointer state to a `MouseCursor` — locked, panning, connecting, active
  or hovered resize direction, handle hover, draggable node, and canvas —
  defaulting to platform system cursors.

## 0.3.0

- Full support for edge markers, animated edges, default edge labels, node
  extents, `expandParent`, drag handles, and focusable nodes.
- Breaking: `Node.extent` is now `NodeExtent`
  (`ParentExtent` / `CoordinateExtent`) instead of a dead
  `Rect?` field.
- Cleanup: shared internal helpers, incremental spatial sync owned by the
  index, minimap camera-tick rebuild fix, package imports enforced.
- Rewrote the library around an immutable `Document`, a
  controller-owned Riverpod session, and the frozen `Lattice*` public API
  in `lib/lattice.dart`. Earlier changelog entries describing the
  pre-rewrite API were removed with that API.
- Rendering: matrix-first camera with settle-based culling, a spatial
  index, virtualized node/edge/label layers, incremental edge path cache,
  and stable per-id shells.
- Editing: tap and marquee selection, multi-node drag, resize handles,
  drag-to-connect with validation, reconnect verbs, undo/redo, clipboard
  (copy/cut/paste/duplicate), session lock, and opt-in keyboard shortcuts.
- Overlays: background patterns, zoom/fit/lock controls, minimap,
  positioned panels, and a screen-reader live region.
- Theming: `LatticeTheme` light/dark bundles with per-component styles and
  component-level merging.
- Serialization: manual node/edge/document JSON with optional node-data
  codecs.
- Docs: README, ARCHITECTURE, PERFORMANCE, THEMING, and TYPING rewritten
  for the current API.

