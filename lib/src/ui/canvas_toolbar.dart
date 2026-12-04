import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:lattice/src/canvas/lattice_controller.dart';
import 'package:lattice/src/canvas/lattice_lock.dart';
import 'package:lattice/src/canvas/lattice_scope.dart';
import 'package:lattice/src/document/session_providers.dart';

/// Undo / redo / zoom / fit / lock controls for a lattice canvas.
///
/// A shrink-wrapped column of [IconButton]s, intended as a
/// [LatticeCanvas] overlay (e.g. inside a [Panel]). All actions go
/// through controller verbs: undo/redo walk the session history, zoom-in/out
/// scale the camera about the pane center, fit frames the document, and the
/// lock toggle flips [latticeLockProvider]. Undo and redo enable only when
/// the corresponding history stack is non-empty (matching the keyboard
/// shortcuts); zoom and fit disable while locked or while the canvas is
/// non-interactive (the verbs are gated too); the lock toggle stays enabled.
///
/// Must mount under a [LatticeScope] (a [LatticeCanvas] provides one).
///
/// The `show*` flags (`showZoom` / `showFitView` / `showInteractive`)
/// compose the control groups: hidden groups mount nothing (no disabled
/// placeholders), and every flag defaults to
/// true.
class Controls extends ConsumerWidget {
  /// Creates the control column; every group is shown by default.
  const Controls({
    super.key,
    this.showUndo = true,
    this.showRedo = true,
    this.showZoom = true,
    this.showFitView = true,
    this.showInteractive = true,
  });

  /// Show the undo button.
  final bool showUndo;

  /// Show the redo button.
  final bool showRedo;

  /// Show the zoom-in and zoom-out buttons.
  final bool showZoom;

  /// Show the fit-view button.
  final bool showFitView;

  /// Show the interactive (lock) toggle.
  final bool showInteractive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final LatticeController controller = LatticeScope.of(context);
    final bool locked = ref.watch(latticeLockProvider);
    final bool enabled = !locked && controller.options.interactive;
    // History stacks live on the controller; every verb that can change
    // their availability replaces the document, so watching it keeps the
    // undo/redo enablement in sync.
    ref.watch(latticeDocumentProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (showUndo)
          IconButton(
            key: const ValueKey<String>('latticeUndo'),
            icon: const Icon(Icons.undo),
            tooltip: 'Undo',
            onPressed: controller.canUndo ? controller.undo : null,
          ),
        if (showRedo)
          IconButton(
            key: const ValueKey<String>('latticeRedo'),
            icon: const Icon(Icons.redo),
            tooltip: 'Redo',
            onPressed: controller.canRedo ? controller.redo : null,
          ),
        if (showZoom) ...<Widget>[
          IconButton(
            key: const ValueKey<String>('latticeZoomIn'),
            icon: const Icon(Icons.zoom_in),
            tooltip: 'Zoom in',
            onPressed: enabled ? controller.zoomIn : null,
          ),
          IconButton(
            key: const ValueKey<String>('latticeZoomOut'),
            icon: const Icon(Icons.zoom_out),
            tooltip: 'Zoom out',
            onPressed: enabled ? controller.zoomOut : null,
          ),
        ],
        if (showFitView)
          IconButton(
            key: const ValueKey<String>('latticeFitView'),
            icon: const Icon(Icons.fit_screen),
            tooltip: 'Fit view',
            onPressed: enabled ? controller.fitView : null,
          ),
        if (showInteractive)
          IconButton(
            key: const ValueKey<String>('latticeLock'),
            icon: Icon(locked ? Icons.lock : Icons.lock_open),
            tooltip: locked ? 'Unlock' : 'Lock',
            onPressed: controller.toggleLock,
          ),
      ],
    );
  }
}
