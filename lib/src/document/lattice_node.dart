import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'package:lattice/src/document/lattice_codecs.dart';
import 'package:lattice/src/document/lattice_handle.dart';
import 'package:lattice/src/document/lattice_node_extent.dart';
import 'package:lattice/src/internal/equality.dart';
import 'package:lattice/src/internal/json_geometry.dart';

const Object _unset = Object();

/// An immutable canvas node.
@immutable
class Node {
  /// Creates a node; optional behavior flags default to the canvas defaults.
  const Node({
    required this.id,
    required this.type,
    required this.position,
    this.origin,
    this.size = const Size(160, 44),
    this.data,
    this.parentId,
    this.zIndex = 0,
    this.handles = const {},
    this.hidden,
    this.draggable,
    this.selectable,
    this.hoverable,
    this.connectable,
    this.deletable,
    this.locked,
    this.resizable,
    this.focusable,
    this.minSize,
    this.maxSize,
    this.keepAspectRatio = false,
    this.expandParent = false,
    this.dragHandle = false,
    this.autoSize = false,
    this.semanticsLabel,
    this.extent,
  });

  /// Identity, unique within a document.
  final String id;

  /// Type key that selects a [NodeBuilder] and the default handle
  /// layout.
  final String type;

  /// Stored anchor in flow (world) coordinates; the box top-left is
  /// `position - origin * size`.
  final Offset position;

  /// Anchor within the box as fractions of its width and height, so (0.5,
  /// 0.5) centers the node on [position]. Null means the top-left corner.
  final Offset? origin;

  /// Box size in flow px.
  final Size size;

  /// Opaque payload. Passes through `toJson`/`fromJson` by reference when
  /// codecs are null; otherwise converted via [EncodeNodeData] and
  /// [DecodeNodeData].
  final Object? data;

  /// Id of the containing node, or null for a root node.
  final String? parentId;

  /// Paint order among siblings; higher values paint on top.
  final int zIndex;

  /// Explicit handles by id. Empty means the type's defaults from
  /// [resolveHandles] apply.
  final Map<String, Handle> handles;

  /// Whether the node and its subtree are hidden; null keeps the default.
  final bool? hidden;

  /// Whether pointer drags move the node; null keeps the default.
  final bool? draggable;

  /// Whether pointer and marquee selection may pick the node; null keeps the
  /// default.
  final bool? selectable;

  /// Whether pointer hover highlights the node; null keeps the default.
  final bool? hoverable;

  /// Whether connection drags may start from this node's handles; null keeps
  /// the default.
  final bool? connectable;

  /// Whether delete verbs may remove the node; null keeps the default.
  final bool? deletable;

  /// When true the node is pinned: drag, resize, connect, arrow-key nudge,
  /// and deletion are all blocked, while selection and taps still work.
  /// Toggle it via [copyWith].
  final bool? locked;

  /// Whether resize gestures change [size]; null keeps the default.
  final bool? resizable;

  /// Whether the node takes keyboard focus; null keeps the default.
  final bool? focusable;

  /// Lower bound for resize gestures, overriding the canvas-wide floor.
  final Size? minSize;

  /// Upper bound for resize gestures, overriding the canvas-wide ceiling.
  final Size? maxSize;

  /// Whether corner resizes preserve the current aspect ratio.
  final bool keepAspectRatio;

  /// Whether the node grows to contain its children instead of clipping them.
  final bool expandParent;

  /// Whether the node body drags it while child widgets keep their own
  /// gestures.
  final bool dragHandle;

  /// When true, the shell measures the body's intrinsic size and writes it
  /// back as [size] (history-free). `autoSize` nodes
  /// must not have children (ancestors grow via `expandParent` instead)
  /// and their bodies must be intrinsically sized — Flutter bodies using
  /// `Expanded`/`Flexible` have no intrinsic size. A manual resize turns
  /// the flag off: the explicit size wins.
  final bool autoSize;

  /// Accessible label announced for the node; null falls back to [type].
  final String? semanticsLabel;

  /// Containment constraint that keeps the node inside a band of the flow
  /// plane or of its parent.
  final NodeExtent? extent;

  /// Returns a copy. Nullable fields are cleared by passing `null`
  /// explicitly; omitted fields keep their current value.
  Node copyWith({
    String? id,
    String? type,
    Offset? position,
    Object? origin = _unset,
    Size? size,
    Object? data = _unset,
    Object? parentId = _unset,
    int? zIndex,
    Map<String, Handle>? handles,
    Object? hidden = _unset,
    Object? draggable = _unset,
    Object? selectable = _unset,
    Object? hoverable = _unset,
    Object? connectable = _unset,
    Object? deletable = _unset,
    Object? locked = _unset,
    Object? resizable = _unset,
    Object? focusable = _unset,
    Object? minSize = _unset,
    Object? maxSize = _unset,
    bool? keepAspectRatio,
    bool? expandParent,
    bool? dragHandle,
    bool? autoSize,
    Object? semanticsLabel = _unset,
    Object? extent = _unset,
  }) {
    return Node(
      id: id ?? this.id,
      type: type ?? this.type,
      position: position ?? this.position,
      origin: identical(origin, _unset) ? this.origin : origin as Offset?,
      size: size ?? this.size,
      data: identical(data, _unset) ? this.data : data,
      parentId: identical(parentId, _unset)
          ? this.parentId
          : parentId as String?,
      zIndex: zIndex ?? this.zIndex,
      handles: handles ?? this.handles,
      hidden: identical(hidden, _unset) ? this.hidden : hidden as bool?,
      draggable: identical(draggable, _unset)
          ? this.draggable
          : draggable as bool?,
      selectable: identical(selectable, _unset)
          ? this.selectable
          : selectable as bool?,
      hoverable: identical(hoverable, _unset)
          ? this.hoverable
          : hoverable as bool?,
      connectable: identical(connectable, _unset)
          ? this.connectable
          : connectable as bool?,
      deletable: identical(deletable, _unset)
          ? this.deletable
          : deletable as bool?,
      locked: identical(locked, _unset) ? this.locked : locked as bool?,
      resizable: identical(resizable, _unset)
          ? this.resizable
          : resizable as bool?,
      focusable: identical(focusable, _unset)
          ? this.focusable
          : focusable as bool?,
      minSize: identical(minSize, _unset) ? this.minSize : minSize as Size?,
      maxSize: identical(maxSize, _unset) ? this.maxSize : maxSize as Size?,
      keepAspectRatio: keepAspectRatio ?? this.keepAspectRatio,
      expandParent: expandParent ?? this.expandParent,
      dragHandle: dragHandle ?? this.dragHandle,
      autoSize: autoSize ?? this.autoSize,
      semanticsLabel: identical(semanticsLabel, _unset)
          ? this.semanticsLabel
          : semanticsLabel as String?,
      extent: identical(extent, _unset) ? this.extent : extent as NodeExtent?,
    );
  }

  /// Effective handles for this node.
  ///
  /// Returns the explicit [handles] when non-empty. Otherwise synthesizes
  /// defaults for the built-in types: `default` gets a `source` handle at the
  /// bottom-center plus a `target` handle at the top-center; `input` gets only
  /// `source`; `output` gets only `target`. All other types yield `{}`.
  Map<String, Handle> resolveHandles() {
    if (handles.isNotEmpty) return handles;
    switch (type) {
      case 'default':
        return <String, Handle>{
          'source': _sourceHandle(size),
          'target': _targetHandle(size),
        };
      case 'input':
        return <String, Handle>{'source': _sourceHandle(size)};
      case 'output':
        return <String, Handle>{'target': _targetHandle(size)};
      default:
        return const <String, Handle>{};
    }
  }

  /// JSON form of this node, with [data] optionally converted by [encode].
  Map<String, Object?> toJson([EncodeNodeData? encode]) {
    return <String, Object?>{
      'id': id,
      'type': type,
      'position': encodeOffset(position),
      'origin': origin == null ? null : encodeOffset(origin!),
      'size': encodeSize(size),
      'data': encode == null ? data : encode(type, data),
      'parentId': parentId,
      'zIndex': zIndex,
      'handles': <String, Object?>{
        for (final entry in handles.entries) entry.key: entry.value.toJson(),
      },
      'hidden': hidden,
      'draggable': draggable,
      'selectable': selectable,
      'hoverable': hoverable,
      'connectable': connectable,
      'deletable': deletable,
      'locked': locked,
      'resizable': resizable,
      'focusable': focusable,
      'minSize': minSize == null ? null : encodeSize(minSize!),
      'maxSize': maxSize == null ? null : encodeSize(maxSize!),
      'keepAspectRatio': keepAspectRatio,
      'expandParent': expandParent,
      'dragHandle': dragHandle,
      'autoSize': autoSize,
      'semanticsLabel': semanticsLabel,
      'extent': extent?.toJson(),
    };
  }

  /// Restores a node written by [toJson]; [decode] rebuilds typed `data`.
  ///
  /// Throws when required keys (`id`, `type`, `position`) are missing or have
  /// the wrong shape.
  factory Node.fromJson(Map<String, Object?> json, [DecodeNodeData? decode]) {
    final String nodeType = json['type'] as String;
    final handlesJson = json['handles'] as Map<String, dynamic>?;
    return Node(
      id: json['id'] as String,
      type: nodeType,
      position: decodeOffset(json['position']),
      origin: json['origin'] == null ? null : decodeOffset(json['origin']),
      size: json['size'] == null
          ? const Size(160, 44)
          : decodeSize(json['size']),
      data: decode == null ? json['data'] : decode(nodeType, json['data']),
      parentId: json['parentId'] as String?,
      zIndex: json['zIndex'] as int? ?? 0,
      handles: handlesJson == null
          ? const <String, Handle>{}
          : <String, Handle>{
              for (final entry in handlesJson.entries)
                entry.key: Handle.fromJson(
                  (entry.value as Map).cast<String, Object?>(),
                ),
            },
      hidden: json['hidden'] as bool?,
      draggable: json['draggable'] as bool?,
      selectable: json['selectable'] as bool?,
      hoverable: json['hoverable'] as bool?,
      connectable: json['connectable'] as bool?,
      deletable: json['deletable'] as bool?,
      locked: json['locked'] as bool?,
      resizable: json['resizable'] as bool?,
      focusable: json['focusable'] as bool?,
      minSize: json['minSize'] == null ? null : decodeSize(json['minSize']),
      maxSize: json['maxSize'] == null ? null : decodeSize(json['maxSize']),
      keepAspectRatio: json['keepAspectRatio'] as bool? ?? false,
      expandParent: json['expandParent'] as bool? ?? false,
      dragHandle: json['dragHandle'] as bool? ?? false,
      autoSize: json['autoSize'] as bool? ?? false,
      semanticsLabel: json['semanticsLabel'] as String?,
      extent: json['extent'] == null
          ? null
          : NodeExtent.fromJson(
              (json['extent'] as Map).cast<String, Object?>(),
            ),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Node &&
        other.id == id &&
        other.type == type &&
        other.position == position &&
        other.origin == origin &&
        other.size == size &&
        other.data == data &&
        other.parentId == parentId &&
        other.zIndex == zIndex &&
        mapsEqual(other.handles, handles) &&
        other.hidden == hidden &&
        other.draggable == draggable &&
        other.selectable == selectable &&
        other.hoverable == hoverable &&
        other.connectable == connectable &&
        other.deletable == deletable &&
        other.locked == locked &&
        other.resizable == resizable &&
        other.focusable == focusable &&
        other.minSize == minSize &&
        other.maxSize == maxSize &&
        other.keepAspectRatio == keepAspectRatio &&
        other.expandParent == expandParent &&
        other.dragHandle == dragHandle &&
        other.autoSize == autoSize &&
        other.semanticsLabel == semanticsLabel &&
        other.extent == extent;
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    id,
    type,
    position,
    origin,
    size,
    data,
    parentId,
    zIndex,
    Object.hashAll(handles.entries.map((e) => Object.hash(e.key, e.value))),
    hidden,
    draggable,
    selectable,
    hoverable,
    connectable,
    deletable,
    locked,
    resizable,
    focusable,
    minSize,
    maxSize,
    keepAspectRatio,
    expandParent,
    dragHandle,
    autoSize,
    semanticsLabel,
    extent,
  ]);
}

/// Source handle centered on the bottom edge of a node of [nodeSize].
Handle _sourceHandle(Size nodeSize) {
  return Handle(
    id: 'source',
    type: HandleType.source,
    position: Offset(nodeSize.width / 2 - 3, nodeSize.height - 3),
    size: const Size(6, 6),
  );
}

/// Target handle centered on the top edge of a node of [nodeSize].
Handle _targetHandle(Size nodeSize) {
  return Handle(
    id: 'target',
    type: HandleType.target,
    position: Offset(nodeSize.width / 2 - 3, -3),
    size: const Size(6, 6),
  );
}
