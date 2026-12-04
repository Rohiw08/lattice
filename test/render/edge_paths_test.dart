import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

Node _node(String id, Offset position) {
  return Node(
    id: id,
    type: 'custom',
    position: position,
    size: const Size(100, 100),
  );
}

void main() {
  group('latticeEdgePath', () {
    test('bezier starts at source anchor and ends at target anchor', () {
      const source = Offset(0, 0);
      const target = Offset(200, 100);
      final path = latticeEdgePath(sourceAnchor: source, targetAnchor: target);

      final metrics = path.computeMetrics().toList();
      expect(metrics, hasLength(1));
      final metric = metrics.single;
      expect(metric.length, greaterThan(0));
      expect(
        metric.getTangentForOffset(0)!.position,
        offsetMoreOrLessEquals(source),
      );
      expect(
        metric.getTangentForOffset(metric.length)!.position,
        offsetMoreOrLessEquals(target),
      );
      // Rect.contains excludes the right/bottom edges, so inflate slightly
      // before asserting both anchors are covered.
      final Rect bounds = path.getBounds().inflate(0.5);
      expect(bounds.contains(source), isTrue);
      expect(bounds.contains(target), isTrue);
    });

    test('straight bounds equal the anchor segment bounds', () {
      const source = Offset(10, 20);
      const target = Offset(200, 100);
      final path = latticeEdgePath(
        sourceAnchor: source,
        targetAnchor: target,
        type: 'straight',
      );

      expect(path.getBounds(), equals(Rect.fromPoints(source, target)));
    });

    test('unknown type falls back to bezier', () {
      const source = Offset(0, 0);
      const target = Offset(200, 100);
      Offset bezierLength(String type) {
        final path = latticeEdgePath(
          sourceAnchor: source,
          targetAnchor: target,
          type: type,
        );
        return Offset(path.computeMetrics().single.length, 0);
      }

      expect(bezierLength('nope').dx, bezierLength('bezier').dx);
    });

    test('endpoint normals steer bezier tangents head-on', () {
      final path = latticeEdgePath(
        sourceAnchor: Offset.zero,
        targetAnchor: const Offset(0, 200),
        sourceNormal: const Offset(0, 1),
        targetNormal: const Offset(0, -1),
      );
      final metric = path.computeMetrics().single;

      final Tangent start = metric.getTangentForOffset(0)!;
      expect(start.vector.dx.abs(), lessThan(1e-9));
      expect(start.vector.dy, greaterThan(0));

      final Tangent end = metric.getTangentForOffset(metric.length)!;
      expect(end.vector.dx.abs(), lessThan(1e-9));
      expect(end.vector.dy, greaterThan(0));

      // Horizontal controls pull the curve sideways; vertical normals keep
      // the bounds on the anchor axis.
      expect(path.getBounds().width, lessThan(1e-9));
      expect(
        latticeEdgePath(
          sourceAnchor: Offset.zero,
          targetAnchor: const Offset(0, 200),
        ).getBounds().width,
        greaterThan(0),
      );
    });
  });

  group('EdgePathCache', () {
    Document buildDoc() {
      return Document(
        nodes: <String, Node>{
          'a': _node('a', const Offset(0, 0)),
          'b': _node('b', const Offset(300, 0)),
          'c': _node('c', const Offset(600, 0)),
        },
        edges: <String, Edge>{
          'e1': const Edge(
            id: 'e1',
            source: Endpoint(nodeId: 'a'),
            target: Endpoint(nodeId: 'b'),
          ),
          'e2': const Edge(
            id: 'e2',
            source: Endpoint(nodeId: 'b'),
            target: Endpoint(nodeId: 'c'),
          ),
          'e3': const Edge(
            id: 'e3',
            source: Endpoint(nodeId: 'a'),
            target: Endpoint(nodeId: 'c'),
          ),
        },
      );
    }

    test('syncTo computes paths with default center ports', () {
      final cache = EdgePathCache();
      cache.syncTo(buildDoc(), defaultOrigin: Offset.zero);

      expect(cache.recomputeCount, equals(3));
      final path = cache.pathFor('e1')!;
      final metrics = path.computeMetrics().toList();
      expect(metrics, hasLength(1));
      final metric = metrics.single;
      // a: rect (0,0,100,100) center-right = (100,50);
      // b: rect (300,0,100,100) center-left = (300,50).
      expect(
        metric.getTangentForOffset(0)!.position,
        offsetMoreOrLessEquals(const Offset(100, 50)),
      );
      expect(
        metric.getTangentForOffset(metric.length)!.position,
        offsetMoreOrLessEquals(const Offset(300, 50)),
      );
      expect(cache.boundsFor('e1'), equals(path.getBounds()));
    });

    test('syncTo resolves handle anchors when handleIds resolve', () {
      const a = Node(id: 'a', type: 'default', position: Offset(0, 0));
      const b = Node(id: 'b', type: 'default', position: Offset(300, 0));
      final doc = Document(
        nodes: const <String, Node>{'a': a, 'b': b},
        edges: const <String, Edge>{
          'e1': Edge(
            id: 'e1',
            source: Endpoint(nodeId: 'a', handleId: 'source'),
            target: Endpoint(nodeId: 'b', handleId: 'target'),
          ),
        },
      );
      final cache = EdgePathCache();
      cache.syncTo(doc, defaultOrigin: Offset.zero);

      final metric = cache.pathFor('e1')!.computeMetrics().single;
      // Default node size (160,44): source handle center at (80,44);
      // target handle center at (80,0) offset by b position.
      expect(
        metric.getTangentForOffset(0)!.position,
        offsetMoreOrLessEquals(const Offset(80, 44)),
      );
      expect(
        metric.getTangentForOffset(metric.length)!.position,
        offsetMoreOrLessEquals(const Offset(380, 0)),
      );
    });

    test('moving one node recomputes only connected edges', () {
      final cache = EdgePathCache();
      final doc = buildDoc();
      cache.syncTo(doc, defaultOrigin: Offset.zero);
      expect(cache.recomputeCount, equals(3));

      // Move c: only e2 (b->c) and e3 (a->c) change anchors.
      final moved = doc.withNode(_node('c', const Offset(600, 500)));
      cache.syncTo(moved, defaultOrigin: Offset.zero);

      expect(cache.recomputeCount, equals(5));
    });

    test('syncTo with no changes recomputes nothing', () {
      final cache = EdgePathCache();
      final doc = buildDoc();
      cache.syncTo(doc, defaultOrigin: Offset.zero);
      cache.syncTo(doc, defaultOrigin: Offset.zero);

      expect(cache.recomputeCount, equals(3));
    });

    test('invalidateEdges forces recompute on next syncTo', () {
      final cache = EdgePathCache();
      final doc = buildDoc();
      cache.syncTo(doc, defaultOrigin: Offset.zero);

      cache.invalidateEdges(<String>{'e1'});
      cache.syncTo(doc, defaultOrigin: Offset.zero);

      expect(cache.recomputeCount, equals(4));
    });

    test('removed edge drops path', () {
      final cache = EdgePathCache();
      final doc = buildDoc();
      cache.syncTo(doc, defaultOrigin: Offset.zero);
      expect(cache.pathFor('e3'), isNotNull);

      cache.syncTo(
        doc.withoutEdges(<String>{'e3'}),
        defaultOrigin: Offset.zero,
      );

      expect(cache.pathFor('e3'), isNull);
      expect(cache.boundsFor('e3'), isNull);
    });
  });

  group('latticeDashedPath', () {
    test('splits a straight line into dashes', () {
      final Path source = Path()
        ..moveTo(0, 0)
        ..lineTo(40, 0);
      final Path dashed = latticeDashedPath(source);
      expect(dashed.computeMetrics().length, greaterThan(1));
      for (final PathMetric metric in dashed.computeMetrics()) {
        expect(metric.length, lessThanOrEqualTo(5.001));
      }
    });

    test('phase shifts the first dash window', () {
      final Path source = Path()
        ..moveTo(0, 0)
        ..lineTo(100, 0);
      final Path a = latticeDashedPath(source, phase: 0);
      final Path b = latticeDashedPath(source, phase: 2.5);
      expect(a.getBounds(), isNot(equals(b.getBounds())));
    });

    test('phase wraps by the dash period', () {
      final Path source = Path()
        ..moveTo(0, 0)
        ..lineTo(100, 0);
      final Path a = latticeDashedPath(source, phase: 2.5);
      final Path b = latticeDashedPath(source, phase: 12.5);
      expect(b.getBounds(), equals(a.getBounds()));
    });
  });

  group('latticePatternDashedPath', () {
    Path line(double length) => Path()
      ..moveTo(0, 0)
      ..lineTo(length, 0);

    test('follows a dash/gap pattern', () {
      final Path dashed = latticePatternDashedPath(line(60), const <double>[
        10,
        5,
      ]);
      final List<PathMetric> metrics = dashed.computeMetrics().toList();
      expect(metrics, hasLength(4));
      for (final PathMetric metric in metrics) {
        expect(metric.length, closeTo(10, 0.001));
      }
    });

    test('odd-length patterns repeat to pair up', () {
      final Path dashed = latticePatternDashedPath(line(100), const <double>[
        8,
        4,
        2,
      ]);
      final List<double> lengths = <double>[
        for (final PathMetric metric in dashed.computeMetrics()) metric.length,
      ];
      // [8,4,2] doubles to [8,4,2,8,4,2]: dashes are 8, 2, 4 per 28px cycle.
      const List<double> expected = <double>[8, 2, 4, 8, 2, 4, 8, 2, 4, 8, 2];
      expect(lengths, hasLength(expected.length));
      for (int i = 0; i < expected.length; i++) {
        expect(lengths[i], closeTo(expected[i], 0.001));
      }
    });

    test('empty or non-positive patterns return the source', () {
      final Path source = line(40);
      expect(
        latticePatternDashedPath(source, const <double>[]).getBounds(),
        source.getBounds(),
      );
      expect(
        latticePatternDashedPath(source, const <double>[0, -2]).getBounds(),
        source.getBounds(),
      );
    });

    test('phase starts the pattern partway into the cycle', () {
      final Path source = line(20);
      final Path a = latticePatternDashedPath(source, const <double>[4, 4]);
      final Path b = latticePatternDashedPath(source, const <double>[
        4,
        4,
      ], phase: 4);
      expect(a.getBounds(), isNot(equals(b.getBounds())));
    });
  });

  group('latticeEdgeMidpoint', () {
    test('averages the resolved default-port anchors', () {
      final Map<String, Node> nodes = <String, Node>{
        'a': _node('a', Offset.zero),
        'b': _node('b', const Offset(300, 0)),
      };
      final Edge edge = Edge(
        id: 'e',
        source: const Endpoint(nodeId: 'a'),
        target: const Endpoint(nodeId: 'b'),
      );

      // a.size 100x100: centerRight (100,50); b: centerLeft (300,50).
      final Offset mid = latticeEdgeMidpoint(
        nodes,
        edge,
        defaultOrigin: Offset.zero,
      );
      expect(mid, equals(const Offset(200, 50)));
    });
  });
}
