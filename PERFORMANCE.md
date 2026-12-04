# Performance

How the hot paths are designed and which invariants keep them fast.
Architecture and state flow live in [ARCHITECTURE.md](ARCHITECTURE.md).

## Design in one paragraph

The document is immutable and committed only on gesture end. Live geometry
(drag positions, resize sizes, connection previews, marquee) lives in
`latticeDragProvider` and is read by the layers that need it. The camera is
a `Matrix4` written per pan/zoom tick; only the small camera consumers
(background, minimap viewport, toolbar anchors) rebuild on a tick. The
canvas wraps the content in a single `Transform`, and the content layers
rebuild from document/drag state and coalesced counters instead of the
matrix. Visibility is resolved by a spatial index when the camera settles
or the structure changes, and the node/edge layers mount only the visible
ids. Edge paths are cached incrementally keyed by endpoint geometry.

## Invariants

1. **Camera ticks rebuild no content layers.**
   `latticeCameraProvider` is mounted once in `LatticeCanvas`'s `Consumer`;
   the edge and label layers rebuild from the post-frame paint-version and
   viewport-revision counters, node shells from their document records, and
   the interaction overlay from drag state. Only the background, the
   minimap viewport rect, and toolbar anchoring watch the matrix, in their
   own subtrees. The transformed content sits in a `RepaintBoundary`,
   so a pan or zoom tick rewrites the transform layer's matrix and replays
   the retained picture — it neither runs the cull/path-cache passes nor
   re-records widget paint per tick.
2. **Culling resolves on settle, resize, or structural change — never per
   tick.**
   `LatticeCullController` refreshes on document/selection changes, drag
   session start/end, pane-size changes, and the camera `settled` stream.
   The drag listener watches only `(ids, isActive)`, so per-frame drag
   updates do not re-run the query. Selected ids and active drag ids are
   always kept visible; `hidden == true` nodes are always excluded.
3. **Culled-away widgets do not exist.**
   `LatticeNodeLayer` builds a `Stack` for the culled id set only. Shell
   instances are cached by id, so a cull swap never recreates unchanged
   shells. Each shell watches its own document record, its selection flag,
   and the live positions/sizes of its ancestor chain — a dragged parent
   does not rebuild unrelated shells.
4. **The edge path cache is incremental.**
   `EdgePathCache.syncTo` treats an identical node map as a fast path and
   otherwise recomputes only edges whose endpoints moved, reusing cached
   keys, paths, and bounds. Hidden edges, hidden endpoints, and dangling
   endpoints are pruned from the cache. During a drag, live node geometry
   is overlaid without writing the document, and the edge being reconnected
   is skipped by the edge and label layers.
5. **Paint-version bumps are batched.**
   When the edge cache recomputes, the layer schedules one post-frame
   `latticeEdgePaintVersionProvider` bump; repeated builds before the
   callback runs schedule nothing further. Edge and label layers rebuild
   from that counter, not from the camera.
6. **Spatial index work is proportional to change.**
   `LatticeSpatialIndex` uses a 256px canQuery grid. The cull and controller
   hit indexes rebuild fully only when the node key set changes; otherwise
   they apply `moveNode` deltas. Visibility queries use direct rect math on
   index hits, avoiding full-map copies per candidate.
7. **The minimap mounts zero node widgets by default.**
   `Minimap` paints the union of node rects and the viewport
   (mask bands + outline) in two `CustomPaint` passes (one `drawRect` per
   node), and pans/zooms by writing the camera only. A `nodeBuilder`
   opts into one widget per visible node instead of the painted rects.
8. **No-op camera writes are free.**
   `setViewport`/`panBy`/`zoomBy` return early on equal or zero deltas, so
   mount-time initialization does not arm a settle timer or emit extra
   events.
9. **Overlays are above the transform.**
   Backgrounds paint below the camera-transformed content; all other
   overlays are siblings above the gesture router, so they add no transform
   work and receive their own hit testing. Toolbars fill the pane but are
   hit-transparent outside their child and rebuild only on target/camera
   changes, reusing `FractionalTranslation` instead of a second layout
   pass.
10. **Static edge draw calls scale with distinct strokes, not edges.**
    At layer build, dash-free edges that resolve to the same
    `LatticeEdgeStroke` merge into one multi-contour path, so a default
    document paints its whole edge set with one `drawPath` call and camera
    frames stay O(strokes). Dashed edges get their dotted split computed
    once per (unchanged path, unchanged dash pattern) and cached in the
    layer state, so repaints and equal rebuilds reuse the split instead of
    re-segmenting the path. Animated edges keep their per-edge phase paint,
    and markers keep per-edge geometry.

## What the tests pin

| Contract | Test |
|---|---|
| Camera pans do not rebuild the node layer (2500 nodes) | `test/render/node_layer_test.dart` |
| Camera ticks do not repaint node bodies; document changes still do | `test/canvas/lattice_canvas_test.dart` |
| Cull recalculates on settle, resize, and structural changes | `test/canvas/lattice_cull_test.dart` |
| Minimap renders 2500 nodes with zero node shells | `test/render/minimap_background_test.dart` |
| Minimap camera ticks reuse the node painter; wheel zoom writes camera only | `test/render/minimap_custom_test.dart` |
| Toolbars follow live drag geometry and leave empty areas hit-transparent | `test/ui/node_toolbar_test.dart` |
| Edge cache recomputes only connected edges | `test/render/edge_paths_test.dart` |
| Edge layer repaints from paint version, not camera | `test/render/edge_layer_test.dart` |
| Default edges paint as one batched path per stroke | `test/render/edge_layer_test.dart` |
| Dashed splits are cached across paints and equal rebuilds | `test/render/edge_layer_test.dart` |

## Verifying changes

Every invariant above is pinned by a widget test (see the table). The
suite asserts structural contracts — rebuild counts, cull timing, cache
reuse, and draw call batching — rather than wall-clock numbers, so it
stays stable on CI.

```bash
flutter test
```
