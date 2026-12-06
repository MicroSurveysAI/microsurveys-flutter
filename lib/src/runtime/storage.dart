// The key/value storage the runtime persists into, plus small shared helpers. The app's storage
// (shared_preferences) is loaded into memory before the client starts, so reads are synchronous.

import 'dart:math';

/// Synchronous string storage. Implementations swallow their own errors: persistence is
/// best-effort and must never break the host app.
abstract interface class KeyValueStorage {
  /// The stored value, or null.
  String? getItem(String key);

  /// Stores a value.
  void setItem(String key, String value);

  /// Removes a value.
  void removeItem(String key);
}

/// Prefix of every key the runtime writes. Same keys as the other SDKs, so the stored shapes stay
/// recognisable when debugging.
const String storageKeyPrefix = 'com.microsurveys.';

/// Storage kept in memory only. Used in tests, and on platforms without persistent storage.
class MemoryStorage implements KeyValueStorage {
  /// Creates storage, optionally pre-filled.
  MemoryStorage([Map<String, String>? initial]) : _values = {...?initial};

  final Map<String, String> _values;

  @override
  String? getItem(String key) => _values[key];

  @override
  void setItem(String key, String value) => _values[key] = value;

  @override
  void removeItem(String key) => _values.remove(key);
}

final Random _random = _secureOrDefault();

Random _secureOrDefault() {
  try {
    return Random.secure();
  } on UnsupportedError {
    return Random();
  }
}

/// A random version 4 UUID.
String uuid() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// [time] in unix seconds, the unit every persisted timestamp uses.
double unixSeconds(DateTime time) => time.millisecondsSinceEpoch / 1000;

/// ISO 8601 in UTC with milliseconds, like JavaScript's `toISOString()`.
String isoString(DateTime time) => time.toUtc().toIso8601String();
