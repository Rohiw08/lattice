# Architecture

How `lattice` is organized and the rules that keep it consistent. Hot-path
details live in [PERFORMANCE.md](PERFORMANCE.md).

## 1. Layout

```
lib/lattice.dart            frozen public barrel (show-list)
lib/src/lattice_src.dart    internal barrel for src-to-src imports
lib/src/internal/           shared tiny helpers: ancestry, equality,
                            JSON geometry codecs
lib/src/canvas/             controller, camera, options, theme, culling,
                            spatial index, gesture router, tap details,
                            input blockers, canvas widget
lib/src/document/           immutable document, node/edge/handle models,
                            layout math, selection, history, clipboard,
                            connection validation, graph analysis,
                            session providers
lib/src/render/             node/edge/label layers, edge path cache,
                            interaction overlay, resizer, minimap, background
lib/src/ui/                 controls, panels, node/edge toolbars,
                            keyboard shortcuts, live region
```

Dependency direction: `render`/`ui` read `document` + `canvas`; `canvas`
orchestrates; `document` is pure data and math with no widget knowledge.
All intra-package imports are `package:lattice/src/...` — never relative,
never through the public barrel (cycle risk), never from `lib/src/` to
`lib/lattice.dart`.

## 2. State model

- **Document** (`Document`) is immutable: node/edge maps, z-order,
  a saved `viewport` value, and an opaque `metadata` payload. Document
  verbs in `LatticeController` record their pre-image in
  `LatticeHistoryController`, replace the provider state once, and notify
  listeners once. Exceptions are history-free by design: `load`,
  `setNodes`, `setEdges` reset history; `updateMetadata`, `saveViewport`,
  and `applyMeasuredSize` (auto-size measurement) replace without a push,
  so undo never restores them.
- **Session state** lives in Riverpod providers on the controller's own
  `ProviderContainer` (one container per canvas):
  - `latticeDocumentProvider` — the committed document
  - `latticeSelectionProvider` — node/edge id sets
  - `latticeDragProvider` — drag, resize, connect, reconnect, and marquee
    session state, including live positions/sizes
  - `latticeCameraProvider` — the flow→screen `Matrix4`;
    `latticeViewportRevisionProvider` coalesces camera writes post-frame
    for consumers that need the settled viewport
  - `latticeCullProvider` — the visible node id set;
    `latticeEdgePaintVersionProvider` coalesces geometry bumps for the
    edge layer
  - `latticeLockProvider`, `latticeHoverProvider`, pane size, and derived
    node/edge/connection views (`latticeNodesProvider`, ...)
- **Camera is matrix-first.** `LatticeCameraController` writes the matrix
  and derives `ViewportValue`; it never touches the document.
  Verbatim pan/zoom goes through `panBy`/`zoomBy`; explicit viewports go
  through `setViewport`.
- **Panels read, controller verbs write.** Widgets never mutate document
  or session providers directly; they call controller methods. Provider
  writes are never made during `build` (the canvas defers the pane-size
  publish and the edge paint-version bump to a post-frame callback).

## 3. Rendering pipeline

`LatticeCanvas` mounts:

```
UncontrolledProviderScope
  LatticeThemeScope
    LatticeScope
      LayoutBuilder -> ClipRect
        Stack
          backgrounds (Background)
          LatticeGestureRouter
            Consumer(camera) -> Transform(matrix)
              RepaintBoundary
                Stack
                  LatticeEdgeLayer
                  LatticeEdgeLabelLayer
                  LatticeNodeLayer
                  LatticeInteractionOverlay
          foreground overlays
```

- Geometry flows through `Transform(matrix)`; layers paint in flow
  coordinates sized to the pane (`SizedBox.expand`), so no layer needs
  per-tick screen math. The transformed Stack sits in a
  `RepaintBoundary`, so a camera tick rewrites the transform layer's
  matrix and replays the retained picture instead of re-recording the
  scene in Dart.
- **Node layer** watches the cull set plus the node map (for z-order
  sorting); each node shell watches its own document record, its ancestor
  records, its own selection flag, and ancestor live positions/sizes.
  Shell instances are cached by id, so camera ticks rebuild nothing.
  `autoSize` shells lay the body out loose (no children, no live size),
  measure it post-frame, and write the size back through
  `controller.applyMeasuredSize` (history-free, paused during a live
  drag/resize).
- **Edge layer** owns an `EdgePathCache`, syncs it incrementally to the
  document, and paints only edges whose cached bounds intersect the
  visible flow rect. It watches the coalesced paint-version and
  viewport-revision counters instead of the camera matrix. Per-edge styles resolve once per layer build into
  one `LatticeEdgeStroke` (color, width, dash) per edge; `Paint`s are
  cached per distinct stroke, and dash-free edges sharing a stroke merge
  into one multi-contour path, so a default document paints its whole edge
  set with one configured paint and one `drawPath` call per frame. Dashed
  edges keep per-edge paths whose dotted splits are cached in the layer
  state keyed by (path, dash pattern), so repaints and equal rebuilds
  reuse the split.
- **Custom edge layer** renders types mapped in `edgeBuilders` as widgets:
  the painter and the label layer skip those types, and each instance
  mounts in a `Positioned` spanning the cached bounds with an edge-local
  `EdgeGeometry` (shifted path and anchors, endpoint normals,
  flow-space bounds).
- **Edge label layer** mounts one stable shell per visible labeled edge;
  labels are anchored at the midpoint of the two handle anchors.
- **Node shells** mount `handleBuilder` visuals inside the standard
  geometric hit box; hit testing never consults the widget, so connect
  behavior is unchanged.
- **Background** paints `dots`, `cross`, `lines`, or nothing in screen
  space from the camera matrix (spacing clamped to 8..96 screen px); it
  watches only the camera provider.
- **Interaction overlay** paints the marquee and connection preview inside
  the camera transform and ignores pointers; the gesture router owns input.
  With `connectionLineBuilder` the preview line becomes a host widget
  (mounted in the same transform, receiving the flow-space
  `ConnectionLine`) and the painter stops drawing the line.
- **Minimap** nests two `Consumer`s: the outer watches the node set and
  builds the node painter once per document change; the inner watches the
  camera matrix and pane size, so camera ticks rebuild only the viewport
  rect and reuse the identical node painter. The viewport painter dims the
  outside with the mask (four clamped rect bands, no `Path` allocation on
  the tick path) and then strokes the outline. With
  `nodeBuilder` the outer painter keeps only the surface fill and the
  outer `Consumer` mounts one `Positioned` widget per visible node at its
  scaled rect; wheel/tap/drag input writes the camera matrix only.
- **Toolbars** (`NodeToolbar` / `EdgeToolbar`) render in the
  foreground overlay stack as a pane-filling `Stack` whose only child is a
  `Positioned` + `FractionalTranslation`: alignment uses the child's own
  measured size without a second layout pass, and the empty overlay area
  is hit-transparent, so the gesture router below still receives events.
  Anchors are computed in screen space from `Transform(matrix)` of the
  union of target rects (nodes, with live drag/resize overrides and
  ancestor chains) or resolved edge midpoints; rebuilds watch the target
  providers plus the camera, never the document writers.

## 4. Input and hit testing

`LatticeGestureRouter` converts every pointer to flow coordinates through
`screenToFlow` and asks the controller for hits:

1. resize handles of the single selected resizable node,
2. connect handles of the topmost connectable node,
3. node body (`nodeIdAtScreen`, spatial-index backed),
4. edge hit test (`latticeDistanceToPath` within a tolerance),
5. otherwise pan or marquee.

Session verbs (`beginNodeDrag`/`updateNodeDrag`, `beginResize`/`update...`,
`beginConnect`/`endConnect`, marquee) are gated by
`controller.gesturesEnabled` (`!isLocked && options.interactive`). Live
geometry stays in `latticeDragProvider` until the gesture ends; commit
verbs then write one history entry and one document replace.

Two-finger touch gestures are raw pointer tracking, not a scale
recognizer, so they never enter the gesture arena. The router records the
screen position of each pointer; while a touch pair is down it derives the
viewport absolutely from the pinch start (start zoom, start span, and the
flow point under the start centroid): the centroid drives pan, the
span ratio drives zoom, and clamping to `minZoom`/`maxZoom` cannot
accumulate drift. Only the camera matrix is written — no document or
layer state. `pinchToZoom: false` falls back to the per-pointer delta
pan.

Input opt-outs (`NoWheel`/`NoPan`/`NoDrag`) register
their `RenderBox` in `LatticeInputBlockerRegistry`; the router consults the
registry at pointer time with screen-space box membership, so wheel zoom,
secondary/two-finger gestures, and drags are skipped exactly where a
subtree opted out. Node drags keep pre-threshold travel and apply the total
displacement from the press; with `snapToGrid`, drags share one grid
residual across the selection and resize snaps only the moving edges.

Auto-pan is a frame ticker owned by the router. It runs for the lifetime
of an armed node drag, connect, or marquee session (each gated by its own
option), pans the camera while the pointer rests in the
`autoPanEdgePadding`-deep pane-edge band (40 screen px by default;
`autoPanSpeed` is px per 60 fps frame), and re-anchors the session: node drags shift the live position by
the inverse camera delta, marquee and connection free ends are re-projected
to the pointer in the new flow space. Speed scales with band depth and is
frame-time weighted, so it is refresh-rate independent.

## 5. Invariants

- **Public surface is frozen.** `lib/lattice.dart` re-exports a `show`
  subset of the internal barrel; `test/public_api_test.dart` pins the
  exact set. API changes are proposed separately from behavior fixes.
- **One controller, one canvas.** Mounting a second `LatticeCanvas` on an
  attached controller throws `StateError`; `dispose` detaches.
- **Geometry stays in Dart.** Hit testing, edge paths, viewport math, and
  resize clamping are deterministic library code.
- **Serialization round-trips.** Models have manual `toJson`/`fromJson`
  (no codegen); nullable fields use a sentinel `copyWith` so `null` can
  clear values.
- **`null == stop`** for inactive conditional branches.
- **Theme is paint-only.** `LatticeTheme` carries colors, widths, radii,
  dash lengths, and paint sizes (handle dot diameter, resize square
  `size`). The resize square's themed `size` drives its hit box too, so
  what you see is what you can grab; the connection-handle touch target
  stays a structural 20px-per-axis minimum. The minimap `size` is a
  widget argument, not theme.

## 6. Tests

Tests are white-box widget and unit suites organized by subsystem under
`test/canvas/`, `test/document/`, `test/render/`, `test/interaction/`,
`test/ui/`, and `test/internal/`. `test/public_api_test.dart` pins the
frozen barrel and `test/dependency_closure_test.dart` bans stray
implementation dependencies. Tests may import `package:lattice/src/...`
for white-box coverage.
