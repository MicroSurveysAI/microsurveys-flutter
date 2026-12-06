// The live debugger: on a test device picked in the dashboard, the SDK sends each tracked event and
// what the engine decided for every survey whose trigger names it.
//
// The dashboard never sends test user ids to apps. Config carries `debugUsers`, hashes of
// "debug:<projectId>:<userId>"; the SDK hashes its current user the same way and reports only on a
// match. Same FNV-1a as sampling, so every SDK computes the same value.

import '../engine/sampling.dart';

/// The hash the dashboard puts in `debugUsers` for one test user.
String debugKey(String projectId, String endUserId) =>
    fnv1a32('debug:$projectId:$endUserId').toRadixString(16).padLeft(8, '0');

const int _maxProps = 30;
const int _maxString = 200;

/// A small, JSON-safe copy of an event's properties for display. Nested values are summarised.
Map<String, Object?> debugProperties(Map<String, Object?> properties) {
  final out = <String, Object?>{};
  for (final entry in properties.entries.take(_maxProps)) {
    final value = entry.value;
    if (value is String) {
      out[entry.key] = value.length > _maxString ? '${value.substring(0, _maxString)}…' : value;
    } else if (value == null || value is bool || (value is num && value.isFinite)) {
      out[entry.key] = value;
    } else if (value is List) {
      out[entry.key] = '[${value.length} items]';
    } else if (value is Map) {
      out[entry.key] = '{…}';
    }
  }
  return out;
}
