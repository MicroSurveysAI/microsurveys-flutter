// What the SDK keeps on the device so it works at once and offline: the last config (raw body +
// ETag), and per-user trigger progress, sampling inputs and last-shown times.

import 'dart:convert';

import '../engine/models.dart';
import '../engine/trigger_state.dart';
import 'storage.dart';

/// Storage key of the cached config. Same key and shape as the other SDKs.
const String configCacheKey = 'com.microsurveys.config.cache';
const String _statePrefix = 'com.microsurveys.triggerstate.';

/// The most recent `/api/sdk/config` result. Stores the raw body and parses it again on load, so
/// nothing is lost between versions.
class ConfigStore {
  /// Loads the cached config, if any.
  ConfigStore(this._kv) {
    final stored = _kv.getItem(configCacheKey);
    if (stored == null) return;
    try {
      final entry = jsonDecode(stored);
      if (entry is Map && entry['rawConfig'] is String) {
        _raw = entry['rawConfig'] as String;
        final etag = entry['etag'];
        _etag = etag is String ? etag : null;
        final storedAt = entry['storedAt'];
        _storedAtMs = storedAt is num ? storedAt.toInt() : null;
        _parsed = parseConfig(_raw!);
      }
    } on FormatException {
      // Corrupt cache: ignore it.
    }
  }

  final KeyValueStorage _kv;
  String? _raw;
  String? _etag;
  int? _storedAtMs;
  SdkConfig? _parsed;

  /// The parsed config, or null before the first successful fetch.
  SdkConfig? get config => _parsed;

  /// Active surveys.
  List<Survey> get surveys => _parsed?.surveys ?? const [];

  /// The project theme's raw keys.
  JsonMap? get theme => _parsed?.theme;

  /// Event signals are on.
  bool get eventSignals => _parsed?.eventSignals ?? false;

  /// The project id.
  String? get projectId => _parsed?.projectId;

  /// Test-device hashes for the live debugger.
  List<String> get debugUsers => _parsed?.debugUsers ?? const [];

  /// Server events are waiting.
  bool get pendingEvents => _parsed?.pendingEvents ?? false;

  /// Trigger events that arrive by server stream.
  List<String> get serverEvents => _parsed?.serverEvents ?? const [];

  /// The ETag of the cached config.
  String? get etag => _etag;

  /// When the cache was written, in milliseconds since the epoch.
  int? get storedAtMs => _storedAtMs;

  /// Saves a fresh config body.
  void save(String rawConfig, String? etag, DateTime now) {
    _raw = rawConfig;
    _etag = etag;
    _storedAtMs = now.millisecondsSinceEpoch;
    _parsed = parseConfig(rawConfig);
    _kv.setItem(configCacheKey, jsonEncode({'rawConfig': rawConfig, 'etag': etag, 'storedAt': _storedAtMs}));
  }
}

/// Per-user trigger state, keyed by `endUserId`.
class TriggerStateStore {
  /// Creates a store.
  TriggerStateStore(this._kv);

  final KeyValueStorage _kv;

  /// The user's state, or an empty one.
  UserTriggerState load(String endUserId) {
    final stored = _kv.getItem('$_statePrefix$endUserId');
    if (stored == null) return UserTriggerState();
    try {
      final decoded = jsonDecode(stored);
      return decoded is Map ? UserTriggerState.fromJson(decoded.cast<String, Object?>()) : UserTriggerState();
    } on FormatException {
      return UserTriggerState();
    }
  }

  /// Saves the user's state.
  void save(String endUserId, UserTriggerState state) =>
      _kv.setItem('$_statePrefix$endUserId', jsonEncode(state.toJson()));

  /// Forgets the user's state.
  void reset(String endUserId) => _kv.removeItem('$_statePrefix$endUserId');
}
