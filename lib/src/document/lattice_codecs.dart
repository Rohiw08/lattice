// Node-data codec signatures.
//
// `Node.toJson` / `Node.fromJson` accept these to convert the
// opaque `data` payload to and from JSON-safe values. When null, `data`
// passes through by reference untouched.
/// Converts a node's opaque `data` payload to a JSON-safe value.
///
/// [type] is the node type key, so one codec can serve every node type.
typedef EncodeNodeData = Object? Function(String type, Object? data);

/// Rebuilds a node's `data` payload from its JSON form.
///
/// [type] is the node type key; returning null leaves the node data-less.
typedef DecodeNodeData = Object? Function(String type, Object? json);
