# Typed node data

Nodes carry an opaque `Object? data` payload. lattice never inspects it;
your node builders and serializers give it structure.

## Sealed hierarchy + exhaustive switch

```dart
sealed class StepData {
  const StepData();
  String get label;
}

final class StartData extends StepData {
  const StartData();
  @override
  String get label => 'Start';
}

final class ProcessData extends StepData {
  const ProcessData(this.step);
  final int step;
  @override
  String get label => 'Process $step';
}

Node(
  id: 'start',
  type: 'process',
  position: Offset.zero,
  data: const StartData(),
);
```

Builders are keyed by node `type`:

```dart
Widget nodeBody(BuildContext context, Node node, bool selected) {
  final String label = switch (node.data) {
    StepData step => switch (step) {
        StartData(:final label) => label,
        ProcessData(:final label) => label,
      },
    _ => node.id,
  };
  return Center(child: Text(label));
}

LatticeCanvas(
  controller: controller,
  nodeBuilders: <String, NodeBuilder>{
    'process': nodeBody,
  },
);
```

Adding a sealed variant without handling it becomes a compile error inside
the inner exhaustive switch; the outer `_` only covers non-`StepData`
payloads. Nodes whose type has no builder render a default bordered box
titled with the id. Edges whose type has no label builder and that carry
a `label` render the default themed pill; edges without a `label` render
nothing.

## Updating data

`LatticeController.updateNodeData(id, data)` replaces the payload with one
history entry and one notification. Calls are equality-checked: an equal
payload is a silent no-op.

**Never bind a `TextEditingController` directly to `node.data`.** The
document commits asynchronously, so rebuilding the editor from committed
data mid-typing fights the local text state. Keep the draft in the editor
widget and commit on change (debounced) or on submit:

```dart
class LabelEditor extends StatefulWidget {
  const LabelEditor({
    super.key,
    required this.controller,
    required this.nodeId,
    required this.initial,
  });

  final LatticeController controller;
  final String nodeId;
  final String initial;

  @override
  State<LabelEditor> createState() => _LabelEditorState();
}

class _LabelEditorState extends State<LabelEditor> {
  late final TextEditingController _text =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _text,
      onChanged: (value) =>
          widget.controller.updateNodeData(widget.nodeId, value),
    );
  }
}
```

Create the editor with a stable key per node so switching selection
rebuilds local draft state instead of reusing another node's text.

## Serialization

Models serialize manually (no codegen). Pass codecs to convert `data` to
and from JSON-safe values:

```dart
final Object? encode(String type, Object? data) => switch (data) {
      StartData() => <String, Object?>{'kind': 'start'},
      ProcessData(:final step) => <String, Object?>{'kind': 'process', 'step': step},
      _ => null,
    };

final Object? decode(String type, Object? json) {
  final map = json as Map<String, Object?>?;
  if (map == null) return null;
  return switch (map['kind']) {
    'start' => const StartData(),
    'process' => ProcessData(map['step'] as int),
    _ => null,
  };
}

final Map<String, Object?> json = document.toJson(encode);
final Document restored = Document.fromJson(json, decode);
```

When a codec is null, `data` passes through by reference (JSON-safe hosts
only). `Document.metadata` never touches the codecs: it is written
verbatim under a `metadata` key when non-null and read back as-is. Node
and edge JSON round-trips are pinned by the model tests.

## Node flags and extents

Behavioral flags serialize as plain values next to geometry:

```json
{
  "id": "card",
  "type": "process",
  "position": {"dx": 0, "dy": 0},
  "parentId": "group",
  "locked": false,
  "dragHandle": true,
  "focusable": false,
  "autoSize": true,
  "expandParent": true,
  "extent": {"type": "parent"}
}
```

`extent` also accepts a fixed rectangle:
`{"type": "coordinate", "rect": {"left": 0, "top": 0, "right": 400, "bottom": 300}}`.
Extents are expressed in the node's position space — parent-relative for
nested nodes, flow coordinates for roots.

- `dragHandle: true` — the node drags only from regions wrapped in
  `NodeDragHandle` (see the README recipe); presses elsewhere on
  the body select but never drag or marquee.
- `focusable: false` — the node is skipped by Tab traversal; focused
  nodes paint a keyboard ring.
- `autoSize: true` — the body measures itself after layout and the
  document stores that size (no history entry); a user resize pins the
  size and clears the flag. Nodes with children never auto-measure.
- `locked: true` — the node is pinned: drag, resize, connect, arrow-key
  nudge, and deletion are blocked, while selection and taps still work.
  Toggle it with `copyWith(locked: ...)` or the per-node verbs.
- `expandParent: true` — dragging or resizing the child grows its
  ancestors instead of clamping it.

## Built-in handles

`Node.resolveHandles()` returns explicit `handles` when present;
otherwise it synthesizes defaults:

| Node type | Handles |
|---|---|
| `default` | `source` (bottom center), `target` (top center) |
| `input` | `source` (bottom center) |
| `output` | `target` (top center) |
| any other | none |

Edges may omit `handleId`; anchor resolution falls back to the first handle
of the expected type, then to the node's right/left center.
