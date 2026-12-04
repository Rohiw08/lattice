import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:lattice/src/canvas/lattice_camera.dart';
import 'package:lattice/src/canvas/lattice_theme.dart';
import 'package:lattice/src/document/lattice_viewport_value.dart';

/// Background pattern for the canvas pane.
enum BackgroundPattern {
  /// A dot at each grid intersection.
  dots,

  /// A small cross at each grid intersection.
  cross,

  /// Full grid lines.
  lines,

  /// Paint nothing.
  none,
}

/// Screen-space canvas background (dots or grid lines) derived from the
/// camera matrix.
///
/// The pattern comes from [style]; the paint colors come from the nearest
/// [LatticeThemeScope] background component (light fallback when mounted
/// standalone).
///
/// Watches ONLY [latticeCameraProvider]: camera ticks repaint it, but
/// document/selection/drag emissions never rebuild it. The painter's
/// [LatticeBackgroundPainter.shouldRepaint] compares the matrix instance,
/// so repaints happen only on matrix change.
class Background extends ConsumerWidget {
  /// Creates a background; defaults to a 24px dot grid painted from the
  /// theme.
  const Background({
    super.key,
    this.style = BackgroundPattern.dots,
    this.gap = 24,
    this.dotColor,
    this.lineColor,
    this.dotRadius,
    this.lineWidth,
    this.majorEvery,
    this.majorLineColor,
    this.majorLineWidth,
  });

  /// Pattern painted behind the canvas content.
  final BackgroundPattern style;

  /// Spacing between grid intersections in flow px.
  final double gap;

  /// Dot fill override; null inherits the theme background component.
  final Color? dotColor;

  /// Line/cross stroke override; null inherits the theme background
  /// component.
  final Color? lineColor;

  /// Dot radius override in screen px; null inherits the theme component.
  final double? dotRadius;

  /// Line/cross stroke width override in screen px; null inherits the
  /// theme component.
  final double? lineWidth;

  /// Major-line cadence override; null inherits the theme component.
  final int? majorEvery;

  /// Major line stroke override; null inherits the theme component.
  final Color? majorLineColor;

  /// Major line stroke width override; null inherits the theme component.
  final double? majorLineWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Matrix4 matrix = ref.watch(latticeCameraProvider);
    final LatticeTheme theme =
        LatticeThemeScope.maybeOf(context) ?? LatticeTheme.light();
    final BackgroundStyle background = theme.resolvedBackground;
    return SizedBox.expand(
      child: CustomPaint(
        painter: LatticeBackgroundPainter(
          matrix: matrix,
          style: style,
          gap: gap,
          dotColor: dotColor ?? background.dotColor,
          lineColor: lineColor ?? background.lineColor,
          dotRadius: dotRadius ?? background.dotRadius,
          lineWidth: lineWidth ?? background.lineWidth,
          majorEvery: majorEvery ?? background.majorEvery,
          majorLineColor: majorLineColor ?? background.majorLineColor,
          majorLineWidth: majorLineWidth ?? background.majorLineWidth,
        ),
      ),
    );
  }
}

/// Paints [style] in screen space: the grid spacing is [gap] scaled by
/// the camera zoom (clamped to 8..96px to avoid dot explosion at extreme
/// zooms), offset by the camera translation modulo the spacing. Dots use
/// [dotRadius] (constant in screen space); lines and cross arms use
/// [lineColor] at [lineWidth].
///
/// With [majorEvery] > 0 every Nth flow-lattice line uses the major paint
/// ([majorLineColor] over [lineColor], [majorLineWidth] over [lineWidth]).
/// Majority is keyed to the flow line index, so majors stay anchored to
/// the flow lattice while panning. Past the spacing clamp the painted
/// lattice no longer tracks flow coordinates, so majors are dropped and
/// every line stays minor.
class LatticeBackgroundPainter extends CustomPainter {
  LatticeBackgroundPainter({
    required this.matrix,
    required this.style,
    required this.gap,
    required this.dotColor,
    required this.lineColor,
    required this.dotRadius,
    this.lineWidth = 1.0,
    this.majorEvery = 0,
    this.majorLineColor,
    this.majorLineWidth,
  });

  final Matrix4 matrix;
  final BackgroundPattern style;
  final double gap;
  final Color dotColor;
  final Color lineColor;
  final double dotRadius;
  final double lineWidth;
  final int majorEvery;
  final Color? majorLineColor;
  final double? majorLineWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (style == BackgroundPattern.none) return;
    final ViewportValue viewport = ViewportValue.fromMatrix(matrix);
    final double zoom = viewport.zoom.isFinite ? viewport.zoom : 1.0;
    final double rawSpacing = gap * (zoom == 0 ? 1.0 : zoom);
    final double spacing = rawSpacing.clamp(8.0, 96.0);
    final double startX = _positiveMod(viewport.offset.dx, spacing);
    final double startY = _positiveMod(viewport.offset.dy, spacing);

    if (style == BackgroundPattern.dots) {
      final Paint paint = Paint()..color = dotColor;
      for (var x = startX; x <= size.width; x += spacing) {
        for (var y = startY; y <= size.height; y += spacing) {
          canvas.drawCircle(Offset(x, y), dotRadius, paint);
        }
      }
      return;
    }

    final Paint paint = Paint()
      ..color = lineColor
      ..strokeWidth = lineWidth;
    if (style == BackgroundPattern.cross) {
      // Arms are constant in screen space, like the dots.
      const double arm = _crossArm;
      for (var x = startX; x <= size.width; x += spacing) {
        for (var y = startY; y <= size.height; y += spacing) {
          canvas.drawLine(Offset(x - arm, y), Offset(x + arm, y), paint);
          canvas.drawLine(Offset(x, y - arm), Offset(x, y + arm), paint);
        }
      }
      return;
    }

    final bool majorsOn =
        majorEvery > 0 && spacing == rawSpacing && viewport.offset.isFinite;
    if (!majorsOn) {
      for (var x = startX; x <= size.width; x += spacing) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      }
      for (var y = startY; y <= size.height; y += spacing) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      }
      return;
    }

    final Paint majorPaint = Paint()
      ..color = majorLineColor ?? lineColor
      ..strokeWidth = majorLineWidth ?? lineWidth;
    // `startX` is the screen position of flow line
    // `floor(offset.dx / spacing)`; both axes count from there.
    final int firstIndexX = (viewport.offset.dx / spacing).floor();
    final int firstIndexY = (viewport.offset.dy / spacing).floor();
    var index = 0;
    for (var x = startX; x <= size.width; x += spacing, index++) {
      final Paint line = (index - firstIndexX) % majorEvery == 0
          ? majorPaint
          : paint;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    index = 0;
    for (var y = startY; y <= size.height; y += spacing, index++) {
      final Paint line = (index - firstIndexY) % majorEvery == 0
          ? majorPaint
          : paint;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(covariant LatticeBackgroundPainter oldDelegate) {
    return !identical(matrix, oldDelegate.matrix) ||
        style != oldDelegate.style ||
        gap != oldDelegate.gap ||
        dotColor != oldDelegate.dotColor ||
        lineColor != oldDelegate.lineColor ||
        dotRadius != oldDelegate.dotRadius ||
        lineWidth != oldDelegate.lineWidth ||
        majorEvery != oldDelegate.majorEvery ||
        majorLineColor != oldDelegate.majorLineColor ||
        majorLineWidth != oldDelegate.majorLineWidth;
  }
}

double _positiveMod(double value, double mod) {
  if (!value.isFinite || mod <= 0) return 0.0;
  return value - (value / mod).floor() * mod;
}

/// Half-length of each cross arm in screen px.
const double _crossArm = 3.0;
