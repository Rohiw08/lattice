import 'package:flutter/widgets.dart';

/// Overlay anchor for a [Panel] inside a [Stack].
enum PanelPosition {
  /// Top-left corner.
  topLeft,

  /// Top edge, horizontally centered.
  topCenter,

  /// Top-right corner.
  topRight,

  /// Left edge, vertically centered.
  centerLeft,

  /// Right edge, vertically centered.
  centerRight,

  /// Bottom-left corner.
  bottomLeft,

  /// Bottom edge, horizontally centered.
  bottomCenter,

  /// Bottom-right corner.
  bottomRight,
}

/// Zero-state overlay panel: positions [child] at [position] via a single
/// [Positioned] parent.
///
/// Must mount inside a [Stack] (the canvas pane stack or any overlay
/// stack). Pure layout — no state, no providers, no listeners.
class Panel extends StatelessWidget {
  /// Places [child] at [position] with a 16px inset.
  const Panel({super.key, required this.position, required this.child});

  /// Anchor within the surrounding stack.
  final PanelPosition position;

  /// Content to position; it sizes itself.
  final Widget child;

  static const double _margin = 16.0;

  @override
  Widget build(BuildContext context) {
    switch (position) {
      case PanelPosition.topLeft:
        return Positioned(top: _margin, left: _margin, child: child);
      case PanelPosition.topCenter:
        return Positioned(
          top: _margin,
          left: 0,
          right: 0,
          child: Center(child: child),
        );
      case PanelPosition.topRight:
        return Positioned(top: _margin, right: _margin, child: child);
      case PanelPosition.centerLeft:
        return Positioned(
          left: _margin,
          top: 0,
          bottom: 0,
          child: Center(child: child),
        );
      case PanelPosition.centerRight:
        return Positioned(
          right: _margin,
          top: 0,
          bottom: 0,
          child: Center(child: child),
        );
      case PanelPosition.bottomLeft:
        return Positioned(bottom: _margin, left: _margin, child: child);
      case PanelPosition.bottomCenter:
        return Positioned(
          bottom: _margin,
          left: 0,
          right: 0,
          child: Center(child: child),
        );
      case PanelPosition.bottomRight:
        return Positioned(bottom: _margin, right: _margin, child: child);
    }
  }
}
