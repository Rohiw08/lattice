import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/lattice_controller.dart';
import 'package:lattice/src/canvas/lattice_cull.dart';
import 'package:lattice/src/canvas/lattice_drag_handles.dart';
import 'package:lattice/src/canvas/lattice_scope.dart';
import 'package:lattice/src/canvas/lattice_theme.dart';
import 'package:lattice/src/document/lattice_handle.dart';
import 'package:lattice/src/document/lattice_layout.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/session_providers.dart';
import 'package:lattice/src/internal/ancestry.dart';
import 'package:lattice/src/render/handle_widget.dart';
import 'package:lattice/src/render/lattice_node_drag_handle.dart';
import 'package:lattice/src/render/node_resizer.dart';

/// Builds a node body for [node]; [selected] mirrors the session selection.
typedef NodeBuilder =
    Widget Function(BuildContext context, Node node, bool selected);

/// Virtualized node layer: a [Stack] of stable node shells for the culled
/// id set only.
///
/// Watches ONLY [latticeCullProvider]. Per-node session data (record,
/// selection flag, drag live position) is watched inside each shell, so a
/// cull swap rebuilds this layer but never rebuilds unchanged shells, and
/// camera ticks rebuild nothing at all.
class LatticeNodeLayer extends ConsumerWidget {
  const LatticeNodeLayer({
    super.key,
    this.nodeBuilders = const {},
    this.handleBuilder,
  });

  final Map<String, NodeBuilder> nodeBuilders;

  /// Optional per-handle visual builder replacing the default dot.
  final HandleBuilder? handleBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Set<String> culled = ref.watch(latticeCullProvider);
    final Map<String, Node> nodes = ref.watch(latticeNodesProvider);
    final List<String> ids = culled.toList()
      ..sort((String a, String b) {
        final int za = nodes[a]?.zIndex ?? 0;
        final int zb = nodes[b]?.zIndex ?? 0;
        return za != zb ? za.compareTo(zb) : a.compareTo(b);
      });
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        _NodeShellStack(
          ids: ids,
          nodeBuilders: nodeBuilders,
          handleBuilder: handleBuilder,
        ),
        // Selection overlay: resize handles for the single selected
        // resizable node (renders nothing otherwise). Sibling of the
        // shells so it paints above node bodies in the same flow space.
        const LatticeNodeResizer(),
      ],
    );
  }
}

/// Owns the shell instance cache: shells for unchanged ids are returned
/// identical across layer rebuilds (stable element map); ids that left the
/// culled set are dropped so no stale shell survives.
class _NodeShellStack extends StatefulWidget {
  const _NodeShellStack({
    required this.ids,
    required this.nodeBuilders,
    required this.handleBuilder,
  });

  final List<String> ids;
  final Map<String, NodeBuilder> nodeBuilders;
  final HandleBuilder? handleBuilder;

  @override
  State<_NodeShellStack> createState() => _NodeShellStackState();
}

class _NodeShellStackState extends State<_NodeShellStack> {
  final Map<String, _LatticeNodeShell> _shells = <String, _LatticeNodeShell>{};

  @override
  void didUpdateWidget(covariant _NodeShellStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.nodeBuilders, widget.nodeBuilders) ||
        !identical(oldWidget.handleBuilder, widget.handleBuilder)) {
      _shells.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final Set<String> wanted = widget.ids.toSet();
    _shells.removeWhere((String id, _) => !wanted.contains(id));
    for (final String id in widget.ids) {
      _shells.putIfAbsent(
        id,
        () => _LatticeNodeShell(
          key: ValueKey<String>(id),
          id: id,
          nodeBuilders: widget.nodeBuilders,
          handleBuilder: widget.handleBuilder,
        ),
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[for (final String id in widget.ids) _shells[id]!],
    );
  }
}

/// Positions one node from the session: drag live position when active,
/// else the document absolute rect. Renders nothing when the record is
/// gone (removal race between cull passes never crashes).
///
/// Owns the shell [GlobalKey] so [NodeDragHandle] markers can
/// convert their rects into node-local space via
/// [LatticeNodeDragHandleScope].
class _LatticeNodeShell extends ConsumerStatefulWidget {
  const _LatticeNodeShell({
    super.key,
    required this.id,
    required this.nodeBuilders,
    required this.handleBuilder,
  });

  final String id;
  final Map<String, NodeBuilder> nodeBuilders;
  final HandleBuilder? handleBuilder;

  @override
  ConsumerState<_LatticeNodeShell> createState() => _LatticeNodeShellState();
}

class _LatticeNodeShellState extends ConsumerState<_LatticeNodeShell> {
  final GlobalKey _shellKey = GlobalKey();
  final FocusNode _focusNode = FocusNode();
  LatticeController? _controller;

  RenderBox? _shellBox() =>
      _shellKey.currentContext?.findRenderObject() as RenderBox?;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Nullable lookup: the layer is mountable standalone (tests, custom
    // stacks) without a canvas scope; measurement then stays disabled.
    _controller = context
        .dependOnInheritedWidgetOfExactType<LatticeScope>()
        ?.controller;
  }

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    setState(() {});
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String id = widget.id;
    final Map<String, NodeBuilder> nodeBuilders = widget.nodeBuilders;
    final Node? node = ref.watch(latticeNodeProvider(id));
    if (node == null) return const SizedBox.shrink();
    final bool selected = ref.watch(
      latticeSelectionProvider.select(
        (selection) => selection.nodes.contains(id),
      ),
    );
    // Resolve the ancestor chain from a non-subscribing read, then watch
    // each chain record individually: a document change rebuilds only the
    // shells whose own record or ancestor records changed.
    final Map<String, Node> nodes = ref.read(latticeNodesProvider);
    final Map<String, Node> liveChain = <String, Node>{};
    Size? ownLiveSize;
    for (final String chainId in nodeChain(nodes, id)) {
      final Node chainNode = chainId == id
          ? node
          : (ref.watch(latticeNodeProvider(chainId)) ?? nodes[chainId]!);
      final Offset? livePosition = ref.watch(
        latticeDragProvider.select(
          (DragState drag) => drag.livePositions[chainId],
        ),
      );
      final Size? liveSize = ref.watch(
        latticeDragProvider.select((DragState drag) => drag.liveSizes[chainId]),
      );
      if (chainId == id) ownLiveSize = liveSize;
      liveChain[chainId] = (livePosition == null && liveSize == null)
          ? chainNode
          : chainNode.copyWith(
              position: livePosition ?? chainNode.position,
              size: liveSize ?? chainNode.size,
            );
    }
    final Rect rect = latticeAbsoluteRect(
      liveChain,
      id,
      defaultOrigin: Offset.zero,
    );
    final Widget body =
        nodeBuilders[node.type]?.call(context, node, selected) ??
        _defaultNodeBody(node, selected, _themeOf(context));
    final Widget scopedBody = LatticeNodeDragHandleScope(
      nodeId: id,
      registry: ref.read(latticeDragHandlesProvider.notifier),
      shellBox: _shellBox,
      child: body,
    );
    final Map<String, Handle> handles = node.connectable == false
        ? const <String, Handle>{}
        : node.resolveHandles();
    final String label =
        node.semanticsLabel ??
        (node.data is String ? node.data as String : null) ??
        node.id;
    final bool selectable = node.selectable ?? true;
    // A node measures only while it has no children (ancestor size is
    // owned by `expandParent` growth) and no live size (drag/resize
    // previews win); the controller re-checks both on write-back.
    final bool measuring =
        node.autoSize == true &&
        ownLiveSize == null &&
        !nodes.values.any((Node other) => other.parentId == id);
    // Focus wraps the body (and the ring) so Tab reaches the node shell and
    // the ring follows keyboard focus only, never the selection.
    _scheduleMeasurementOn(id, measuring);
    return Positioned(
      left: rect.left,
      top: rect.top,
      width: measuring ? null : rect.width,
      height: measuring ? null : rect.height,
      child: Semantics(
        key: _shellKey,
        label: label,
        button: selectable,
        selected: selected,
        focused: _focusNode.hasFocus,
        child: Focus(
          focusNode: _focusNode,
          canRequestFocus: node.focusable ?? true,
          child: Stack(
            // Loose sizing while measuring lets the body choose its
            // intrinsic size; the shell then reports it after the frame.
            fit: measuring ? StackFit.loose : StackFit.expand,
            clipBehavior: Clip.none,
            children: <Widget>[
              scopedBody,
              if (_focusNode.hasFocus)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      key: ValueKey<String>('lattice-focus-ring-$id'),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: _themeOf(context).resolvedNode.selectedBorder,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
              // Handle overlay: node bodies are user builders, so the shell
              // mounts a LatticeHandleWidget per resolved handle in a Stack
              // above the body. Each hit area is centered on its handle rect
              // center; centers are node-local (offset from the shell
              // origin, not the absolute flow origin).
              for (final MapEntry<String, Handle> entry in handles.entries)
                Positioned(
                  left:
                      latticeHandleCenter(Offset.zero, entry.value).dx -
                      latticeHandleHitExtent(entry.value.size.width) / 2,
                  top:
                      latticeHandleCenter(Offset.zero, entry.value).dy -
                      latticeHandleHitExtent(entry.value.size.height) / 2,
                  child: widget.handleBuilder == null
                      ? LatticeHandleWidget(handle: entry.value)
                      : SizedBox(
                          width: latticeHandleHitExtent(entry.value.size.width),
                          height: latticeHandleHitExtent(
                            entry.value.size.height,
                          ),
                          child: Center(
                            child: widget.handleBuilder!(
                              context,
                              node,
                              entry.value,
                            ),
                          ),
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Reports this shell's laid-out size for an `autoSize` node after the
  /// frame so the document catches up with the body. Runs only while the
  /// shell is in measuring mode; the controller re-checks `autoSize`,
  /// children, and equality before replacing.
  void _scheduleMeasurementOn(String id, bool measuring) {
    if (!measuring) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final LatticeController? controller = _controller;
      if (controller == null) return;
      final Node? latest = ref.read(latticeNodeProvider(id));
      if (latest == null || latest.autoSize != true) return;
      final RenderBox? box = _shellBox();
      if (box == null || !box.attached || !box.hasSize) return;
      final Size measured = box.size;
      if ((measured.width - latest.size.width).abs() <= 0.5 &&
          (measured.height - latest.size.height).abs() <= 0.5) {
        return;
      }
      controller.applyMeasuredSize(id, measured);
    });
  }
}

/// Theme of the nearest [LatticeThemeScope], or the light theme when the
/// layer is mounted standalone (no scope).
LatticeTheme _themeOf(BuildContext context) =>
    LatticeThemeScope.maybeOf(context) ?? LatticeTheme.light();

Widget _defaultNodeBody(Node node, bool selected, LatticeTheme theme) {
  final NodeStyle style = theme.resolvedNode;
  return Container(
    decoration: BoxDecoration(
      color: style.background,
      border: Border.all(
        color: selected ? style.selectedBorder : style.border,
        width: selected ? style.selectedBorderWidth : style.borderWidth,
      ),
      borderRadius: BorderRadius.circular(style.borderRadius),
    ),
    alignment: Alignment.center,
    child: Text(
      node.id,
      style: const TextStyle(fontSize: 12),
      overflow: TextOverflow.ellipsis,
    ),
  );
}
