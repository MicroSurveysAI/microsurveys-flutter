// Per-user trigger progress, kept on the device so sequences and caps survive restarts. The JSON
// shape matches the other SDKs' persisted state.

/// One trigger's progress for one user.
class TriggerRecord {
  /// Creates a record.
  TriggerRecord({this.stepIndex = 0, this.startedAt, this.satisfiedCount = 0});

  /// Reads a stored record, defaulting anything missing.
  factory TriggerRecord.fromJson(Map<String, Object?> json) {
    final step = json['stepIndex'];
    final started = json['startedAt'];
    final count = json['satisfiedCount'];
    return TriggerRecord(
      stepIndex: step is num ? step.toInt() : 0,
      startedAt: started is num ? started.toDouble() : null,
      satisfiedCount: count is num ? count.toInt() : 0,
    );
  }

  /// The next sequence step expected (0 = waiting for the first).
  int stepIndex;

  /// Unix seconds when the first step matched, for the sequence window.
  double? startedAt;

  /// How many times the trigger's full condition has been met.
  int satisfiedCount;

  /// A copy, so the sequencer never changes its input.
  TriggerRecord copy() => TriggerRecord(stepIndex: stepIndex, startedAt: startedAt, satisfiedCount: satisfiedCount);

  /// The stored form.
  Map<String, Object?> toJson() => {'stepIndex': stepIndex, 'startedAt': startedAt, 'satisfiedCount': satisfiedCount};
}

/// One survey's history for one user.
class SurveyRecord {
  /// Creates a record.
  SurveyRecord({this.lastShownAt});

  /// Reads a stored record. Fields written by older SDK versions (a saved sampling decision) are
  /// ignored: sampling is recomputed every time.
  factory SurveyRecord.fromJson(Map<String, Object?> json) {
    final shown = json['lastShownAt'];
    return SurveyRecord(lastShownAt: shown is num ? shown.toDouble() : null);
  }

  /// Unix seconds the survey last showed, for `maxPerUserDays`.
  double? lastShownAt;

  /// The stored form.
  Map<String, Object?> toJson() => {if (lastShownAt != null) 'lastShownAt': lastShownAt};
}

/// Everything the engine remembers about one user.
class UserTriggerState {
  /// Creates an empty state.
  UserTriggerState({Map<String, TriggerRecord>? triggers, Map<String, SurveyRecord>? surveys})
    : triggers = triggers ?? {},
      surveys = surveys ?? {};

  /// Reads stored state, skipping anything malformed.
  factory UserTriggerState.fromJson(Map<String, Object?> json) {
    final triggers = <String, TriggerRecord>{};
    final surveys = <String, SurveyRecord>{};
    final rawTriggers = json['triggers'];
    if (rawTriggers is Map) {
      rawTriggers.forEach((key, value) {
        if (key is String && value is Map) triggers[key] = TriggerRecord.fromJson(value.cast<String, Object?>());
      });
    }
    final rawSurveys = json['surveys'];
    if (rawSurveys is Map) {
      rawSurveys.forEach((key, value) {
        if (key is String && value is Map) surveys[key] = SurveyRecord.fromJson(value.cast<String, Object?>());
      });
    }
    return UserTriggerState(triggers: triggers, surveys: surveys);
  }

  /// Progress per trigger id.
  final Map<String, TriggerRecord> triggers;

  /// History per survey id.
  final Map<String, SurveyRecord> surveys;

  /// The stored form.
  Map<String, Object?> toJson() => {
    'triggers': {for (final e in triggers.entries) e.key: e.value.toJson()},
    'surveys': {for (final e in surveys.entries) e.key: e.value.toJson()},
  };
}
