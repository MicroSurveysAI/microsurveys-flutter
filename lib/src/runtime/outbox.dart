// A persisted first-in, first-out queue of pending POSTs (impressions, responses, event counts,
// debugger entries), so nothing is lost offline or across restarts. Each entry has its own id so it
// can be removed once sent.

import 'dart:convert';

import 'storage.dart';

const String _key = 'com.microsurveys.outbox';

/// The most entries kept; the oldest are dropped past this.
const int outboxMaxEntries = 200;

/// One queued request.
class OutboxEntry {
  /// Creates an entry.
  const OutboxEntry({required this.id, required this.path, required this.body});

  /// Local id, for removal after a successful send.
  final String id;

  /// API path, e.g. `/api/sdk/impressions`.
  final String path;

  /// The JSON body, already encoded.
  final String body;

  /// The stored form.
  Map<String, Object?> toJson() => {'id': id, 'path': path, 'body': body};
}

/// The persisted queue.
class Outbox {
  /// Creates an outbox over [kv].
  Outbox(this._kv);

  final KeyValueStorage _kv;

  List<OutboxEntry> _read() {
    final stored = _kv.getItem(_key);
    if (stored == null) return [];
    try {
      final decoded = jsonDecode(stored);
      if (decoded is! List) return [];
      return [
        for (final e in decoded)
          if (e is Map && e['id'] is String && e['path'] is String && e['body'] is String)
            OutboxEntry(id: e['id'] as String, path: e['path'] as String, body: e['body'] as String),
      ];
    } on FormatException {
      return [];
    }
  }

  void _write(List<OutboxEntry> entries) => _kv.setItem(_key, jsonEncode([for (final e in entries) e.toJson()]));

  /// Adds a request to the end.
  void enqueue(String path, String body) {
    final entries = _read()..add(OutboxEntry(id: uuid(), path: path, body: body));
    if (entries.length > outboxMaxEntries) entries.removeRange(0, entries.length - outboxMaxEntries);
    _write(entries);
  }

  /// Everything queued, oldest first.
  List<OutboxEntry> snapshot() => _read();

  /// Removes one entry.
  void remove(String id) => _write(_read()..removeWhere((e) => e.id == id));
}
