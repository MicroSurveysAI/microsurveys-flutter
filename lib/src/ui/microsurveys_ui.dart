// Shows a survey without the client: for previews, tests and apps that decide themselves when to
// ask. Nothing is sent to MicroSurveys from here.

import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../engine/models.dart';
import '../runtime/client.dart';
import '../runtime/platform_info.dart';
import 'chrome.dart';
import 'survey_language.dart';
import 'survey_route.dart';

/// The device's languages, most preferred first (they reflect a per-app language chosen in the
/// phone's settings).
List<String> deviceLanguages() => [
  for (final locale in WidgetsBinding.instance.platformDispatcher.locales) locale.toLanguageTag(),
];

/// Presents surveys directly.
abstract final class MicroSurveysUI {
  /// Shows [survey] over the app as a sheet or dialog, styled by [theme] (the dashboard theme's
  /// keys, e.g. `{'accent': '#2E7272', 'position': 'center'}`). Completes with the result once the
  /// survey has closed, or null if it closed without one.
  ///
  /// [preferredLanguages] are the user's languages, most preferred first (default: the device's).
  /// A survey with translations shows the best match, and the card's words and direction follow
  /// the language it's shown in.
  static Future<SurveyResult?> present(
    BuildContext context,
    Survey survey, {
    Map<String, Object?>? theme,
    String? fontFamily,
    List<String>? preferredLanguages,
  }) async {
    SurveyResult? result;
    final localized = survey.localized(preferredLanguages ?? deviceLanguages());
    await pushSurvey(
      Navigator.of(context, rootNavigator: true),
      localized.survey,
      labels: localized.labels,
      theme: theme,
      fontFamily: fontFamily,
      onResult: (r) => result = r,
    );
    return result;
  }
}

/// Pushes [survey] on [navigator] as a sheet or dialog. [onResult] gets the outcome as soon as the
/// last answer is in (before the thank-you); the future completes once the survey has gone away,
/// however it was removed.
Future<void> pushSurvey(
  NavigatorState navigator,
  Survey survey, {
  Map<String, Object?>? theme,
  String? fontFamily,
  SurveyLabels labels = SurveyLabels.english,
  required ValueChanged<SurveyResult> onResult,
}) => navigator.push(
  SurveyRoute(
    survey: survey,
    labels: labels,
    project: theme,
    fontFamily: fontFamily,
    chrome: SurveyChrome.current(iosMajorVersion: iosMajorVersion()),
    onResult: onResult,
  ),
);

/// Parses one survey from its config JSON, or returns null when it's unusable or uses a question
/// type this SDK version doesn't know. Uses the config parser, so the rules stay in one place.
Survey? surveyFromJson(JsonMap json) => parseConfig(
  jsonEncode({
    'projectId': '_',
    'surveys': [json],
  }),
)?.surveys.firstOrNull;
