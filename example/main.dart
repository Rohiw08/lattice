import 'package:flutter/material.dart';
import 'package:lattice/lattice.dart';

void main() => runApp(const LatticeExampleApp());

/// Sealed payload for every node in this app — see TYPING.md for the recipe.
sealed class DemoNodeData {
  const DemoNodeData();
  String get label;
  IconData get icon;
}

final class StartData extends DemoNodeData {
  const StartData();
  @override
  String get label => 'Start';
  @override
  IconData get icon => Icons.play_arrow;
}

final class ProcessData extends DemoNodeData {
  const ProcessData(this.step);
  final int step;
  @override
  String get label => 'Process $step';
  @override
  IconData get icon => Icons.settings;
}

final class EndData extends DemoNodeData {
  const EndData();
  @override
  String get label => 'End';
  @override
  IconData get icon => Icons.flag;
}

/// Default light/dark UI palette, with the example nodes'
/// pink output accent (`#ff0072`) swapped for the selection blue.
@immutable
class _DemoPalette {
  const _DemoPalette({
    required this.canvas,
    required this.header,
    required this.chrome,
    required this.border,
    required this.nodeFill,
    required this.nodeBorder,
    required this.minimapNode,
    required this.text,
    required this.selection,
    required this.selectedRing,
  });

  static const _DemoPalette _light = _DemoPalette(
    canvas: Color(0xFFFFFFFF),
    header: Color(0xFFFFFFFF),
    chrome: Color(0xFFFEFEFE),
    border: Color(0xFFEEEEEE),
    nodeFill: Color(0xFFFFFFFF),
    nodeBorder: Color(0xFF1A192B),
    minimapNode: Color(0xFFFFFFFF),
    text: Color(0xFF1A192B),
    selection: Color(0xFF0059DC),
    selectedRing: Color(0xFF1A192B),
  );

  static const _DemoPalette _dark = _DemoPalette(
    canvas: Color(0xFF141414),
    header: Color(0xFF1E1E1E),
    chrome: Color(0xFF2B2B2B),
    border: Color(0xFF5B5B5B),
    nodeFill: Color(0xFF1E1E1E),
    nodeBorder: Color(0xFF3C3C3C),
    minimapNode: Color(0xFF2B2B2B),
    text: Color(0xFFF8F8F8),
    selection: Color(0xFF60A5FA),
    selectedRing: Color(0xFF999999),
  );

  /// Typed node strokes for each node type.
  static const Color input = Color(0xFF0041D0);
  static const Color output = Color(0xFF0059DC);

  static _DemoPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;

  final Color canvas;
  final Color header;
  final Color chrome;
  final Color border;
  final Color nodeFill;
  final Color nodeBorder;
  final Color minimapNode;
  final Color text;
  final Color selection;
  final Color selectedRing;
}

ThemeData _demoTheme(_DemoPalette palette, Brightness brightness) {
  final ColorScheme colors =
      ColorScheme.fromSeed(
        seedColor: _DemoPalette.output,
        brightness: brightness,
      ).copyWith(
        primary: palette.selection,
        surface: palette.chrome,
        onSurface: palette.text,
        outline: palette.border,
      );
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: palette.canvas,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.header,
      foregroundColor: palette.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 16,
      titleTextStyle: TextStyle(
        color: palette.text,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
      shape: Border(bottom: BorderSide(color: palette.border)),
    ),
    iconTheme: IconThemeData(color: palette.text, size: 18),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: palette.text,
        iconSize: 18,
        minimumSize: const Size(28, 28),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
    ),
  );
}

/// Minimal `lattice` example themed after a light/dark UI:
/// three typed nodes connected by two edges, with background, controls,
/// minimap, and a light/dark toggle that flips both the app and the canvas.
class LatticeExampleApp extends StatefulWidget {
  const LatticeExampleApp({super.key});

  @override
  State<LatticeExampleApp> createState() => _LatticeExampleAppState();
}

class _LatticeExampleAppState extends State<LatticeExampleApp> {
  bool _dark = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lattice example',
      theme: _demoTheme(_DemoPalette._light, Brightness.light),
      darkTheme: _demoTheme(_DemoPalette._dark, Brightness.dark),
      themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
      home: LatticeExampleScreen(
        onToggleTheme: () => setState(() => _dark = !_dark),
      ),
    );
  }
}

class LatticeExampleScreen extends StatefulWidget {
  const LatticeExampleScreen({super.key, required this.onToggleTheme});

  final VoidCallback onToggleTheme;

  @override
  State<LatticeExampleScreen> createState() => _LatticeExampleScreenState();
}

class _LatticeExampleScreenState extends State<LatticeExampleScreen> {
  static const List<Node> _nodes = <Node>[
    Node(
      id: 'input_1',
      type: 'input',
      position: Offset(80, 120),
      data: StartData(),
      resizable: true,
    ),
    Node(
      id: 'default_1',
      type: 'default',
      position: Offset(320, 120),
      data: ProcessData(1),
      resizable: true,
      dragHandle: true,
    ),
    Node(
      id: 'output_1',
      type: 'output',
      position: Offset(560, 120),
      data: EndData(),
      resizable: true,
    ),
  ];

  static const List<Edge> _edges = <Edge>[
    Edge(
      id: 'e1',
      source: Endpoint(nodeId: 'input_1', handleId: 'source'),
      target: Endpoint(nodeId: 'default_1', handleId: 'target'),
    ),
    Edge(
      id: 'e2',
      source: Endpoint(nodeId: 'default_1', handleId: 'source'),
      target: Endpoint(nodeId: 'output_1', handleId: 'target'),
      label: 'done',
      animated: true,
      markerEnd: EdgeMarker.arrowClosed,
    ),
  ];

  late final LatticeController _controller = LatticeController(
    initialNodes: _nodes,
    initialEdges: _edges,
    options: const LatticeOptions(fitViewOnInit: true),
  );

  late final LatticeCallbacks _callbacks = LatticeCallbacks(
    onConnect: (Edge edge) => debugPrint('connected: ${edge.id}'),
    onSelectionChange: (Selection selection) => debugPrint(
      'selection: ${selection.nodes.length} nodes, '
      '${selection.edges.length} edges',
    ),
  );

  late final Map<String, NodeBuilder> _nodeBuilders = <String, NodeBuilder>{
    'input': _demoNode,
    'default': _demoNode,
    'output': _demoNode,
  };

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _demoNode(BuildContext context, Node node, bool selected) {
    final _DemoPalette palette = _DemoPalette.of(context);
    final Object? data = node.data;
    final String label = data is DemoNodeData ? data.label : node.id;
    final IconData icon = data is DemoNodeData ? data.icon : Icons.circle;
    final Color accent = switch (node.type) {
      'input' => _DemoPalette.input,
      'output' => _DemoPalette.output,
      _ => palette.nodeBorder,
    };
    final Widget body = Container(
      decoration: BoxDecoration(
        color: palette.nodeFill,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: accent, width: 1.5),
        boxShadow: selected
            ? <BoxShadow>[
                BoxShadow(color: palette.selectedRing, spreadRadius: 1),
              ]
            : null,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(
            icon,
            size: 16,
            color: node.type == 'default' ? palette.text : accent,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: palette.text,
              ),
            ),
          ),
        ],
      ),
    );
    // `dragHandle` nodes drag only from wrapped regions — here the whole
    // card is the grip; on a richer card, wrap just its header.
    if (node.dragHandle == true) {
      return NodeDragHandle(child: body);
    }
    return body;
  }

  Color _minimapStroke(Node node, _DemoPalette palette) {
    return switch (node.type) {
      'input' => _DemoPalette.input,
      'output' => _DemoPalette.output,
      _ => palette.selectedRing,
    };
  }

  Widget _panel(BuildContext context, Widget child) {
    final _DemoPalette palette = _DemoPalette.of(context);
    final BorderRadius radius = BorderRadius.circular(5);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.chrome,
        borderRadius: radius,
        border: Border.all(color: palette.border),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x14000000), blurRadius: 2, spreadRadius: 1),
        ],
      ),
      child: ClipRRect(borderRadius: radius, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final _DemoPalette palette = _DemoPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lattice example'),
        actions: <Widget>[
          IconButton(
            tooltip: dark ? 'Light theme' : 'Dark theme',
            icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
            onPressed: widget.onToggleTheme,
          ),
          IconButton(
            tooltip: 'Fit view',
            icon: const Icon(Icons.center_focus_strong),
            onPressed: _controller.fitView,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LatticeScope(
        controller: _controller,
        child: LatticeShortcuts(
          child: LatticeCanvas(
            controller: _controller,
            theme: dark ? LatticeTheme.dark() : LatticeTheme.light(),
            callbacks: _callbacks,
            nodeBuilders: _nodeBuilders,
            overlays: <Widget>[
              const Background(gap: 20),
              Panel(
                position: PanelPosition.bottomLeft,
                child: _panel(context, const Controls()),
              ),
              Panel(
                position: PanelPosition.bottomRight,
                child: _panel(
                  context,
                  Minimap(
                    size: 160,
                    nodeColor: (Node _) => palette.minimapNode,
                    nodeStrokeColor: (Node node) =>
                        _minimapStroke(node, palette),
                  ),
                ),
              ),
              const LiveRegion(),
            ],
          ),
        ),
      ),
    );
  }
}
