# Changelog

Release notes for each version are also on the
[GitHub releases page](https://github.com/MicroSurveysAI/microsurveys-flutter/releases).

## 0.1.3

- Flutter surveys without extra languages follow the app's direction again, and Persian and Urdu translations lay out right to left
- Flutter thank-you no longer reads an English-only hint to screen readers
- Flutter surveys show in the user's language when the survey has it, with buttons and labels in 21 languages, right-to-left layout for Arabic and Hebrew, and setLocale for apps with their own language setting

## 0.1.2

- Flutter open-text keyboard opens on Android when a survey shows at launch, and on tap after Back

## 0.1.1

- Flutter package links to its docs page

## 0.1.0

- First release: in-app micro-surveys for Flutter apps on iOS and Android, in pure Dart.
- `MicroSurveys` shows triggered surveys over the app on its root navigator, one at a time, with no widget to wrap.
- `MicroSurvey` shows one survey inline, in your own layout.
- NPS, CSAT, CES, thumbs, stars, single choice, emoji and open text questions, in your project's colors and font.
- Triggers on events and event sequences, audience targeting, sampling, frequency limits and delays, the same as the other MicroSurveys SDKs.
- Works with Amplitude: pass its user and device ids with `updateAnalyticsIdentity`.
- Answers made offline are kept and sent once the app is back online.
