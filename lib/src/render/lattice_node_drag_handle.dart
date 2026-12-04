import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:lattice/src/canvas/lattice_drag_handles.dart';

/// Ambient drag-handle registration context provided by a node shell.
///
/// [shellBox] returns the render box whose local space is the node's
/// position space (origin at the node's top-left), so handle rects and
/// router hit points share one coordinate system.
@internal
class LatticeNodeDragHandleScope extends InheritedWidget {
  const LatticeNodeDragHandleScope({
    super.key,
    required this.nodeId,
    required this.registry,
    required this.shellBox,
    required super.child,
  });

  final String nodeId;
  final LatticeDragHandleRegistry registry;
  final RenderBox? Function() shellBox;

  static LatticeNodeDragHandleScope? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<LatticeNodeDragHandleScope>();
  }

  @override
  bool updateShouldNotify(LatticeNodeDragHandleScope oldWidget) {
    return nodeId != oldWidget.nodeId || registry != oldWidget.registry;
  }
}

/// Marks [child] as the only region that can start a node drag when the
/// node's `dragHandle` flag is true.
///
/// Registers the marker's node-local rect in the session drag-handle
/// registry (from the enclosing shell scope) and keeps it in sync with
/// layout changes. Outside a node shell it renders [child] unchanged and
/// registers nothing.
class NodeDragHandle extends StatefulWidget {
  /// Wraps [child] as the node's drag region.
  const NodeDragHandle({super.key, required this.child});

  /// Region whose drags move the node.
  final Widget child;

  @override
  State<NodeDragHandle> createState() => _LatticeNodeDragHandleState();
}

class _LatticeNodeDragHandleState extends State<NodeDragHandle> {
  final GlobalKey _boxKey = GlobalKey();

  LatticeNodeDragHandleScope? _scope;
  Rect? _rect;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = LatticeNodeDragHandleScope.maybeOf(context);
    _scheduleSync();
  }

  @override
  void dispose() {
    final LatticeNodeDragHandleScope? scope = _scope;
    final Rect? rect = _rect;
    if (scope != null && rect != null) {
      scope.registry.unregister(scope.nodeId, rect);
    }
    super.dispose();
  }

  void _scheduleSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sync();
    });
  }

  /// Re-measures the marker in shell-local space; skips unchanged rects.
  void _sync() {
    final LatticeNodeDragHandleScope? scope = _scope;
    if (scope == null) return;
    final RenderBox? shell = scope.shellBox();
    final RenderBox? box =
        _boxKey.currentContext?.findRenderObject() as RenderBox?;
    if (shell == null ||
        box == null ||
        !shell.attached ||
        !box.attached ||
        !shell.hasSize ||
        !box.hasSize) {
      return;
    }
    final Rect rect =
        (shell.globalToLocal(box.localToGlobal(Offset.zero)) & box.size);
    if (rect == _rect) return;
    final Rect? previous = _rect;
    if (previous != null) scope.registry.unregister(scope.nodeId, previous);
    _rect = rect;
    scope.registry.register(scope.nodeId, rect);
  }

  @override
  Widget build(BuildContext context) {
    _scheduleSync();
    return KeyedSubtree(key: _boxKey, child: widget.child);
  }
}
