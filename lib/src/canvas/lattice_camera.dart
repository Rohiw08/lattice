import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:lattice/src/document/lattice_viewport_value.dart';

/// Matrix-owned camera for a lattice canvas session.
///
/// The provider state IS the flow→screen matrix. [setViewport], [panBy],
/// and [zoomBy] only ever rewrite the matrix; they never touch the document.
/// [viewport] derives a [ViewportValue] from the current matrix.
class LatticeCameraController extends Notifier<Matrix4> {
  final StreamController<void> _settledController =
      StreamController<void>.broadcast();
  Timer? _settleTimer;

  @override
  Matrix4 build() {
    ref.onDispose(() {
      _settleTimer?.cancel();
      _settledController.close();
    });
    return Matrix4.identity();
  }

  @override
  set state(Matrix4 value) {
    if (value == state) return;
    super.state = value;
    _armSettleTimer();
  }

  /// Replaces the matrix with [v]'s flow→screen transform.
  void setViewport(ViewportValue v) {
    if (v == viewport) return;
    state = v.toMatrix();
  }

  /// Post-translates by the screen-space [delta], so mapped content
  /// follows the finger.
  void panBy(Offset delta) {
    if (delta == Offset.zero) return;
    state = Matrix4.translationValues(delta.dx, delta.dy, 0) * state;
  }

  /// Scales about [focal] (default origin), keeping the focal screen
  /// point fixed.
  void zoomBy(double factor, {Offset? focal}) {
    if (factor == 1.0) return;
    final Offset f = focal ?? Offset.zero;
    state =
        (Matrix4.identity()
          ..translateByDouble(f.dx, f.dy, 0.0, 1.0)
          ..scaleByDouble(factor, factor, factor, 1.0)
          ..translateByDouble(-f.dx, -f.dy, 0.0, 1.0)) *
        state;
  }

  /// The current matrix expressed as pan/zoom.
  ViewportValue get viewport => ViewportValue.fromMatrix(state);

  /// Broadcast stream firing after 100ms without a matrix change.
  Stream<void> get settled => _settledController.stream;

  void _armSettleTimer() {
    _settleTimer?.cancel();
    _settleTimer = Timer(const Duration(milliseconds: 100), () {
      if (_settledController.isClosed) return;
      _settledController.add(null);
      ref.read(latticeViewportRevisionProvider.notifier).bump();
    });
  }
}

/// The flow→screen matrix for the session; the canvas renders through it.
final latticeCameraProvider =
    NotifierProvider<LatticeCameraController, Matrix4>(
      LatticeCameraController.new,
    );

/// Increments once per camera settle (and thus at most once per gesture
/// burst). Cull-dependent layers watch it to re-run their visibility pass
/// without rebuilding on every camera tick.
class LatticeViewportRevision extends Notifier<int> {
  @override
  int build() => 0;

  /// Marks a settle, so cull-dependent layers re-run their visibility pass.
  void bump() {
    state = state + 1;
  }
}

/// Revision counter bumped once per camera settle.
final latticeViewportRevisionProvider =
    NotifierProvider<LatticeViewportRevision, int>(LatticeViewportRevision.new);
