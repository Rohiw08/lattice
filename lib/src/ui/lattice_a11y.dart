import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:lattice/src/document/lattice_selection.dart';
import 'package:lattice/src/document/session_providers.dart';

/// Announces lattice session events to assistive technologies.
///
/// Watches the session selection and the document edge count and posts a
/// polite announcement via [SemanticsService.sendAnnouncement] whenever
/// either changes after mount:
/// - selection change → `"N node(s) selected"`, `"N edge(s)
///   selected"`, a combined `"N nodes and M edges selected"`, or
///   `"Selection cleared"`;
/// - edge count increase / decrease → `"Edge created"` / `"Edge deleted"`.
///
/// Renders nothing visible ([SizedBox.shrink]). Change detection uses
/// [Ref.listen] (no announcement on mount).
class LiveRegion extends ConsumerStatefulWidget {
  /// Creates a live region; it renders nothing visible.
  const LiveRegion({super.key});

  /// Test hook: the last message passed to the private announcer, or `null`
  /// when nothing has been announced yet. Reset per test; never read in
  /// production code.
  @visibleForTesting
  static String? lastAnnouncedForTest;

  @override
  ConsumerState<LiveRegion> createState() => _LatticeLiveRegionState();
}

class _LatticeLiveRegionState extends ConsumerState<LiveRegion> {
  void _announce(String message) {
    LiveRegion.lastAnnouncedForTest = message;
    // Fire-and-forget: announcement delivery must not block the frame.
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        message,
        TextDirection.ltr,
        assertiveness: Assertiveness.polite,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Selection>(latticeSelectionProvider, (
      Selection? previous,
      Selection next,
    ) {
      if (previous == null || previous == next) return;
      _announce(_describeSelection(next));
    });
    ref.listen<int>(
      latticeDocumentProvider.select((document) => document.edges.length),
      (int? previous, int next) {
        if (previous == null || previous == next) return;
        _announce(next > previous ? 'Edge created' : 'Edge deleted');
      },
    );
    return const SizedBox.shrink();
  }
}

String _describeSelection(Selection selection) {
  final int nodes = selection.nodes.length;
  final int edges = selection.edges.length;
  if (nodes == 0 && edges == 0) return 'Selection cleared';
  final List<String> parts = <String>[
    if (nodes > 0) nodes == 1 ? '1 node' : '$nodes nodes',
    if (edges > 0) edges == 1 ? '1 edge' : '$edges edges',
  ];
  return '${parts.join(' and ')} selected';
}
