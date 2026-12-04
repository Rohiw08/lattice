# lattice

[![CI](https://github.com/Rohiw08/lattice/actions/workflows/ci.yml/badge.svg)](https://github.com/Rohiw08/lattice/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A Flutter node-based canvas library for flow editors, diagram tools, and
visual programming surfaces. Built around an immutable document, a
controller-owned Riverpod session, and matrix-first camera and rendering
layers tuned for large graphs.

## Install

```bash
flutter pub add lattice
```

```dart
import 'package:lattice/lattice.dart';
```

Requires Flutter and `flutter_riverpod` (the canvas mounts an
`UncontrolledProviderScope` on the controller's container).

## Quick start

```dart
final controller = LatticeController(
  initialNodes: const <Node>[
    Node(id: 'a', type: 'process', position: Offset(80, 120)),
    Node(id: 'b', type: 'process', position: Offset(360, 120)),
  ],
  initialEdges: const <Edge>[
    Edge(
      id: 'e1',
      source: Endpoint(nodeId: 'a'),
      target: Endpoint(nodeId: 'b'),
    ),
  ],
  options: const LatticeOptions(fitViewOnInit: true),
);

LatticeCanvas(
  controller: controller,
  nodeBuilders: <String, NodeBuilder>{
    'process': (context, node, selected) => YourNodeBody(node, selected),
  },
  overlays: const <Widget>[
    Background(),
    Panel(
      position: PanelPosition.bottomLeft,
      child: Controls(),
    ),
    Panel(
      position: PanelPosition.bottomRight,
      child: Minimap(),
    ),
  ],
);
```

Dispose the controller with the widget that owns it. One controller mounts
one canvas at a time.

## Features

- **Nodes & edges** — draggable, selectable, resizable nodes; bezier,
  straight, step, smoothstep, and simple-bezier edges with optional
  per-type labels; per-edge color, width, dash, and label overrides;
  z-order by `zIndex`.
- **Custom rendering** — `nodeBuilders`, per-type `edgeBuilders` and
  `labelBuilders`, and a `handleBuilder` swap in your own widgets;
  everything else stays on the batched painters.
- **Rich edge and node support** — edge arrow markers (`markerStart` /
  `markerEnd`), animated marching-dash edges, default label pills, node
  `extent` (`ParentExtent` / `CoordinateExtent`),
  `expandParent`, drag-handle nodes, focusable nodes, content-sized
  (`autoSize`) nodes, grid snapping, and auto-pan during drag, connect,
  and marquee gestures.
- **Drag handles & focus** — a `dragHandle: true` node drags only from
  regions wrapped in `NodeDragHandle`, so buttons and fields in the
  body keep working; `focusable: false` removes a node from Tab traversal
  and focused nodes paint a keyboard focus ring.
- **Input opt-outs** — wrap scrollables, canvases, and custom gesture
  surfaces in `NoWheel`, `NoPan`, or `NoDrag` to keep
  their gestures out of the canvas without disabling anything else.
- **Pointer callbacks** — `onDoubleTap` and `onContextMenu` receive a
  `TapDetails` (hit target, ids, screen and flow positions), and
  every pointer state gets its own mouse cursor via `CursorStyle`.
- **Handles & connections** — built-in types synthesize handles
  (`default`, `input`, `output`), any node type can declare explicit
  handles; drag-to-connect, reconnect verbs, and `connectable` gating;
  an optional `connectionValidator` layers your own allow/deny rule
  (with a reason) over the structural checks.
- **Editing** — marquee and tap selection (Shift+tap toggles elements),
  multi-node drag, undo/redo, copy/cut/paste/duplicate, delete, hide/show
  and z-order verbs, per-node `locked` pinning, and a session lock.
- **Viewport** — matrix-first pan/zoom, cursor-anchored mouse wheel zoom,
  two-finger touch pinch-zoom about the centroid, `fitView`,
  `zoomIn`/`zoomOut`, `saveViewport`, optional fit-on-init.
- **Navigation & queries** — controller verbs for selection
  (`toggleNodeSelection`, `invertSelection`, `selectByType`,
  `selectNodesWhere`, …) and camera (`fitSelectedNodes`, `centerOnNode`,
  `centerOnSelection`, `resetViewport`), flow-space queries
  (`visibleFlowBounds`, `nodesInRect`, `nodeAt`, `edgesInBounds`,
  `edgeAt`, `portWorldPosition`), and graph analysis (`orphanNodes`,
  `hasCycles`, `findCycles`).
- **Overlays** — `dots` / `cross` / `lines` / `none` background patterns
  with grid line width and major/minor lines, zoom/fit/lock controls with
  `show*` visibility flags, minimap, panels, and a live
  region for screen readers.
- **Keyboard** — opt-in `LatticeShortcuts` (delete, clipboard, undo/redo,
  arrow-key nudging).
- **Theming** — light/dark `LatticeTheme` bundles with per-component style
  classes ([`THEMING.md`](THEMING.md)).
- **Typed node data** — model payloads as `sealed` hierarchies and switch
  exhaustively in node builders ([`TYPING.md`](TYPING.md)).
- **Serialization** — `Document.toJson` / `fromJson` with optional
  node-data codecs and an opaque document `metadata` payload.
- **Performance** — spatial-index viewport culling, stable virtualized
  node/edge layers, an incremental edge path cache, batched edge
  painting (one draw call per resolved stroke), cached dash splits, and
  camera ticks that replay a retained picture instead of re-recording
  the scene ([`PERFORMANCE.md`](PERFORMANCE.md)).

## Drag-handle nodes

Set `dragHandle: true` and wrap just the header (or any grip) in
[`NodeDragHandle`]. The rest of the node body stays selectable but
never starts a drag or marquee, so embedded controls work:

```dart
Node(id: 'card', type: 'card', dragHandle: true, /* ... */);

'card': (context, node, selected) => Column(
  children: <Widget>[
    NodeDragHandle(
      child: Padding(
        padding: EdgeInsets.all(8),
        child: Text(node.id), // press-drag here moves the node
      ),
    ),
    Expanded(child: YourInteractiveBody(node)),
  ],
),
```

`dragHandle` nodes without a mounted `NodeDragHandle` never move by
dragging; the marker rects are the only drag surface.

## Content-sized nodes

Set `autoSize: true` and the node body drives its own size: it lays out
loose, gets measured after layout, and the measured size is written to the
document without a history entry. A resize gesture pins the size and
clears `autoSize` on that node. Nodes with children never measure — the
parent keeps its explicit size.

```dart
Node(id: 'chip', type: 'chip', autoSize: true, /* ... */);
```

## Edge styling

Per-edge overrides on `Edge` win over the theme stroke (and its
selection variants); unset fields fall back to the theme:

```dart
Edge(
  id: 'retry',
  source: Endpoint(nodeId: 'a'),
  target: Endpoint(nodeId: 'b'),
  label: 'retry',
  color: Color(0xFFE8590C),          // stroke override
  width: 2.5,                        // marker sizes scale with it
  markerColor: Color(0xFF1A936F),    // arrows only; the line keeps `color`
  dash: <double>[6, 3],              // odd-length patterns repeat to pair up
  labelColor: Color(0xFFE8590C),
  labelBackground: Color(0xFFFFF4E6),
);
```

`type` selects the shape (`bezier` default, `straight`, `step`,
`smoothstep`, `simplebezier`). Animated edges ignore `dash` and keep their
marching flow, but honor `color` and `width`. All style fields, including
`markerColor`, serialize with the document.

## Custom edge components

Map an edge type to an `EdgeBuilder` and that type renders as a
widget; every other edge stays on the batched painter:

```dart
LatticeCanvas(
  controller: controller,
  edgeBuilders: <String, EdgeBuilder>{
    'badge': (context, edge, geometry) => Stack(
      children: <Widget>[
        CustomPaint(size: geometry.size, painter: BadgeEdgePainter(geometry)),
        Positioned(
          left: geometry.size.width / 2 - 12,
          top: geometry.size.height / 2 - 12,
          child: Text('${edge.label}'),
        ),
      ],
    ),
  },
);
```

The builder sits inside the edge's cached bounds and receives an
edge-local `EdgeGeometry`: `path`, `sourceAnchor`, `targetAnchor`
(all shifted to `(0, 0)` at the widget's top-left), the endpoint normals,
and the flow-space `bounds`. Builder-owned types are skipped by the edge
painter and the default label pill, so the builder draws the line and any
label itself; offscreen edges unmount. Wrap interactive content in
`NoDrag` / `NoPan`, exactly like node bodies.

## Custom handle visuals

`handleBuilder` replaces the handle dot while hit testing stays
geometric:

```dart
LatticeCanvas(
  controller: controller,
  handleBuilder: (context, node, handle) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      shape: BoxShape.circle,
      border: Border.all(color: Theme.of(context).colorScheme.primary),
    ),
  ),
);
```

The visual centers inside the standard hit box (at least 20×20 per
axis), so connecting, reconnecting, and handle cursors are unchanged.
Builders that want hover feedback own their `MouseRegion`.

## Custom connection line

`connectionLineBuilder` replaces the painted in-progress connection with
a widget while the drag is live:

```dart
LatticeCanvas(
  controller: controller,
  connectionLineBuilder: (context, line) => CustomPaint(
    painter: GlowLinePainter(line.path), // flow-space path + bounds
  ),
);
```

The builder mounts inside the camera transform and receives a
`ConnectionLine` with the flow-space `start`, `end`,
`sourceNormal`, `path`, and `bounds`. It replaces only the preview line;
the marquee preview and hit testing stay painted/geometric.

## Connection rules

Structural checks (endpoints exist, handle types match, no self-links or
duplicates) run first; an optional validator layers domain rules on top:

```dart
final controller = LatticeController(
  options: LatticeOptions(
    connectionValidator: (document, source, target) {
      final incoming = document.edges.values
          .where((edge) => edge.target.nodeId == target.nodeId)
          .length;
      return incoming >= 3 ? 'at most 3 incoming edges' : null;
    },
  ),
);

LatticeCanvas(
  controller: controller,
  callbacks: LatticeCallbacks(
    onConnectionRejected: (rejection) =>
        showSnackBar(rejection.reason),     // source, target, reason
  ),
);
```

The validator sees the resolved `(source, target)` — target-handle →
source-handle drags are already swapped — and only runs when the
structural checks pass. A denial cancels silently (no edge, no history,
drag resets idle) and fires `onConnectionRejected` once; reconnect
(`endReconnect`) honors the same rule.

## Input opt-outs

Wrap the parts of a body that own their gestures:

```dart
NoWheel(child: yourListView) // wheel scrolls the list, not the camera
NoPan(child: yourSubCanvas)  // right-drag pans your widget
NoDrag(child: yourSlider)    // drags move the thumb, not the node
```

Blockers only suppress the canvas behavior for presses inside the wrapped
subtree; the rest of the canvas keeps working. Touch pinch is part of the
pan class: `NoPan` suppresses it exactly like secondary-drag pan.

## Pointer callbacks and cursors

`onDoubleTap` and `onContextMenu` deliver a `TapDetails` with the
hit target (`pane`, `node`, `edge`, or `handle`), ids, and pointer
positions:

```dart
LatticeCanvas(
  controller: controller,
  callbacks: LatticeCallbacks(
    onDoubleTap: (d) => selectOnly(d.nodeId),        // after tap selection
    onContextMenu: (d) => showMenu<void>(
      context: context,
      position: RelativeRect.fromLTRB(
        d.globalPosition.dx, d.globalPosition.dy, 0, 0,
      ),
      items: menuFor(d),                             // your entries
    ),
  ),
);
```

- A double tap is a second primary tap within 300 ms and 20 px of the
  previous tap on the same pane, node, or edge. It fires after the second
  tap's selection update; single taps stay immediate. A primary press on
  a handle starts a connection instead, so double taps never target
  handles.
- A context menu is a secondary press released within 3 px; a secondary
  drag still pans. Both hooks leave the selection untouched, and menus
  target the topmost element with handle → node → edge → pane order,
  including visible `selectable: false` edges that taps skip.

Every pointer state has a cursor in `LatticeTheme.cursor`
(`CursorStyle`); override only the states you care about:

```dart
LatticeCanvas(
  controller: controller,
  theme: LatticeTheme.light().merge(
    const LatticeTheme(cursor: CursorStyle(
      panning: SystemMouseCursors.grab,
      locked: SystemMouseCursors.noDrop,
    )),
  ),
);
```

Cursor priority: locked → panning → connecting → resize (active, then
hovered direction) → handle → draggable node → canvas. States left unset
keep the platform's system cursors.

## Controller navigation and queries

`LatticeController` exposes selection, camera, and read-only spatial
verbs. Selection and camera verbs never touch the document or history:

```dart
controller.selectByType('decision');       // replaces the selection
controller.invertSelection();
controller.toggleEdgeSelection('e1');

controller.fitSelectedNodes(padding: 48);  // frame the selection
controller.centerOnNode('a', zoom: 1.5);
controller.centerOnSelection();
controller.resetViewport();

final Rect? view = controller.visibleFlowBounds;    // flow space
final Set<String> inView = controller.nodesInRect(view ?? Rect.zero);
final String? topNode = controller.nodeAt(flowPoint);
final Set<String> edgeIds = controller.edgesInBounds(flowRect);
final String? edge = controller.edgeAt(flowPoint, tolerance: 12);
```

- Selection verbs are no-ops on unknown ids and only replace or toggle
  the selection. `selectByType` and `selectNodesWhere` replace the whole
  selection (edges cleared); predicates see only visible, selectable
  nodes.
- Camera verbs respect `minZoom`/`maxZoom` and no-op when the session is
  locked or `interactive` is false. `centerOnNode` and
  `centerOnSelection` take an optional `zoom` target; an empty selection
  is a silent no-op.
- Queries are flow-space and hidden-aware. `nodeAt` returns the topmost
  node (ties break by smallest id) and `edgeAt` the topmost painted edge
  whose path lies within a flow-px `tolerance` (default: 8 screen px,
  converted by zoom; ties break by smallest id); both include
  `selectable: false` elements that taps skip.
- The document carries an opaque, JSON-safe `metadata` payload that
  serializes with `toJson`/`fromJson`; `controller.updateMetadata(value)`
  replaces it without adding a history step.

## Graph queries and editor verbs

Read-only graph analysis and one-step document verbs:

```dart
final Set<String> loose = controller.orphanNodes;    // no incident edges
final bool cyclic = controller.hasCycles;
final List<Set<String>> cycles = controller.findCycles();

final Offset? port = controller.portWorldPosition('a', 'out');
controller.deleteAllConnectionsForNode('a');          // removed count

controller.setNodesHidden({'a', 'b'}, hidden: true);  // false shows them
controller.bringNodesToFront({'a'});
controller.sendNodesBackward({'b', 'c'});
```

- Cycles are strongly connected components (Tarjan, self-loops count),
  sorted by smallest node id. Like `orphanNodes`, they are
  visibility-independent: hidden nodes and edges participate.
- `deleteAllConnectionsForNode` removes every edge touching the node as
  ONE undoable step, fires `onEdgesRemoved` once, and returns the count.
- The z-order verbs (`bringNodesToFront`, `sendNodesToBack`,
  `bringNodesForward`, `sendNodesBackward`) operate on the
  (zIndex, id)-sorted order, move a selected group as a block for the
  one-slot verbs, rewrite `zIndex` densely as 0..n-1, and are silent
  no-ops when the order would not change.
- `Node.locked: true` pins a node: selection and taps still work,
  but drag, resize, connect, arrow-key nudge, and deletion are blocked.
  The flag round-trips through `toJson`/`fromJson`.

## Canvas options

Canvas behavior is configured once on `LatticeOptions` (passed to
`LatticeController`):

| Option | Default | Effect |
|---|---|---|
| `interactive` | `true` | Master switch for gestures and camera verbs (the session lock layers on top). |
| `pinchToZoom` | `true` | Two touch pointers pan by centroid movement and zoom by finger-span ratio about the centroid; `false` keeps the per-finger delta pan without zoom. |
| `snapToGrid` / `snapGrid` | `false` / `15×15` | Snap drags and resize edges to the grid; multi-selection drags share one residual so spacing is preserved. |
| `autoPanOnNodeDrag` | `true` | Pan the camera while a node drag rests in the pane-edge band. |
| `autoPanOnConnect` | `true` | Same for connection drags. |
| `autoPanOnSelection` | `true` | Same for marquee selection. |
| `autoPanEdgePadding` | `40` | Depth of the pane-edge band in screen px; auto-pan speed scales linearly with depth inside it. |
| `autoPanSpeed` | `15` | Auto-pan ceiling in screen px per 60fps frame. |
| `connectionValidator` | `null` | Domain rule run after the structural connection checks; return a reason to deny (surfaced via `onConnectionRejected`) or `null` to allow. |

## Controls and background

`Controls` composes from `showZoom` / `showFitView` /
`showInteractive` flags — hidden groups mount nothing:

```dart
Controls(showUndo: false, showRedo: false);   // history buttons off
Controls(showZoom: false, showFitView: false); // camera buttons off
Background(style: BackgroundPattern.cross);
```

Background patterns are `dots` (default), `cross`, `lines`, and `none`;
`gap` sets the grid spacing in flow px. Background colors and dot radius
follow the theme's `BackgroundStyle` and can be overridden per
instance (`dotColor`, `lineColor`, `dotRadius`, `lineWidth`,
`majorLineColor`, `majorLineWidth`, `majorEvery`).

```dart
Background(
  style: BackgroundPattern.lines,
  lineWidth: 1,
  majorEvery: 5,                     // every 5th flow-lattice line is major
  majorLineColor: Color(0xFFCBD5E1),
  majorLineWidth: 2,
);
```

Majority follows the flow line index, so majors stay anchored to the
flow while panning. Past the 8–96px screen-spacing clamp the pattern
drops majors and paints uniform minor lines.

## Minimap

`Minimap` paints every node rect plus the viewport rect. It mounts
zero node widgets by default; customization is opt-in per instance:

```dart
Minimap(
  size: 200,
  maskColor: Color(0x99FFFFFF),            // dims outside the viewport
  nodeColor: (node) => palette[node.type]!,
  nodeStrokeColor: (node) => Color(0x22000000),
  onNodeTap: (node) => controller.select({node.id}, const {}),
  pannable: true,                           // drags + taps pan the camera
  zoomable: true,                           // wheel zooms about the pointer
  zoomStep: 1.2,
  onViewportChange: (viewport) => save(viewport),
);
```

For fully custom node visuals pass a `nodeBuilder`
(`MinimapNodeBuilder`); it replaces the painted node rects with
widgets positioned at each node's scaled minimap rect, while the painter
keeps only the surface fill:

```dart
Minimap(
  nodeBuilder: (context, node) => Container(
    decoration: BoxDecoration(
      color: palette[node.type],
      borderRadius: BorderRadius.circular(1),
    ),
  ),
);
```

The mask fill comes from `MinimapStyle.mask` (light theme dims with
`0x99F0F0F0`, dark with `0x99000000`). Wheel zoom is clamped to the
session zoom limits, and every minimap write goes to the camera matrix
only — the document never notifies.

## Node and edge toolbars

`NodeToolbar` and `EdgeToolbar` anchor arbitrary widgets to
live canvas geometry.
Mount them in `LatticeCanvas.overlays`:

```dart
LatticeCanvas(
  controller: controller,
  overlays: <Widget>[
    NodeToolbar(
      position: ToolbarPosition.top,
      align: ToolbarAlign.center,
      offset: 10,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[copyButton, deleteButton],
      ),
    ),
    EdgeToolbar(child: DeleteEdgeButton()),
  ],
);
```

With no `nodeId`/`nodeIds` (or `edgeId`/`edgeIds`) the toolbar follows
the selection and is visible only while it is non-empty; passing explicit
ids pins it to those elements regardless of selection. `isVisible`
overrides both rules. Node toolbars anchor on the union of the target
rects, follow live drag and resize positions per frame, and are never
scaled by the camera zoom; edge toolbars anchor on the union of the
resolved edge midpoints. Pointer events outside the toolbar fall through
to the canvas, so marquee selection and panning keep working underneath.

## Documentation

| Doc | Contents |
|---|---|
| [`ARCHITECTURE.md`](ARCHITECTURE.md) | Module layout, state model, rendering pipeline, invariants |
| [`PERFORMANCE.md`](PERFORMANCE.md) | Hot paths, culling and cache design, invariants the tests pin |
| [`THEMING.md`](THEMING.md) | Theme components, presets, fallbacks |
| [`TYPING.md`](TYPING.md) | Typed node data, builders, async data commits |
| [`CHANGELOG.md`](CHANGELOG.md) | Release history |

## Example

A runnable example lives in [`example/main.dart`](example/main.dart):

```bash
flutter run -t example/main.dart
```

It demonstrates typed node data, custom node bodies, overlays, callbacks,
and a light/dark theme toggle.

## Contributing

Issues and pull requests are welcome. Read
[`CONTRIBUTING.md`](CONTRIBUTING.md) for setup, the verification commands,
and the architecture rules. Security reports go through
[`SECURITY.md`](SECURITY.md), not public issues.

## Status

Pre-1.0. `lib/lattice.dart` is the only public entry point and its export
list is frozen by `test/public_api_test.dart`; API changes ship separately
from behavior fixes.

## License

MIT — see [LICENSE](LICENSE).
