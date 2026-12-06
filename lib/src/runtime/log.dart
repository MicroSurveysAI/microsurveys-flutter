// Console logging, prefixed "[MicroSurveys]". On in debug builds, off in release unless the app
// turns it on. Never logs the API key, request headers or answers.

import 'package:flutter/foundation.dart';

/// Whether the SDK logs to the console.
bool msLoggingEnabled = kDebugMode;

/// Logs [message] when logging is on.
void msLog(String message) {
  if (msLoggingEnabled) debugPrint('[MicroSurveys] $message');
}
