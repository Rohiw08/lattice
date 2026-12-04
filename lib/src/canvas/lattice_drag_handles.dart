import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Node-local rects of mounted [NodeDragHandle] markers, by node id.
///
/// Node shells register one rect per marker; the gesture router only
/// starts a drag on a `dragHandle` node when the press lies inside one
/// of its rects.
class LatticeDragHandleRegistry extends Notifier<Map<String, Set<Rect>>> {
  bool _disposed = false;

  @override
  Map<String, Set<Rect>> build() {
    ref.onDispose(() => _disposed = true);
    return const <String, Set<Rect>>{};
  }

  void register(String nodeId, Rect rect) {
    if (_disposed) return;
    final Set<Rect> current = state[nodeId] ?? const <Rect>{};
    if (current.contains(rect)) return;
    state = <String, Set<Rect>>{
      ...state,
      nodeId: <Rect>{...current, rect},
    };
  }

  void unregister(String nodeId, Rect rect) {
    if (_disposed) return;
    final Set<Rect>? current = state[nodeId];
    if (current == null || !current.contains(rect)) return;
    final Set<Rect> next = Set<Rect>.of(current)..remove(rect);
    final Map<String, Set<Rect>> nextMap = Map<String, Set<Rect>>.of(state);
    if (next.isEmpty) {
      nextMap.remove(nodeId);
    } else {
      nextMap[nodeId] = next;
    }
    state = nextMap;
  }
}

final latticeDragHandlesProvider =
    NotifierProvider<LatticeDragHandleRegistry, Map<String, Set<Rect>>>(
      LatticeDragHandleRegistry.new,
    );
