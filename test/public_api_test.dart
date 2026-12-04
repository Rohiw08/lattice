import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The frozen public API of `package:lattice/lattice.dart`.
///
/// Adding or removing a name here is a breaking change to the package's
/// public surface and must be a deliberate, standalone decision.
const List<String> _frozenPublicApi = <String>[
  'LatticeCanvas',
  'LatticeController',
  'LatticeScope',
  'ViewportValue',
  'Node',
  'NodeExtent',
  'ParentExtent',
  'CoordinateExtent',
  'Edge',
  'EdgeMarker',
  'Handle',
  'HandleType',
  'Endpoint',
  'Document',
  'ConnectionValidator',
  'ConnectionRejected',
  'Selection',
  'DragState',
  'DeletedElements',
  'LatticeOptions',
  'LatticeTheme',
  'LatticeCallbacks',
  'TapDetails',
  'TapTarget',
  'NodeStyle',
  'EdgeStyle',
  'EdgeLabelStyle',
  'HandleStyle',
  'BackgroundStyle',
  'BackgroundPattern',
  'MinimapStyle',
  'SelectionStyle',
  'ResizeHandleStyle',
  'ConnectionStyle',
  'CursorStyle',
  'ResizeHandle',
  'Panel',
  'PanelPosition',
  'ToolbarPosition',
  'ToolbarAlign',
  'NodeToolbar',
  'EdgeToolbar',
  'Controls',
  'Minimap',
  'Background',
  'LatticeShortcuts',
  'LiveRegion',
  'EdgeLabelBuilder',
  'EdgeBuilder',
  'EdgeGeometry',
  'ConnectionLine',
  'ConnectionLineBuilder',
  'MinimapNodeBuilder',
  'NodeBuilder',
  'HandleBuilder',
  'NodeDragHandle',
  'NoWheel',
  'NoPan',
  'NoDrag',
  'EncodeNodeData',
  'DecodeNodeData',
  'latticeDocumentProvider',
  'latticeSelectionProvider',
  'latticeDragProvider',
  'latticeHoverProvider',
  'latticeNodesProvider',
  'latticeEdgesProvider',
  'latticeViewportProvider',
  'latticeNodeProvider',
  'latticeEdgeProvider',
  'latticeNodeConnectionsProvider',
  'latticeNodeDataProvider',
  'latticeCameraProvider',
  'latticeCullProvider',
  'latticeLockProvider',
];

void main() {
  final String source = File('lib/lattice.dart').readAsStringSync();

  test('lib/lattice.dart has exactly one export directive', () {
    final int count = RegExp(
      r'^\s*export\s',
      multiLine: true,
    ).allMatches(source).length;
    expect(
      count,
      equals(1),
      reason:
          'lib/lattice.dart must expose the public API through exactly '
          'one export directive, found $count.',
    );
  });

  test('lib/lattice.dart exports exactly the frozen public API', () {
    final Match? match = RegExp(
      r"export\s+'[^']+'\s+show\s+([^;]*);",
    ).firstMatch(source);
    expect(
      match,
      isNotNull,
      reason:
          'expected one `export ... show ...;` directive in '
          'lib/lattice.dart.',
    );

    final Set<String> actual = match!
        .group(1)!
        .split(',')
        .map((String name) => name.trim())
        .where((String name) => name.isNotEmpty)
        .toSet();
    final Set<String> expected = _frozenPublicApi.toSet();

    final List<String> missing = expected.difference(actual).toList()..sort();
    final List<String> unlisted = actual.difference(expected).toList()..sort();

    expect(
      <String>[...missing, ...unlisted],
      isEmpty,
      reason:
          'Public API drift in lib/lattice.dart — '
          'missing: $missing; unlisted additions: $unlisted.',
    );
  });
}
