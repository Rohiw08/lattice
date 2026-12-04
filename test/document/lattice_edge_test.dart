import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

void main() {
  group('Edge markers', () {
    test('markers survive JSON and equality', () {
      const Edge edge = Edge(
        id: 'e',
        source: Endpoint(nodeId: 'a'),
        target: Endpoint(nodeId: 'b'),
        markerStart: EdgeMarker.arrow,
        markerEnd: EdgeMarker.arrowClosed,
      );
      final Edge decoded = Edge.fromJson(edge.toJson());
      expect(decoded, edge);
      expect(decoded.markerStart, EdgeMarker.arrow);
      expect(decoded.markerEnd, EdgeMarker.arrowClosed);
      expect(decoded.hashCode, edge.hashCode);
    });

    test('absent markers decode to null', () {
      const Edge edge = Edge(
        id: 'e',
        source: Endpoint(nodeId: 'a'),
        target: Endpoint(nodeId: 'b'),
      );
      final Edge decoded = Edge.fromJson(edge.toJson());
      expect(decoded.markerStart, isNull);
      expect(decoded.markerEnd, isNull);
      expect(decoded, edge);
    });

    test('unknown marker names decode to null', () {
      final Map<String, Object?> json = <String, Object?>{
        'id': 'e',
        'source': <String, Object?>{'nodeId': 'a', 'handleId': null},
        'target': <String, Object?>{'nodeId': 'b', 'handleId': null},
        'markerEnd': 'unknown',
      };
      expect(Edge.fromJson(json).markerEnd, isNull);
    });
  });

  group('Edge style', () {
    const Edge plain = Edge(
      id: 'e',
      source: Endpoint(nodeId: 'a'),
      target: Endpoint(nodeId: 'b'),
    );

    test('defaults leave every style override unset', () {
      expect(plain.color, isNull);
      expect(plain.width, isNull);
      expect(plain.dash, isNull);
      expect(plain.labelColor, isNull);
      expect(plain.labelBackground, isNull);
    });

    test('style overrides survive JSON and equality', () {
      const Edge edge = Edge(
        id: 'e',
        source: Endpoint(nodeId: 'a'),
        target: Endpoint(nodeId: 'b'),
        color: Color(0xFFFF0000),
        width: 3.5,
        dash: <double>[6, 3],
        labelColor: Color(0xFF00FF00),
        labelBackground: Color(0xFF0000FF),
      );
      final Edge decoded = Edge.fromJson(edge.toJson());
      expect(decoded, edge);
      expect(decoded.hashCode, edge.hashCode);
      expect(decoded.color, const Color(0xFFFF0000));
      expect(decoded.width, 3.5);
      expect(decoded.dash, <double>[6, 3]);
      expect(decoded.labelColor, const Color(0xFF00FF00));
      expect(decoded.labelBackground, const Color(0xFF0000FF));
    });

    test('copyWith replaces and clears style overrides', () {
      final Edge styled = plain.copyWith(
        color: const Color(0xFF112233),
        dash: const <double>[2, 2],
      );
      expect(styled.color, const Color(0xFF112233));
      expect(styled.dash, const <double>[2, 2]);
      final Edge cleared = styled.copyWith(color: null, dash: null);
      expect(cleared.color, isNull);
      expect(cleared.dash, isNull);
      expect(styled.color, const Color(0xFF112233));
    });

    test('dash equality is element-wise', () {
      final Edge a = plain.copyWith(dash: const <double>[4, 2]);
      final Edge b = plain.copyWith(dash: const <double>[4, 2]);
      final Edge c = plain.copyWith(dash: const <double>[4, 3]);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });

    test('absurd JSON values decode defensively', () {
      final Map<String, Object?> json = <String, Object?>{
        'id': 'e',
        'source': <String, Object?>{'nodeId': 'a', 'handleId': null},
        'target': <String, Object?>{'nodeId': 'b', 'handleId': null},
        'color': 'red',
        'width': -2,
        'dash': <Object?>[4, 'x', -1],
        'labelColor': 3.5,
        'markerColor': true,
      };
      final Edge decoded = Edge.fromJson(json);
      expect(decoded.color, isNull);
      expect(decoded.width, isNull);
      expect(decoded.dash, isNull);
      expect(decoded.labelColor, isNull);
      expect(decoded.markerColor, isNull);
    });

    test('marker color survives JSON and copyWith', () {
      final Edge styled = plain.copyWith(markerColor: const Color(0xFF445566));
      expect(styled.markerColor, const Color(0xFF445566));
      final Edge decoded = Edge.fromJson(styled.toJson());
      expect(decoded, styled);
      expect(decoded.hashCode, styled.hashCode);
      expect(styled.copyWith(markerColor: null).markerColor, isNull);
    });
  });
}
