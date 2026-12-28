# MicroSurveys Flutter SDK

In-app micro-surveys for Flutter apps on iOS and Android. Ask one quick question right when it
matters, triggered by an event your app already tracks, drawn in your app's colors and fonts.

- **Platforms:** iOS and Android, Flutter 3.32+ and Dart 3.8+. Pure Dart: no native code to set up.
  Other Flutter targets (web, desktop) build fine and show nothing.
- **Analytics:** works alongside [Amplitude](https://amplitude.com), or drive it with a single
  `track(...)` call.
- **Question types:** NPS, CSAT, CES, thumbs, stars, single choice, emoji, open text.

## Install

```sh
flutter pub add microsurveysai
```

or in `pubspec.yaml`:

```yaml
dependencies:
  microsurveysai: ^0.1.3
```

## Quick start

```dart
import 'package:microsurveysai/microsurveysai.dart';

final ms = MicroSurveys(apiKey: 'ms_live_xxx'); // your project's SDK key

void main() {
  ms.start(); // load the config, send anything queued
  runApp(const JuniperApp());
}
```

Published surveys now show over your app on their own, on its root navigator. No widget to wrap
and no `builder` to add. Then tell the SDK who the user is and what they do:

```dart
ms.setUser('user-123', {'plan': 'pro'});
ms.track('checkout_completed', {'cart_size': 3});
```

### Inline surveys

To show a survey in your own layout instead, for example on a feedback screen:

```dart
MicroSurvey(microSurveys: ms, surveyId: 'clx…')
```

### With Amplitude

Amplitude's Flutter SDK has no plugin hook, so send each event to both SDKs from one place, and
pass Amplitude's ids to MicroSurveys after sign-in:

```dart
void trackEvent(String name, [Map<String, Object?> properties = const {}]) {
  amplitude.track(BaseEvent(name, eventProperties: properties));
  ms.track(name, properties);
}

Future<void> signedIn(String userId) async {
  await amplitude.setUserId(userId);
  ms.updateAnalyticsIdentity(userId: userId, deviceId: await amplitude.getDeviceId());
}
```

## How it works

You publish a survey in the dashboard with a **trigger** (for example `checkout_completed` where
`cart_size` is 3) plus eligibility rules (audience, sampling, frequency, per-user cap, schedule)
and your brand theme. The SDK caches the config on device, matches every event against active
triggers, and shows the survey as a bottom sheet or a centered card when the user is eligible.
Answers given offline are kept and sent when the app is back online.

## Languages

A survey shows in the user's language when you've added that language to it in the dashboard;
otherwise it shows as written. The SDK compares the device's languages
(`PlatformDispatcher.locales`) with the survey's and picks the closest match: `pt-PT` gets a
`pt-BR` translation when there's no `pt-PT`. Only the text changes: answers carry the same values
in every language.

The card's own words ("Submit", "Next", "1 of 3", screen-reader labels, the default thank-you)
follow the language the survey is shown in, in 21 languages, falling back to English. Arabic and
Hebrew lay out right to left; every other language lays out left to right, even in a
right-to-left app. A survey whose language isn't known (no languages set up for it) keeps your
app's direction.

If your app has its own in-app language setting, tell the SDK:

```dart
ms.setLocale('pt-BR'); // null goes back to the device's languages
```

Impressions and responses report the language the survey was shown in (`surveyLanguage`) and the
`setLocale` value (`appLanguage`), so the dashboard can show which languages your users have. To
present a survey yourself in a given language, pass `preferredLanguages:` to
`MicroSurveysUI.present`.

## Testing your setup

- Add your user id as a **test device** in the dashboard, then open **Events → Live debugger** to
  see every event your app sends and what happened to each survey that triggers on it: shown,
  outside the audience or sample, already shown within the frequency cap, and so on.
- `MicroSurveys.loggingEnabled` (on in debug builds) prints to the console when the SDK starts and
  when a survey opens and closes, prefixed `[MicroSurveys]`.
- Surveys refresh on their own. Right after publishing one, call `ms.refreshConfig()` or restart
  the app to pick it up immediately.

## Docs

- **Documentation:** https://docs.microsurveys.ai
- **Dashboard:** https://console.microsurveys.ai

The `example/` app shows every question type without a backend; pass
`--dart-define=MS_API_KEY=ms_test_…` to run it against your project, and
`--dart-define=MS_LOCALE=ar` (or `pt-BR`) to see its "Languages" survey translated.

---

© MicroSurveys · MIT License
