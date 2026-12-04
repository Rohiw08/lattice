import 'package:lattice/src/document/lattice_document.dart';
import 'package:lattice/src/document/lattice_edge.dart';

/// Nodes with no incident edge, in document order.
///
/// Visibility-independent: hidden nodes participate in the connectivity
/// check like any other node.
Set<String> latticeOrphanNodes(Document doc) {
  final Set<String> connected = <String>{};
  for (final Edge edge in doc.edges.values) {
    connected.add(edge.source.nodeId);
    connected.add(edge.target.nodeId);
  }
  return <String>{
    for (final String id in doc.nodes.keys)
      if (!connected.contains(id)) id,
  };
}

/// Whether [latticeFindCycles] reports at least one directed cycle.
bool latticeHasCycles(Document doc) => latticeFindCycles(doc).isNotEmpty;

/// Directed cycles as strongly connected components (Tarjan), where a
/// component counts only with two or more nodes or with a self-loop.
///
/// Visibility-independent: hidden nodes and edges participate. Edges
/// whose endpoints are not in the document are ignored. Components are
/// returned sorted by their smallest node id for deterministic output.
List<Set<String>> latticeFindCycles(Document doc) {
  final Map<String, List<String>> adjacency = <String, List<String>>{
    for (final String id in doc.nodes.keys) id: <String>[],
  };
  final Set<String> selfLoops = <String>{};
  for (final Edge edge in doc.edges.values) {
    final String from = edge.source.nodeId;
    final String to = edge.target.nodeId;
    if (!adjacency.containsKey(from) || !adjacency.containsKey(to)) continue;
    if (from == to) {
      selfLoops.add(from);
    } else {
      adjacency[from]!.add(to);
    }
  }

  final List<Set<String>> cycles = <Set<String>>[];
  final Map<String, int> indices = <String, int>{};
  final Map<String, int> lowLinks = <String, int>{};
  final List<String> componentStack = <String>[];
  final Set<String> onStack = <String>{};
  var nextIndex = 0;
  final List<_Frame> frames = <_Frame>[];

  for (final String root in doc.nodes.keys) {
    if (indices.containsKey(root)) continue;
    indices[root] = lowLinks[root] = nextIndex++;
    componentStack.add(root);
    onStack.add(root);
    frames.add(_Frame(root));
    while (frames.isNotEmpty) {
      final _Frame frame = frames.last;
      final List<String> children = adjacency[frame.node]!;
      if (frame.next < children.length) {
        final String child = children[frame.next++];
        if (!indices.containsKey(child)) {
          indices[child] = lowLinks[child] = nextIndex++;
          componentStack.add(child);
          onStack.add(child);
          frames.add(_Frame(child));
        } else if (onStack.contains(child)) {
          final int childIndex = indices[child]!;
          if (childIndex < lowLinks[frame.node]!) {
            lowLinks[frame.node] = childIndex;
          }
        }
      } else {
        frames.removeLast();
        if (frames.isNotEmpty) {
          final int frameLow = lowLinks[frame.node]!;
          final String parent = frames.last.node;
          if (frameLow < lowLinks[parent]!) lowLinks[parent] = frameLow;
        }
        if (lowLinks[frame.node] == indices[frame.node]) {
          final Set<String> component = <String>{};
          String member;
          do {
            member = componentStack.removeLast();
            onStack.remove(member);
            component.add(member);
          } while (member != frame.node);
          if (component.length > 1 ||
              (component.length == 1 && selfLoops.contains(component.single))) {
            cycles.add(component);
          }
        }
      }
    }
  }

  cycles.sort((Set<String> a, Set<String> b) {
    final String aMin = a.reduce(
      (String x, String y) => x.compareTo(y) <= 0 ? x : y,
    );
    final String bMin = b.reduce(
      (String x, String y) => x.compareTo(y) <= 0 ? x : y,
    );
    return aMin.compareTo(bMin);
  });
  return cycles;
}

class _Frame {
  _Frame(this.node);

  final String node;
  int next = 0;
}
