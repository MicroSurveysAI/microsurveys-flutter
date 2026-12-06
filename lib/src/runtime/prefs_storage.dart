// The app's persistent storage for the runtime: `shared_preferences`, loaded into memory once at
// startup so reads stay synchronous. Writes update memory at once and reach disk in the background.

import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'storage.dart';

/// [KeyValueStorage] backed by `shared_preferences`.
class PrefsStorage implements KeyValueStorage {
  PrefsStorage._(this._prefs, this._values);

  final SharedPreferencesAsync _prefs;
  final Map<String, String> _values;

  /// Reads every MicroSurveys key into memory. Never throws: if storage can't be read, the runtime
  /// starts empty and keeps working in memory.
  static Future<PrefsStorage> load() async {
    final prefs = SharedPreferencesAsync();
    final values = <String, String>{};
    try {
      // Trigger state is stored per user, so the keys aren't known up front: read by prefix.
      for (final key in await prefs.getKeys()) {
        if (!key.startsWith(storageKeyPrefix)) continue;
        final value = await prefs.getString(key);
        if (value != null) values[key] = value;
      }
    } on Object {
      // Unreadable storage: start empty.
    }
    return PrefsStorage._(prefs, values);
  }

  @override
  String? getItem(String key) => _values[key];

  @override
  void setItem(String key, String value) {
    _values[key] = value;
    unawaited(_prefs.setString(key, value).catchError((Object _) {}));
  }

  @override
  void removeItem(String key) {
    _values.remove(key);
    unawaited(_prefs.remove(key).catchError((Object _) {}));
  }
}
