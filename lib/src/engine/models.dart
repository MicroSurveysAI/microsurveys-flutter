// The wire contract the SDK reads from `/api/sdk/config`, plus the lenient parse that turns it into
// fully defaulted values. Same rules as the iOS, Android and React Native SDKs: unknown fields are
// ignored, a survey this version can't show is skipped on its own, and absurd sizes are bounded.

import 'dart:convert';

/// A decoded JSON object.
typedef JsonMap = Map<String, Object?>;

// ── Questions ──────────────────────────────────────────────────────────────────

/// The question types this SDK can draw.
enum QuestionType {
  /// Net Promoter Score, 0–10 by default.
  nps('NPS'),

  /// Customer Effort Score, 1–7 by default.
  ces('CES'),

  /// A row of stars.
  csatStar('CSAT_STAR'),

  /// A row of emoji faces.
  csatEmoji('CSAT_EMOJI'),

  /// Thumbs up or down.
  thumbs('THUMBS'),

  /// One choice from a list.
  singleChoice('SINGLE_CHOICE'),

  /// A free-text answer.
  openText('OPEN_TEXT');

  const QuestionType(this.wire);

  /// The value used in the config JSON.
  final String wire;

  /// The type for a wire value, or null for one this SDK doesn't know.
  static QuestionType? fromWire(Object? value) {
    for (final type in values) {
      if (type.wire == value) return type;
    }
    return null;
  }
}

/// One emoji in a CSAT_EMOJI question.
class EmojiOption {
  /// Creates an option.
  const EmojiOption({required this.value, required this.emoji, this.label});

  /// What is submitted when this option is picked.
  final String value;

  /// The emoji shown.
  final String emoji;

  /// Optional text under the emoji.
  final String? label;
}

/// One option in a SINGLE_CHOICE question.
class ChoiceOption {
  /// Creates an option.
  const ChoiceOption({required this.value, required this.label});

  /// What is submitted when this option is picked.
  final String value;

  /// The text shown.
  final String label;
}

/// A question's typed, defaulted settings.
sealed class QuestionConfig {
  const QuestionConfig();
}

/// NPS and CES: a numeric scale.
class ScaleConfig extends QuestionConfig {
  /// Creates a scale.
  const ScaleConfig({required this.min, required this.max, this.minLabel, this.maxLabel});

  /// Lowest value.
  final int min;

  /// Highest value.
  final int max;

  /// Text under the lowest end.
  final String? minLabel;

  /// Text under the highest end.
  final String? maxLabel;
}

/// CSAT_STAR: a row of stars.
class StarsConfig extends QuestionConfig {
  /// Creates a star row.
  const StarsConfig({required this.count});

  /// How many stars.
  final int count;
}

/// CSAT_EMOJI: a row of emoji.
class EmojiConfig extends QuestionConfig {
  /// Creates an emoji row.
  const EmojiConfig({required this.options});

  /// The emoji, in order.
  final List<EmojiOption> options;
}

/// THUMBS: up or down.
class ThumbsConfig extends QuestionConfig {
  /// Creates a thumbs question.
  const ThumbsConfig();
}

/// SINGLE_CHOICE: one option from a list.
class SingleChoiceConfig extends QuestionConfig {
  /// Creates a choice list.
  const SingleChoiceConfig({required this.options});

  /// The options, in order.
  final List<ChoiceOption> options;
}

/// OPEN_TEXT: a free-text answer.
class OpenTextConfig extends QuestionConfig {
  /// Creates a text question.
  const OpenTextConfig({this.placeholder, this.maxLength});

  /// Hint text in the empty field.
  final String? placeholder;

  /// Longest answer allowed, if set.
  final int? maxLength;
}

/// One question in a survey.
class Question {
  /// Creates a question.
  const Question({
    required this.id,
    required this.order,
    required this.type,
    required this.prompt,
    required this.required,
    required this.config,
  });

  /// Stable id, sent with the answer.
  final String id;

  /// Position in the survey.
  final num order;

  /// What kind of question it is.
  final QuestionType type;

  /// The question text.
  final String prompt;

  /// The user must answer before moving on.
  final bool required;

  /// Type-specific settings.
  final QuestionConfig config;
}

// ── Triggers ───────────────────────────────────────────────────────────────────

/// SINGLE fires on one event; SEQUENCE needs its steps in order.
enum TriggerType {
  /// One event.
  single,

  /// Several events in order.
  sequence,
}

/// One event a trigger waits for.
class TriggerStep {
  /// Creates a step.
  const TriggerStep({required this.order, required this.event, this.match = const {}});

  /// Position in a sequence.
  final num order;

  /// The event name.
  final String event;

  /// Properties the event must have, compared as strings.
  final JsonMap match;
}

/// When a survey shows.
class Trigger {
  /// Creates a trigger.
  const Trigger({
    required this.id,
    required this.type,
    required this.steps,
    this.delaySeconds = 0,
    this.sequenceWindowSeconds,
    this.fireEvery = 1,
    this.warmupCount = 0,
  });

  /// Stable id, sent with impressions and responses.
  final String id;

  /// SINGLE or SEQUENCE.
  final TriggerType type;

  /// Seconds between the trigger firing and the survey showing.
  final num delaySeconds;

  /// A SEQUENCE must finish within this many seconds of its first step, if set.
  final num? sequenceWindowSeconds;

  /// Show on every Nth time the trigger fires (after the warmup).
  final num fireEvery;

  /// Ignore the first N times the trigger fires.
  final num warmupCount;

  /// The events, in order.
  final List<TriggerStep> steps;
}

// ── Survey + config ────────────────────────────────────────────────────────────

/// A survey as published in the dashboard.
class Survey {
  /// Creates a survey.
  const Survey({
    required this.id,
    required this.name,
    required this.questions,
    this.audienceMatch,
    this.samplePercent,
    this.maxPerUserDays,
    this.startsAt,
    this.endsAt,
    this.triggers = const [],
    this.dismissible,
    this.presentation,
    this.successMessage,
    this.successPace,
    this.platforms,
    this.sourceLanguage,
    this.translations,
  });

  /// Stable id.
  final String id;

  /// Name in the dashboard.
  final String name;

  /// Questions, in the order they're asked.
  final List<Question> questions;

  /// User properties the user must have, compared as strings.
  final JsonMap? audienceMatch;

  /// Share of users who see it, 0–100. Null means everyone.
  final num? samplePercent;

  /// Show at most once per this many days per user. Null or 0 means no cap.
  final num? maxPerUserDays;

  /// ISO 8601 start of the window it may show in.
  final String? startsAt;

  /// ISO 8601 end of the window it may show in.
  final String? endsAt;

  /// What makes it show.
  final List<Trigger> triggers;

  /// False means required: no close button, no swipe or tap-outside to dismiss.
  final bool? dismissible;

  /// "sheet", "dialog", or null to follow the project theme.
  final String? presentation;

  /// Custom thank-you text.
  final String? successMessage;

  /// How long the thank-you stays: "slow", "fast" or null (normal).
  final String? successPace;

  /// Platforms it auto-shows on. Empty or null means all.
  final List<String>? platforms;

  /// The language the survey is written in (BCP 47), when known. Sets the card's own words when
  /// no translation is shown.
  final String? sourceLanguage;

  /// The survey's text in extra languages, keyed by language tag; null when there are none.
  final Map<String, SurveyTranslation>? translations;
}

/// One question's translated text. Any field may be missing: it then shows as written.
class QuestionTranslation {
  /// Creates a question translation.
  const QuestionTranslation({this.prompt, this.minLabel, this.maxLabel, this.placeholder, this.options});

  /// The question text.
  final String? prompt;

  /// Text under the lowest end of a scale.
  final String? minLabel;

  /// Text under the highest end of a scale.
  final String? maxLabel;

  /// Hint text in an empty text field.
  final String? placeholder;

  /// Option `value` → translated label. Values themselves never change.
  final Map<String, String>? options;
}

/// A survey's text in one extra language.
class SurveyTranslation {
  /// Creates a survey translation.
  const SurveyTranslation({this.successMessage, this.questions});

  /// The thank-you text.
  final String? successMessage;

  /// Question id → its translated text.
  final Map<String, QuestionTranslation>? questions;
}

/// The parsed `/api/sdk/config` response.
class SdkConfig {
  /// Creates a config.
  const SdkConfig({
    required this.projectId,
    required this.surveys,
    this.fetchedAt,
    this.theme,
    this.eventSignals = false,
    this.debugUsers = const [],
    this.pendingEvents = false,
    this.serverEvents = const [],
  });

  /// The project the key belongs to.
  final String projectId;

  /// When the server built it.
  final String? fetchedAt;

  /// The project's survey theme, as raw JSON keys (mapped by the UI).
  final JsonMap? theme;

  /// Active surveys this SDK can show.
  final List<Survey> surveys;

  /// Count tracked events and upload the counts.
  final bool eventSignals;

  /// Hashes of the project's test devices, for the live debugger.
  final List<String> debugUsers;

  /// Server events are waiting: check the mailbox.
  final bool pendingEvents;

  /// Trigger event names that arrive by server stream.
  final List<String> serverEvents;
}

// ── Parsing ────────────────────────────────────────────────────────────────────

// Upper bounds on what a config can make the SDK draw: one control per item, so an absurd value
// would freeze the app. The server applies the same bounds.
const int _maxScalePoints = 101;
const int _maxScaleAbs = 1000;
const int _maxStars = 100;
const int _maxOptions = 100;

JsonMap _object(Object? value) => value is Map ? value.cast<String, Object?>() : const {};

List<Object?> _list(Object? value) => value is List ? value : const [];

num _numOr(Object? value, num fallback) => value is num && value.isFinite ? value : fallback;

String? _string(Object? value) => value is String ? value : null;

/// JavaScript's `String(value)` for the scalar values a config holds.
String _jsString(Object? value) {
  if (value == null) return '';
  if (value is double && value == value.truncateToDouble() && value.abs() < 1e15) {
    return value.toInt().toString();
  }
  return value.toString();
}

ScaleConfig _scale(JsonMap raw, int defaultMin, int defaultMax) {
  final lo = _numOr(raw['min'], defaultMin).clamp(-_maxScaleAbs, _maxScaleAbs).toInt();
  var hi = _numOr(raw['max'], defaultMax).clamp(-_maxScaleAbs, _maxScaleAbs).toInt();
  if (hi - lo > _maxScalePoints - 1) hi = lo + _maxScalePoints - 1;
  return ScaleConfig(min: lo, max: hi, minLabel: _string(raw['minLabel']), maxLabel: _string(raw['maxLabel']));
}

QuestionConfig _questionConfig(QuestionType type, JsonMap raw) {
  final options = _list(raw['options']).take(_maxOptions).map(_object);
  switch (type) {
    case QuestionType.nps:
      return _scale(raw, 0, 10);
    case QuestionType.ces:
      return _scale(raw, 1, 7);
    case QuestionType.csatStar:
      return StarsConfig(count: _numOr(raw['count'], 5).clamp(0, _maxStars).toInt());
    case QuestionType.csatEmoji:
      return EmojiConfig(
        options: [
          for (final o in options)
            EmojiOption(value: _jsString(o['value']), emoji: _string(o['emoji']) ?? '', label: _string(o['label'])),
        ],
      );
    case QuestionType.thumbs:
      return const ThumbsConfig();
    case QuestionType.singleChoice:
      return SingleChoiceConfig(
        options: [
          for (final o in options)
            ChoiceOption(value: _jsString(o['value']), label: _string(o['label']) ?? _jsString(o['value'])),
        ],
      );
    case QuestionType.openText:
      final maxLength = raw['maxLength'];
      return OpenTextConfig(
        placeholder: _string(raw['placeholder']),
        maxLength: maxLength is num ? maxLength.toInt() : null,
      );
  }
}

Question? _question(JsonMap raw) {
  final id = _string(raw['id']);
  final type = QuestionType.fromWire(raw['type']);
  final prompt = _string(raw['prompt']);
  if (id == null || id.isEmpty || type == null || prompt == null) return null;
  return Question(
    id: id,
    order: _numOr(raw['order'], 0),
    type: type,
    prompt: prompt,
    required: raw['required'] == true,
    config: _questionConfig(type, _object(raw['config'])),
  );
}

Trigger? _trigger(JsonMap raw) {
  final id = _string(raw['id']);
  if (id == null || id.isEmpty) return null;
  final steps = <TriggerStep>[];
  for (final s in _list(raw['steps']).map(_object)) {
    final event = _string(s['event']);
    if (event == null || event.isEmpty) continue;
    steps.add(TriggerStep(order: _numOr(s['order'], 0), event: event, match: _object(s['match'])));
  }
  final window = raw['sequenceWindowSeconds'];
  return Trigger(
    id: id,
    type: raw['type'] == 'SEQUENCE' ? TriggerType.sequence : TriggerType.single,
    delaySeconds: _numOr(raw['delaySeconds'], 0),
    sequenceWindowSeconds: window is num ? window : null,
    fireEvery: _numOr(raw['fireEvery'], 1),
    warmupCount: _numOr(raw['warmupCount'], 0),
    steps: steps,
  );
}

Map<String, String>? _stringMap(Object? value) {
  if (value is! Map) return null;
  return {
    for (final e in value.entries)
      if (e.key is String && e.value is String) e.key as String: e.value as String,
  };
}

QuestionTranslation _questionTranslation(JsonMap raw) => QuestionTranslation(
  prompt: _string(raw['prompt']),
  minLabel: _string(raw['minLabel']),
  maxLabel: _string(raw['maxLabel']),
  placeholder: _string(raw['placeholder']),
  options: _stringMap(raw['options']),
);

/// `translations`, parsed leniently: a malformed language or field is dropped instead of failing
/// the survey (which would stop it showing at all).
Map<String, SurveyTranslation>? _translations(Object? value) {
  if (value is! Map) return null;
  final out = <String, SurveyTranslation>{};
  for (final e in value.entries) {
    final lang = e.key, raw = e.value;
    if (lang is! String || raw is! Map) continue;
    final t = raw.cast<String, Object?>();
    final rawQuestions = t['questions'];
    out[lang] = SurveyTranslation(
      successMessage: _string(t['successMessage']),
      questions: rawQuestions is Map
          ? {
              for (final q in rawQuestions.entries)
                if (q.key is String && q.value is Map) q.key as String: _questionTranslation(_object(q.value)),
            }
          : null,
    );
  }
  return out;
}

Survey? _survey(JsonMap raw) {
  final id = _string(raw['id']);
  final name = _string(raw['name']);
  if (id == null || id.isEmpty || name == null) return null;
  final rawQuestions = _list(raw['questions']);
  final rawTriggers = _list(raw['triggers']);
  // Skip a survey this SDK version can't show (a newer question or trigger type): there's no
  // renderer for the question, and the trigger would fire by the wrong rule.
  final unknownQuestion = rawQuestions.any((q) => QuestionType.fromWire(_object(q)['type']) == null);
  final unknownTrigger = rawTriggers.any((t) {
    final type = _object(t)['type'];
    return type != null && type != 'SINGLE' && type != 'SEQUENCE';
  });
  if (unknownQuestion || unknownTrigger) return null;

  final pace = raw['successPace'];
  final sample = raw['samplePercent'];
  final cap = raw['maxPerUserDays'];
  final dismissible = raw['dismissible'];
  final platforms = raw['platforms'];
  final audience = raw['audienceMatch'];
  return Survey(
    id: id,
    name: name,
    questions: [for (final q in rawQuestions) ?_question(_object(q))],
    audienceMatch: audience is Map ? audience.cast<String, Object?>() : null,
    samplePercent: sample is num ? sample : null,
    maxPerUserDays: cap is num ? cap : null,
    startsAt: _string(raw['startsAt']),
    endsAt: _string(raw['endsAt']),
    triggers: [for (final t in rawTriggers) ?_trigger(_object(t))],
    dismissible: dismissible is bool ? dismissible : null,
    presentation: _string(raw['presentation']),
    successMessage: _string(raw['successMessage']),
    successPace: pace == 'slow' || pace == 'fast' ? pace as String : null,
    platforms: platforms is List ? platforms.whereType<String>().toList() : null,
    sourceLanguage: _string(raw['sourceLanguage']),
    translations: _translations(raw['translations']),
  );
}

/// Parses a raw `/api/sdk/config` body, or returns null when it's unusable (not JSON, or no
/// project id). Lenient by design so the SDK keeps working against older and newer servers.
SdkConfig? parseConfig(String rawText) {
  final Object? decoded;
  try {
    decoded = jsonDecode(rawText);
  } on FormatException {
    return null;
  }
  final root = _object(decoded);
  final projectId = _string(root['projectId']);
  if (projectId == null || projectId.isEmpty) return null;
  final theme = root['theme'];
  return SdkConfig(
    projectId: projectId,
    fetchedAt: _string(root['fetchedAt']),
    theme: theme is Map ? theme.cast<String, Object?>() : null,
    surveys: [for (final s in _list(root['surveys'])) ?_survey(_object(s))],
    eventSignals: root['eventSignals'] == true,
    debugUsers: _list(root['debugUsers']).whereType<String>().toList(),
    pendingEvents: root['pendingEvents'] == true,
    serverEvents: _list(root['serverEvents']).whereType<String>().toList(),
  );
}
