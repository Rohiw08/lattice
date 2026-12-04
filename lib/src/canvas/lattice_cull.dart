import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lattice/src/canvas/lattice_camera.dart';
import 'package:lattice/src/canvas/lattice_spatial_index.dart';
import 'package:lattice/src/document/lattice_document.dart';
import 'package:lattice/src/document/lattice_node.dart';
import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/session_providers.dart';
import 'package:lattice/src/internal/equality.dart';

/// Pane size in logical px, published by [LatticeCanvas] from its
/// `LayoutBuilder` constraints on every layout. `null` before first layout.
class LatticePaneSizeController extends Notifier<Size?> {
  @override
  Size? build() => null;

  /// Publishes the pane size; unchanged sizes emit nothing.
  void set(Size? size) {
    if (state != size) state = size;
  }
}

/// Pane size in logical px, or null before the first layout.
final latticePaneSizeProvider =
    NotifierProvider<LatticePaneSizeController, Size?>(
      LatticePaneSizeController.new,
    );

/// Resolves the visible node id set for the canvas pane.
///
/// Hot path rules (binding): cull resolves on camera settle, pane resize,
/// or structural change (document/selection/drag start) only — never per
/// camera tick and never per drag frame. The controller reads the camera
/// matrix with `ref.read` and subscribes to the camera `settled` stream; it
/// never `ref.watch`es the matrix, so per-tick matrix writes notify nobody.
/// Visibility uses the owned [LatticeSpatialIndex] plus direct rect math —
/// never a per-candidate full-map copy.
class LatticeCullController extends Notifier<Set<String>> {
  final LatticeSpatialIndex _index = LatticeSpatialIndex();

  StreamSubscription<void>? _settledSub;
  bool _disposed = false;

  @override
  Set<String> build() {
    ref.listen<Document>(latticeDocumentProvider, (_, _) => refresh());
    ref.listen<Selection>(latticeSelectionProvider, (_, _) => refresh());
    // Drag ticks mutate live geometry, not the id set; refresh only when a
    // session starts/ends or its ids change, not on every frame.
    ref.listen<({Set<String> ids, bool active})>(
      latticeDragProvider.select(
        (DragState drag) => (ids: drag.ids, active: drag.isActive),
      ),
      (_, _) => refresh(),
    );
    ref.listen<Size?>(latticePaneSizeProvider, (_, _) => refresh());
    _settledSub = ref.read(latticeCameraProvider.notifier).settled.listen((_) {
      if (!_disposed) refresh();
    });
    ref.onDispose(() {
      _disposed = true;
      _settledSub?.cancel();
      _settledSub = null;
    });

    final Map<String, Node> nodes = ref.read(latticeDocumentProvider).nodes;
    _index.sync(nodes, defaultOrigin: Offset.zero);
    // The canvas publishes its pane size and forces the first refresh in
    // the mount post-frame. Until then nothing is known visible, so start
    // empty: returning every id would build a shell for every node in the
    // first frame (6s at 2500 nodes) only to throw them away.
    return const <String>{};
  }

  /// Recomputes the visible id set: index hits for the visible flow rect
  /// ∪ selected ids ∪ drag ids, pruned to ids still in the document.
  ///
  /// The visible flow rect inverts the camera matrix over the pane rect
  /// (`MatrixUtils.inverseTransformRect`). With no pane size yet, keeps
  /// the full id set. Skips emission when the set is content-equal.
  /// `force` additionally performs a full index rebuild.
  void refresh({bool force = false}) {
    final Map<String, Node> nodes = ref.read(latticeDocumentProvider).nodes;
    _index.sync(nodes, defaultOrigin: Offset.zero, force: force);

    final Size? paneSize = ref.read(latticePaneSizeProvider);
    Set<String> visible;
    if (paneSize == null) {
      visible = Set<String>.of(nodes.keys);
    } else {
      final Rect screenRect = Offset.zero & paneSize;
      final Matrix4 matrix = ref.read(latticeCameraProvider);
      final Rect flowRect = MatrixUtils.inverseTransformRect(
        matrix,
        screenRect,
      );
      visible = _index.queryNodes(flowRect);
    }
    visible.addAll(ref.read(latticeSelectionProvider).nodes);
    visible.addAll(ref.read(latticeDragProvider).ids);
    visible.removeWhere(
      (String id) => !nodes.containsKey(id) || nodes[id]!.hidden == true,
    );

    if (setsEqual(visible, state)) return;
    state = visible;
  }
}

/// Ids the canvas should build: visible, selected, and dragging nodes.
final latticeCullProvider =
    NotifierProvider<LatticeCullController, Set<String>>(
      LatticeCullController.new,
    );
