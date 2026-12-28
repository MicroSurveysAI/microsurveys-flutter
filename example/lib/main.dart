// A small app that presents every question type through `MicroSurveysUI.present`, without a
// backend, for trying the SDK and taking screenshots. The rows match the iOS and Android demos.
//
// Scripted screenshots:
//   flutter run --dart-define=PRESENT=<row> [--dart-define=POSITION=center] [--dart-define=STYLE=default]
// `--dart-define=MS_LOCALE=<tag>` (e.g. `ar` or `pt-BR`) stands in for the user's languages, as the
// SDK's setLocale does; the "Languages" row is translated into both.
//
// Live, against a MicroSurveys project (never commit a key):
//   flutter run --dart-define=MS_API_KEY=ms_test_… [--dart-define=MS_BASE_URL=…] [--dart-define=MS_USER=…] [--dart-define=MS_EVENT=…]
// adds a section that starts the real SDK and tracks events, plus an inline survey with MS_INLINE=<id>.

import 'package:material_ui/material_ui.dart';
import 'package:microsurveysai/microsurveysai.dart';

import 'demo_surveys.dart';

const int _presentRow = int.fromEnvironment('PRESENT', defaultValue: -1);
const String _position = String.fromEnvironment('POSITION');
const String _style = String.fromEnvironment('STYLE');
const String _apiKey = String.fromEnvironment('MS_API_KEY');
const String _baseUrl = String.fromEnvironment('MS_BASE_URL', defaultValue: 'https://console.microsurveys.ai');
const String _user = String.fromEnvironment('MS_USER');
const String _inlineSurvey = String.fromEnvironment('MS_INLINE');
const String _extraEvent = String.fromEnvironment('MS_EVENT');
const String _locale = String.fromEnvironment('MS_LOCALE');

/// The real SDK, only when a key was passed at run time.
final MicroSurveys? ms = _apiKey.isEmpty ? null : MicroSurveys(apiKey: _apiKey, baseUrl: _baseUrl);

void main() {
  if (ms case final ms?) {
    if (_user.isNotEmpty) ms.setUser(_user, {'plan': 'pro'});
    if (_locale.isNotEmpty) ms.setLocale(_locale);
    ms.start();
  }
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MicroSurveys example',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2E7272)),
      darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF2E7272), brightness: Brightness.dark),
      home: const DemoScreen(),
    );
  }
}

class DemoScreen extends StatefulWidget {
  const DemoScreen({super.key});

  @override
  State<DemoScreen> createState() => _DemoScreenState();
}

class _DemoScreenState extends State<DemoScreen> {
  bool _center = _position == 'center';
  // Coral pill controls by default (tall pills must still draw round chips); "default" uses the
  // SDK's own look.
  bool _coral = _style != 'default';
  String _lastResult = '';

  @override
  void initState() {
    super.initState();
    if (_presentRow >= 0) WidgetsBinding.instance.addPostFrameCallback((_) => _present(_presentRow));
  }

  Map<String, Object?> get _theme => {
    if (_coral) ...{
      'accent': '#FF6B6B',
      'accentText': '#121C4D',
      'controlHeight': 60,
      'controlPill': true,
      if (MediaQuery.platformBrightnessOf(context) == Brightness.light) 'text': '#121C4D',
    },
    'position': _center ? 'center' : 'bottom',
  };

  Future<void> _present(int row) async {
    if (row >= demoSurveys.length) return;
    final result = await MicroSurveysUI.present(
      context,
      demoSurveys[row].survey,
      theme: _theme,
      preferredLanguages: _locale.isEmpty ? null : [_locale],
    );
    if (!mounted) return;
    setState(() {
      _lastResult = result == null
          ? 'closed without a result'
          : [
              'completed=${result.completed} dismissed=${result.dismissed}',
              for (final a in result.answers) '${a.questionId}: ${a.value}',
            ].join('\n');
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MicroSurveys example')),
      body: ListView(
        children: [
          SwitchListTile(
            title: const Text('Centered dialog'),
            value: _center,
            onChanged: (v) => setState(() => _center = v),
          ),
          SwitchListTile(
            title: const Text('Coral pill style'),
            value: _coral,
            onChanged: (v) => setState(() => _coral = v),
          ),
          if (ms case final ms?) ...[
            const Divider(),
            const ListTile(title: Text('Live SDK'), subtitle: Text('Surveys from your project show on their own')),
            for (final event in [
              'checkout_completed',
              'plant_watered',
              'order_tracked',
              if (_extraEvent.isNotEmpty) _extraEvent,
            ])
              ListTile(
                title: Text('track("$event")'),
                trailing: const Icon(Icons.send),
                onTap: () => ms.track(event, {'cart_size': 3}),
              ),
            ListTile(title: const Text('Refresh config'), trailing: const Icon(Icons.refresh), onTap: ms.refreshConfig),
            if (_inlineSurvey.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: MicroSurvey(microSurveys: ms, surveyId: _inlineSurvey),
              ),
          ],
          const Divider(),
          for (final (i, demo) in demoSurveys.indexed)
            ListTile(
              title: Text(demo.title),
              subtitle: demo.subtitle.isEmpty ? null : Text(demo.subtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _present(i),
            ),
          if (_lastResult.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Last result\n$_lastResult', style: const TextStyle(fontFamily: 'monospace')),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('SDK $sdkVersion', style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}
