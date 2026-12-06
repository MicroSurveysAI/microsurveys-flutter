// Who the current user is, for sampling, caps, audience targeting and responses. The host sets the
// user with `setUser`; the Amplitude helper forwards Amplitude's user and device ids. A persisted
// anonymous id is the fallback, so trigger state stays consistent before anyone signs in.

import 'dart:convert';

import 'storage.dart';

const String _anonKey = 'com.microsurveys.anonymousId';
const String _propsKey = 'com.microsurveys.userProperties';

/// A snapshot of the current user.
class Identity {
  /// Creates an identity.
  const Identity({
    required this.anonymousId,
    this.amplitudeUserId,
    this.amplitudeDeviceId,
    this.hostUserId,
    this.userProperties = const {},
  });

  /// Amplitude user id, forwarded by the Amplitude helper.
  final String? amplitudeUserId;

  /// Amplitude device id, forwarded by the Amplitude helper.
  final String? amplitudeDeviceId;

  /// The id from `setUser`.
  final String? hostUserId;

  /// A stable random id kept on the device: the last fallback.
  final String anonymousId;

  /// User properties for audience targeting.
  final Map<String, Object?> userProperties;

  /// The id sent as `endUserId`: Amplitude user id, then device id, then the `setUser` id, then
  /// the anonymous id. Same order in every SDK.
  String get endUserId => amplitudeUserId ?? amplitudeDeviceId ?? hostUserId ?? anonymousId;
}

/// An identity update from an analytics SDK. Missing fields leave the current value.
class AnalyticsIdentity {
  /// Creates an update.
  const AnalyticsIdentity({
    this.userId,
    this.deviceId,
    this.userProperties,
    this.setOnceProperties,
    this.unsetProperties,
  });

  /// The analytics user id.
  final String? userId;

  /// The analytics device id.
  final String? deviceId;

  /// Properties to set (`$set`).
  final Map<String, Object?>? userProperties;

  /// Properties to set only where missing (`$setOnce`).
  final Map<String, Object?>? setOnceProperties;

  /// Property keys to remove (`$unset`).
  final List<String>? unsetProperties;
}

/// Holds the current identity and persists the anonymous id and user properties.
class IdentityStore {
  /// Loads the stored identity, minting an anonymous id on first use.
  IdentityStore(this._kv) {
    var anon = _kv.getItem(_anonKey);
    if (anon == null || anon.isEmpty) {
      anon = 'anon_${uuid()}';
      _kv.setItem(_anonKey, anon);
    }
    _anonymousId = anon;
    final stored = _kv.getItem(_propsKey);
    if (stored != null) {
      try {
        final decoded = jsonDecode(stored);
        if (decoded is Map) _properties.addAll(decoded.cast<String, Object?>());
      } on FormatException {
        // Corrupt: start empty.
      }
    }
  }

  final KeyValueStorage _kv;
  late final String _anonymousId;
  String? _hostUserId;
  String? _amplitudeUserId;
  String? _amplitudeDeviceId;
  final Map<String, Object?> _properties = {};

  /// The current identity. The properties are a copy.
  Identity snapshot() => Identity(
    anonymousId: _anonymousId,
    hostUserId: _hostUserId,
    amplitudeUserId: _amplitudeUserId,
    amplitudeDeviceId: _amplitudeDeviceId,
    userProperties: Map.unmodifiable(_properties),
  );

  /// The host's `setUser(id, properties)`. Properties are merged in.
  void setUser(String? id, [Map<String, Object?>? properties]) {
    if (id != null && id.isNotEmpty) _hostUserId = id;
    if (properties != null && properties.isNotEmpty) {
      properties.forEach((key, value) => _properties[key] = toJsonValue(value));
      _persist();
    }
  }

  /// Merges an update from an analytics SDK. Persists only when properties changed.
  void updateFromAnalytics(AnalyticsIdentity update) {
    final userId = update.userId;
    final deviceId = update.deviceId;
    if (userId != null && userId.isNotEmpty) _amplitudeUserId = userId;
    if (deviceId != null && deviceId.isNotEmpty) _amplitudeDeviceId = deviceId;
    var changed = false;
    update.userProperties?.forEach((key, value) {
      final json = toJsonValue(value);
      if (!_properties.containsKey(key) || jsonEncode(_properties[key]) != jsonEncode(json)) {
        _properties[key] = json;
        changed = true;
      }
    });
    update.setOnceProperties?.forEach((key, value) {
      if (_properties.containsKey(key)) return;
      _properties[key] = toJsonValue(value);
      changed = true;
    });
    for (final key in update.unsetProperties ?? const <String>[]) {
      if (!_properties.containsKey(key)) continue;
      _properties.remove(key);
      changed = true;
    }
    if (changed) _persist();
  }

  void _persist() => _kv.setItem(_propsKey, jsonEncode(_properties));
}

/// A best-effort JSON-safe copy of a host value (dates and other objects become strings).
Object? toJsonValue(Object? value) {
  if (value == null || value is String || value is bool) return value;
  if (value is num) return value.isFinite ? value : null;
  if (value is DateTime) return value.toUtc().toIso8601String();
  if (value is Map) return {for (final e in value.entries) e.key.toString(): toJsonValue(e.value)};
  if (value is Iterable) return [for (final v in value) toJsonValue(v)];
  return value.toString();
}
