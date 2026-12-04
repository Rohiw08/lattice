import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lattice/src/lattice_src.dart';

void main() {
  group('portWorldPosition', () {
    test('resolves an explicit handle center in flow space', () {
      final controller = LatticeController(
        initialNodes: <Node>[
          const Node(
            id: 'a',
            type: 'custom',
            position: Offset(100, 100),
            handles: <String, Handle>{
              'out': Handle(
                id: 'out',
                type: HandleType.source,
                position: Offset(77, 38),
              ),
            },
          ),
        ],
      );
      addTearDown(controller.dispose);

      // 6x6 default handle: topLeft + position + size/2.
      expect(
        controller.portWorldPosition('a', 'out'),
        equals(const Offset(180, 141)),
      );
    });

    test('resolves synthesized default handles', () {
      final controller = LatticeController(
        initialNodes: <Node>[
          const Node(id: 'a', type: 'default', position: Offset(100, 100)),
        ],
      );
      addTearDown(controller.dispose);

      expect(
        controller.portWorldPosition('a', 'source'),
        equals(const Offset(180, 144)),
      );
      expect(
        controller.portWorldPosition('a', 'target'),
        equals(const Offset(180, 100)),
      );
    });

    test('includes parent offsets', () {
      final controller = LatticeController(
        initialNodes: <Node>[
          const Node(
            id: 'p',
            type: 'group',
            position: Offset(50, 30),
            size: Size(300, 300),
          ),
          const Node(
            id: 'c',
            type: 'default',
            position: Offset(10, 20),
            parentId: 'p',
          ),
        ],
      );
      addTearDown(controller.dispose);

      // Child absolute topLeft = (60, 50); synthesized source at
      // bottom-center (80, 44) of the 160x44 default node.
      expect(
        controller.portWorldPosition('c', 'source'),
        equals(const Offset(140, 94)),
      );
    });

    test('unknown node, unknown handle, or handle-less type is null', () {
      final controller = LatticeController(
        initialNodes: <Node>[
          const Node(id: 'a', type: 'custom', position: Offset(100, 100)),
        ],
      );
      addTearDown(controller.dispose);

      expect(controller.portWorldPosition('missing', 'out'), isNull);
      expect(controller.portWorldPosition('a', 'out'), isNull);
      expect(controller.portWorldPosition('a', 'source'), isNull);
    });

    test('tracks document edits', () {
      final controller = LatticeController(
        initialNodes: <Node>[
          const Node(id: 'a', type: 'default', position: Offset(100, 100)),
        ],
      );
      addTearDown(controller.dispose);

      controller.moveNodes(<String, Offset>{'a': const Offset(200, 100)});
      expect(
        controller.portWorldPosition('a', 'source'),
        equals(const Offset(280, 144)),
      );
    });
  });
}
