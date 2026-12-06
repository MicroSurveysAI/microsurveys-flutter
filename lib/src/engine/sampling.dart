// Deterministic 32-bit FNV-1a sampling and the equality matching used by triggers and audiences.
// The hash must match every other MicroSurveys SDK byte for byte, so a user lands in the same
// sample bucket on iOS, Android, web, React Native and Flutter.

import 'dart:convert';

import 'models.dart';

const int _fnvOffset = 0x811c9dc5;
const int _fnvPrime = 0x01000193;

/// 32-bit FNV-1a of [value]'s UTF-8 bytes, as an unsigned 32-bit integer.
///
/// Dart integers are 64-bit, so every multiply is masked back to 32 bits.
int fnv1a32(String value) {
  var hash = _fnvOffset;
  for (final byte in utf8.encode(value)) {
    hash ^= byte;
    hash = (hash * _fnvPrime) & 0xFFFFFFFF;
  }
  return hash;
}

/// `FNV-1a(endUserId + ":" + surveyId) % 100 < samplePercent`. 100 or more is always in, 0 or less
/// always out.
bool inSample(String endUserId, String surveyId, num samplePercent) {
  if (samplePercent >= 100) return true;
  if (samplePercent <= 0) return false;
  return fnv1a32('$endUserId:$surveyId') % 100 < samplePercent;
}

/// A scalar as the string it's compared by, or null for values that never match (null, maps,
/// lists). Whole numbers drop the decimal so 42 and 42.0 compare equal.
String? matchString(Object? value) {
  if (value is String) return value;
  if (value is bool) return value ? 'true' : 'false';
  if (value is num) {
    if (value.isFinite && value == value.truncate() && value.abs() < 1e15) return value.truncate().toString();
    return value.toString();
  }
  return null;
}

/// True when every key in [filter] is in [properties] with an equal string value. An empty filter
/// always matches.
bool matches(JsonMap filter, Map<String, Object?> properties) {
  for (final entry in filter.entries) {
    final expected = matchString(entry.value);
    if (expected == null) return false;
    final actual = matchString(properties[entry.key]);
    if (actual == null || actual != expected) return false;
  }
  return true;
}

/// True when [eventName] is the step's event and its properties include the step's `match`.
bool eventMatchesStep(String eventName, Map<String, Object?> properties, TriggerStep step) =>
    eventName == step.event && matches(step.match, properties);

/// True when the user properties include every audience key.
bool audienceMatches(JsonMap audience, Map<String, Object?> userProperties) => matches(audience, userProperties);
