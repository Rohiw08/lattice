import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

const Color _line = Color(0xFFEEEEEE);
const Color _major = Color(0xFF8888AA);
const Color _dot = Color(0xFF91919A);

LatticeBackgroundPainter _painter({
  BackgroundPattern style = BackgroundPattern.lines,
  Matrix4? matrix,
  double gap = 24,
  double lineWidth = 1.0,
  int majorEvery = 0,
  Color? majorLineColor,
  double? majorLineWidth,
}) {
  return LatticeBackgroundPainter(
    matrix: matrix ?? Matrix4.identity(),
    style: style,
    gap: gap,
    dotColor: _dot,
    lineColor: _line,
    dotRadius: 1.0,
    lineWidth: lineWidth,
    majorEvery: majorEvery,
    majorLineColor: majorLineColor,
    majorLineWidth: majorLineWidth,
  );
}

void main() {
  group('background grid strokes', () {
    test('lineWidth sets the stroke width of every grid line', () {
      final canvas = _StrokeRecordingCanvas();
      _painter(lineWidth: 3).paint(canvas, const Size(100, 100));

      // Identity camera at gap 24: 5 vertical + 5 horizontal lines.
      expect(canvas.strokes, hasLength(10));
      for (final _Stroke stroke in canvas.strokes) {
        expect(stroke.color, _line.toARGB32());
        expect(stroke.width, 3.0);
      }
    });

    test('cross arms use lineWidth too', () {
      final canvas = _StrokeRecordingCanvas();
      _painter(
        style: BackgroundPattern.cross,
        lineWidth: 2.5,
      ).paint(canvas, const Size(100, 100));

      expect(canvas.strokes, hasLength(50));
      for (final _Stroke stroke in canvas.strokes) {
        expect(stroke.width, 2.5);
      }
    });

    test('majorEvery paints every Nth flow line with the major paint', () {
      final canvas = _StrokeRecordingCanvas();
      _painter(
        majorEvery: 2,
        majorLineColor: _major,
        majorLineWidth: 2.5,
      ).paint(canvas, const Size(100, 100));

      final List<_Stroke> majors = canvas.strokes
          .where((_Stroke s) => s.color == _major.toARGB32())
          .toList();
      final List<_Stroke> minors = canvas.strokes
          .where((_Stroke s) => s.color == _line.toARGB32())
          .toList();

      // Flow lattice 0..4 on both axes: even indices are major.
      expect(majors, hasLength(6));
      expect(minors, hasLength(4));
      for (final _Stroke stroke in majors) {
        expect(stroke.width, 2.5);
      }
      for (final _Stroke stroke in minors) {
        expect(stroke.width, 1.0);
      }
    });

    test('majority follows the flow lattice index while panning', () {
      // Offset -37 with pitch 24 starts the visible lattice at flow line 2.
      final canvas = _StrokeRecordingCanvas();
      _painter(
        matrix: Matrix4.translationValues(-37, 0, 0),
        majorEvery: 2,
        majorLineColor: _major,
      ).paint(canvas, const Size(100, 100));

      // Vertical lines land at 11, 35, 59, 83 (flow indices 2..5):
      // even indices (11, 59) are major even though they are not at the
      // screen-space edges.
      final Set<double> majorXs = canvas.strokes
          .where(
            (_Stroke s) => s.color == _major.toARGB32() && s.a.dx == s.b.dx,
          )
          .map((_Stroke s) => s.a.dx)
          .toSet();
      expect(majorXs, <double>{11.0, 59.0});

      final Set<double> majorYs = canvas.strokes
          .where(
            (_Stroke s) => s.color == _major.toARGB32() && s.a.dy == s.b.dy,
          )
          .map((_Stroke s) => s.a.dy)
          .toSet();
      expect(majorYs, <double>{0.0, 48.0, 96.0});
    });

    test('clamped spacing drops majors: lines stay uniform', () {
      // Zoom 5 is past the 96px spacing clamp, so the painted lattice no
      // longer tracks flow indices; major/minor distinction would drift.
      final canvas = _StrokeRecordingCanvas();
      _painter(
        matrix: Matrix4.diagonal3Values(5, 5, 1),
        majorEvery: 2,
        majorLineColor: _major,
        majorLineWidth: 2.5,
      ).paint(canvas, const Size(100, 100));

      expect(canvas.strokes, isNotEmpty);
      for (final _Stroke stroke in canvas.strokes) {
        expect(stroke.color, _line.toARGB32());
        expect(stroke.width, 1.0);
      }
    });
  });

  group('Background grid overrides', () {
    LatticeBackgroundPainter painterOf(WidgetTester tester) {
      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byWidgetPredicate(
          (Widget w) =>
              w is CustomPaint && w.painter is LatticeBackgroundPainter,
        ),
      );
      return paint.painter! as LatticeBackgroundPainter;
    }

    Future<void> pumpBackground(WidgetTester tester, Widget background) async {
      final controller = LatticeController(
        initialNodes: const <Node>[
          Node(id: 'a', type: 'default', position: Offset.zero),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: LatticeCanvas(
            controller: controller,
            overlays: <Widget>[background],
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('per-instance grid overrides win over the theme', (
      tester,
    ) async {
      await pumpBackground(
        tester,
        const Background(
          style: BackgroundPattern.lines,
          lineWidth: 3,
          majorEvery: 4,
          majorLineColor: _major,
          majorLineWidth: 5,
        ),
      );

      final LatticeBackgroundPainter painter = painterOf(tester);
      expect(painter.lineWidth, 3.0);
      expect(painter.majorEvery, 4);
      expect(painter.majorLineColor, _major);
      expect(painter.majorLineWidth, 5.0);
    });

    testWidgets('unset grid overrides fall back to the theme', (tester) async {
      await pumpBackground(
        tester,
        const Background(style: BackgroundPattern.lines),
      );

      final BackgroundStyle theme = LatticeTheme.light().resolvedBackground;
      final LatticeBackgroundPainter painter = painterOf(tester);
      expect(painter.lineWidth, theme.lineWidth);
      expect(painter.majorEvery, theme.majorEvery);
      expect(painter.majorLineColor, theme.majorLineColor);
      expect(painter.majorLineWidth, theme.majorLineWidth);
    });

    test('style equality includes the grid fields', () {
      const BackgroundStyle base = BackgroundStyle(
        dotColor: _dot,
        lineColor: _line,
        dotRadius: 1.0,
      );
      const BackgroundStyle thick = BackgroundStyle(
        dotColor: _dot,
        lineColor: _line,
        dotRadius: 1.0,
        lineWidth: 2.0,
      );
      expect(base, isNot(equals(thick)));
      expect(
        base,
        equals(
          const BackgroundStyle(
            dotColor: _dot,
            lineColor: _line,
            dotRadius: 1.0,
          ),
        ),
      );
    });
  });
}

/// Recorded stroke paint values of one [Canvas.drawLine] call.
class _Stroke {
  const _Stroke(this.a, this.b, this.color, this.width);

  final Offset a;
  final Offset b;

  /// ARGB value: `Paint.color` round-trips through float32, so `Color`
  /// equality is too strict for recorded paints.
  final int color;
  final double width;
}

class _StrokeRecordingCanvas implements Canvas {
  final List<_Stroke> strokes = <_Stroke>[];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    strokes.add(_Stroke(p1, p2, paint.color.toARGB32(), paint.strokeWidth));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
