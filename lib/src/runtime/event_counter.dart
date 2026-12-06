// Counts tracked events between uploads so the dashboard can show which events the app sends, how
// often and from which platform ("event signals"). Only when the project turns them on.
//
// What leaves the device: each event name, its count since the last upload, when it was first and
// last seen in that window, and up to [eventCounterMaxKeys] property names. Never property values,
// never a user id.

import 'storage.dart';

/// Distinct event names held per upload window; more are dropped until the next upload.
const int eventCounterMaxNames = 200;

/// Property names kept per event.
const int eventCounterMaxKeys = 20;

const int _maxNameLength = 200;
const int _maxKeyLength = 100;

class _Entry {
  _Entry(this.first) : last = first;
  int count = 0;
  final DateTime first;
  DateTime last;
  final Set<String> keys = {};
}

/// Counts events per upload window.
class EventCounter {
  Map<String, _Entry> _entries = {};

  /// Distinct names counted so far.
  int get size => _entries.length;

  /// Counts one event at [now].
  void record(String name, Map<String, Object?> properties, DateTime now) {
    if (name.isEmpty || name.length > _maxNameLength) return;
    var entry = _entries[name];
    if (entry == null) {
      if (_entries.length >= eventCounterMaxNames) return;
      entry = _entries[name] = _Entry(now);
    }
    entry.count += 1;
    if (now.isAfter(entry.last)) entry.last = now;
    for (final key in properties.keys) {
      if (entry.keys.length >= eventCounterMaxKeys) break;
      if (key.isNotEmpty && key.length <= _maxKeyLength) entry.keys.add(key);
    }
  }

  /// Everything counted since the last drain, and a fresh window.
  List<Map<String, Object?>> drain() {
    final out = [
      for (final e in _entries.entries)
        {
          'name': e.key,
          'count': e.value.count,
          'firstSeenAt': isoString(e.value.first),
          'lastSeenAt': isoString(e.value.last),
          'propertyKeys': e.value.keys.toList(),
        },
    ];
    _entries = {};
    return out;
  }
}
