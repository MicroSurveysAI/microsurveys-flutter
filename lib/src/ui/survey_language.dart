// Which language a survey is shown in, and the card's own words in it. Pure Dart (no Flutter), so
// the core client can use it too.
//
// Rules, for each of the user's languages in order (most preferred first):
//   1. an exact match after normalizing ("pt_BR" is "pt-BR", "iw" is "he"),
//   2. else a survey language with the same base language: a plain one ("pt") beats a regional one;
//      among regional ones the survey's order decides. Chinese compares by script (Simplified or
//      Traditional), inferred from the region when missing.
// Nothing matches → null, and the survey shows as written. Every MicroSurveys SDK follows these
// rules and tests them against the same cases (test/support/locale_cases.json).

import '../engine/models.dart';
import 'survey_strings.dart';

const Map<String, String> _legacy = {'iw': 'he', 'in': 'id', 'ji': 'yi', 'no': 'nb', 'tl': 'fil'};
const Set<String> _traditionalRegions = {'TW', 'HK', 'MO'};

final RegExp _langPattern = RegExp(r'^[a-z]{2,3}$');
final RegExp _scriptPattern = RegExp(r'^[a-zA-Z]{4}$');
final RegExp _regionPattern = RegExp(r'^(?:[a-zA-Z]{2}|[0-9]{3})$');

class _Parsed {
  const _Parsed(this.lang, this.script, this.region);

  final String lang;
  final String? script;
  final String? region;

  String get base => script == null ? lang : '$lang-$script';
  String get full => [lang, ?script, ?region].join('-');
}

_Parsed? _parse(String? tag) {
  if (tag == null) return null;
  // POSIX locales carry an encoding or modifier: "en_US.UTF-8", "de_DE@euro".
  final head = tag.trim().split(RegExp(r'[.@]')).first;
  final parts = head.replaceAll('_', '-').split('-').where((p) => p.isNotEmpty).toList();
  final first = parts.isEmpty ? '' : parts.first.toLowerCase();
  if (!_langPattern.hasMatch(first)) return null;
  final lang = _legacy[first] ?? first;
  String? script;
  String? region;
  for (final p in parts.skip(1)) {
    if (p.length == 1) break; // an extension ("-u-co-phonebk") starts: the rest isn't language
    if (script == null && region == null && _scriptPattern.hasMatch(p)) {
      script = p[0].toUpperCase() + p.substring(1).toLowerCase();
    } else if (region == null && _regionPattern.hasMatch(p)) {
      region = p.toUpperCase();
    }
  }
  // Only Chinese is told apart by script; elsewhere the script is dropped ("sr-Latn" is "sr").
  if (lang == 'zh') {
    script ??= region != null && _traditionalRegions.contains(region) ? 'Hant' : 'Hans';
  } else {
    script = null;
  }
  return _Parsed(lang, script, region);
}

/// A BCP 47 tag in one spelling ("pt_BR" → "pt-BR", "zh-TW" → "zh-Hant-TW"), or null if it isn't one.
String? normalizeLanguage(String? tag) => _parse(tag)?.full;

/// The first of [available] that suits the user's [preferred] languages, as written in [available].
String? matchLanguage(List<String?> preferred, List<String> available) {
  final candidates = [
    for (final tag in available)
      if (_parse(tag) case final p?) (tag: tag, p: p),
  ];
  for (final pref in preferred) {
    final want = _parse(pref);
    if (want == null) continue;
    for (final c in candidates) {
      if (c.p.full == want.full) return c.tag;
    }
    final same = [
      for (final c in candidates)
        if (c.p.base == want.base) c,
    ];
    for (final c in same) {
      if (c.p.region == null) return c.tag;
    }
    if (same.isNotEmpty) return same.first.tag;
  }
  return null;
}

/// The language of the card's own words for a survey shown in [shown]: the closest shipped one,
/// English when none fits or it's unknown.
String labelLanguage(String? shown) => matchLanguage([shown], surveyStringsShipped) ?? 'en';

/// The card's own words (buttons, screen-reader labels, defaults) in one language.
class SurveyLabels {
  /// The words for a survey shown in [language] (any BCP 47 tag; the closest shipped one is used).
  /// Null, or a value that isn't a language tag, means the language is unknown: English words, and
  /// the card keeps the app's own direction.
  SurveyLabels(String? language)
    : language = labelLanguage(language),
      forcesDirection = normalizeLanguage(language) != null,
      isRightToLeft = surveyStringsRtl.contains(normalizeLanguage(language)?.split('-').first);

  const SurveyLabels._english() : language = 'en', forcesDirection = false, isRightToLeft = false;

  /// English words in the app's own direction: the default when the survey's language is unknown
  /// (a survey without languages shows exactly as it always has).
  static const SurveyLabels english = SurveyLabels._english();

  /// One of the shipped languages.
  final String language;

  /// Whether the card sets its own direction (right to left for Arabic and Hebrew, left to right
  /// otherwise). False when the survey's language is unknown: the card then follows the app's
  /// direction.
  final bool forcesDirection;

  /// Right-to-left languages (Arabic, Hebrew, Persian, Urdu…) lay the card out right to left. Decided
  /// from the shown language, not [language]: Persian text gets a right-to-left card with English buttons.
  final bool isRightToLeft;

  /// The text for [key] with `{name}` placeholders replaced from [vars]; English when missing.
  String text(String key, [Map<String, String> vars = const {}]) {
    var s = surveyStringsTable[language]?[key] ?? surveyStringsTable['en']?[key] ?? key;
    vars.forEach((k, v) => s = s.replaceAll('{$k}', v));
    return s;
  }

  /// The last question's button.
  String get submit => text('submit');

  /// The button for every question but the last.
  String get next => text('next');

  /// "1 of 3".
  String progress(int current, int total) => text('progress', {'current': '$current', 'total': '$total'});

  /// The close button's screen-reader label.
  String get close => text('close');

  /// The default thank-you.
  String get thanks => text('thanks');

  /// The thumbs-up button's screen-reader label.
  String get thumbsUp => text('thumbsUp');

  /// The thumbs-down button's screen-reader label.
  String get thumbsDown => text('thumbsDown');

  /// A star's screen-reader label: "Rating 2 of 5".
  String rating(int n, int max) => text('rating', {'n': '$n', 'max': '$max'});

  @override
  bool operator ==(Object other) =>
      other is SurveyLabels && other.language == language && other.forcesDirection == forcesDirection;

  @override
  int get hashCode => Object.hash(language, forcesDirection);
}

/// A survey ready to show to one user: its text in the language picked for them, and the card's
/// words to match. Resolved once per presentation and used for everything about it (text, words,
/// direction, the thank-you, and `surveyLanguage` on the impression and response).
class LocalizedSurvey {
  /// Creates a localized survey.
  const LocalizedSurvey({required this.survey, required this.language, required this.labels});

  /// The survey with translated text over the source. Question ids and option values are unchanged,
  /// so answers are the same whatever language was shown.
  final Survey survey;

  /// The language the text is shown in: a translation, or the survey's `sourceLanguage` (null when
  /// that isn't known and nothing matched).
  final String? language;

  /// The card's own words and direction.
  final SurveyLabels labels;
}

/// Picking a survey's language.
extension SurveyLocalization on Survey {
  /// The languages this survey can be shown in: its source first, then its translations.
  List<String> get availableLanguages => [?sourceLanguage, ...(translations?.keys.toList() ?? <String>[])..sort()];

  /// This survey for a user whose languages are [preferred] (most preferred first).
  LocalizedSurvey localized(List<String> preferred) {
    final picked = matchLanguage(preferred, availableLanguages);
    final shown = picked ?? sourceLanguage;
    final labels = SurveyLabels(shown);
    final t = picked == null ? null : translations?[picked];
    if (picked == null || picked == sourceLanguage || t == null) {
      return LocalizedSurvey(survey: this, language: shown, labels: labels);
    }
    return LocalizedSurvey(survey: _applying(t), language: picked, labels: labels);
  }

  Survey _applying(SurveyTranslation t) {
    String? pick(String? translated, String? source) =>
        translated == null || translated.trim().isEmpty ? source : translated;
    final qs = [
      for (final q in questions)
        if (t.questions?[q.id] case final qt?)
          Question(
            id: q.id,
            order: q.order,
            type: q.type,
            prompt: pick(qt.prompt, q.prompt) ?? q.prompt,
            required: q.required,
            config: switch (q.config) {
              ScaleConfig(:final min, :final max, :final minLabel, :final maxLabel) => ScaleConfig(
                min: min,
                max: max,
                minLabel: pick(qt.minLabel, minLabel),
                maxLabel: pick(qt.maxLabel, maxLabel),
              ),
              EmojiConfig(:final options) => EmojiConfig(
                options: [
                  for (final o in options)
                    EmojiOption(value: o.value, emoji: o.emoji, label: pick(qt.options?[o.value], o.label)),
                ],
              ),
              SingleChoiceConfig(:final options) => SingleChoiceConfig(
                options: [
                  for (final o in options)
                    ChoiceOption(value: o.value, label: pick(qt.options?[o.value], o.label) ?? o.label),
                ],
              ),
              OpenTextConfig(:final placeholder, :final maxLength) => OpenTextConfig(
                placeholder: pick(qt.placeholder, placeholder),
                maxLength: maxLength,
              ),
              final other => other,
            },
          )
        else
          q,
    ];
    return Survey(
      id: id,
      name: name,
      questions: qs,
      audienceMatch: audienceMatch,
      samplePercent: samplePercent,
      maxPerUserDays: maxPerUserDays,
      startsAt: startsAt,
      endsAt: endsAt,
      triggers: triggers,
      dismissible: dismissible,
      presentation: presentation,
      successMessage: pick(t.successMessage, successMessage),
      successPace: successPace,
      platforms: platforms,
      sourceLanguage: sourceLanguage,
      translations: translations,
    );
  }
}
