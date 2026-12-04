import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The input class a blocker region suppresses.
enum LatticeInputArea {
  /// Mouse wheel and trackpad scroll zaps.
  wheel,

  /// Secondary-button and two-finger pane pans.
  pan,

  /// Primary drags that would move the node.
  drag,
}

/// Session registry of mounted blocker render boxes, one set per input
/// area.
///
/// Membership is evaluated at pointer time from each box's CURRENT global
/// bounds ([RenderBox.localToGlobal]), so camera transforms between layout
/// passes never stale a hit region. Detached boxes are skipped.
class LatticeInputBlockerRegistry {
  final Map<LatticeInputArea, Set<RenderBox>> _boxes =
      <LatticeInputArea, Set<RenderBox>>{
        for (final LatticeInputArea area in LatticeInputArea.values)
          area: <RenderBox>{},
      };

  /// Adds [box] to the blocker set of [area].
  void register(LatticeInputArea area, RenderBox box) {
    _boxes[area]!.add(box);
  }

  /// Removes [box] from the blocker set of [area]; unknown boxes are ignored.
  void unregister(LatticeInputArea area, RenderBox box) {
    _boxes[area]!.remove(box);
  }

  /// Whether [global] lies inside any mounted wheel blocker.
  bool wheelBlockedAt(Offset global) =>
      _blocksAt(LatticeInputArea.wheel, global);

  /// Whether [global] lies inside any mounted pan blocker.
  bool panBlockedAt(Offset global) => _blocksAt(LatticeInputArea.pan, global);

  /// Whether [global] lies inside any mounted drag blocker.
  bool dragBlockedAt(Offset global) => _blocksAt(LatticeInputArea.drag, global);

  bool _blocksAt(LatticeInputArea area, Offset global) {
    for (final RenderBox box in _boxes[area]!) {
      if (!box.attached || !box.hasSize) continue;
      if ((box.localToGlobal(Offset.zero) & box.size).contains(global)) {
        return true;
      }
    }
    return false;
  }
}

/// Provides the canvas input-blocker registry to blocker widgets mounted
/// inside node bodies. Owned by the gesture router.
@internal
class LatticeInputBlockerScope extends InheritedWidget {
  const LatticeInputBlockerScope({
    super.key,
    required this.registry,
    required super.child,
  });

  final LatticeInputBlockerRegistry registry;

  static LatticeInputBlockerRegistry? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<LatticeInputBlockerScope>()
        ?.registry;
  }

  @override
  bool updateShouldNotify(LatticeInputBlockerScope oldWidget) =>
      !identical(oldWidget.registry, registry);
}

/// Wheel events over [child] do not zoom the canvas, so inner scrollables
/// receive the scroll instead.
///
/// Outside a [LatticeCanvas] the child renders unchanged and blocks
/// nothing.
class NoWheel extends StatelessWidget {
  /// Wraps [child] in a wheel blocker region.
  const NoWheel({super.key, required this.child});

  /// Region that keeps wheel input for itself.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _LatticeInputBlocker(area: LatticeInputArea.wheel, child: child);
  }
}

/// Secondary-button and two-finger pane pans that start over [child] are
/// ignored, so the region can host its own gestures without moving the
/// camera.
///
/// Outside a [LatticeCanvas] the child renders unchanged and blocks
/// nothing.
class NoPan extends StatelessWidget {
  /// Wraps [child] in a pan blocker region.
  const NoPan({super.key, required this.child});

  /// Region that keeps pan input for itself.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _LatticeInputBlocker(area: LatticeInputArea.pan, child: child);
  }
}

/// Primary drags that start over [child] never move the node; taps still
/// select it as usual.
///
/// Outside a [LatticeCanvas] the child renders unchanged and blocks
/// nothing.
class NoDrag extends StatelessWidget {
  /// Wraps [child] in a drag blocker region.
  const NoDrag({super.key, required this.child});

  /// Region that keeps drag input for itself.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _LatticeInputBlocker(area: LatticeInputArea.drag, child: child);
  }
}

class _LatticeInputBlocker extends StatefulWidget {
  const _LatticeInputBlocker({required this.area, required this.child});

  final LatticeInputArea area;
  final Widget child;

  @override
  State<_LatticeInputBlocker> createState() => _LatticeInputBlockerState();
}

class _LatticeInputBlockerState extends State<_LatticeInputBlocker> {
  final GlobalKey _boxKey = GlobalKey();

  LatticeInputBlockerRegistry? _registry;
  RenderBox? _box;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final LatticeInputBlockerRegistry? registry =
        LatticeInputBlockerScope.maybeOf(context);
    if (!identical(registry, _registry)) {
      final RenderBox? box = _box;
      if (box != null) {
        _registry?.unregister(widget.area, box);
        registry?.register(widget.area, box);
      }
      _registry = registry;
    }
    _scheduleSync();
  }

  @override
  void didUpdateWidget(covariant _LatticeInputBlocker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final LatticeInputBlockerRegistry? registry = _registry;
    final RenderBox? box = _box;
    if (oldWidget.area != widget.area && registry != null && box != null) {
      registry.unregister(oldWidget.area, box);
      registry.register(widget.area, box);
    }
  }

  @override
  void dispose() {
    final LatticeInputBlockerRegistry? registry = _registry;
    final RenderBox? box = _box;
    if (registry != null && box != null) {
      registry.unregister(widget.area, box);
    }
    super.dispose();
  }

  void _scheduleSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sync();
    });
  }

  /// Re-reads the region's render box after layout and re-registers when
  /// the keyed subtree's box changed (element swaps, child type changes).
  void _sync() {
    final LatticeInputBlockerRegistry? registry = _registry;
    if (registry == null) return;
    final RenderBox? box =
        _boxKey.currentContext?.findRenderObject() as RenderBox?;
    if (identical(box, _box)) return;
    final RenderBox? previous = _box;
    if (previous != null) registry.unregister(widget.area, previous);
    _box = box;
    if (box != null && box.attached) registry.register(widget.area, box);
  }

  @override
  Widget build(BuildContext context) {
    _scheduleSync();
    return KeyedSubtree(key: _boxKey, child: widget.child);
  }
}
