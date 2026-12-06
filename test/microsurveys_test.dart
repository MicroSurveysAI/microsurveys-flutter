// The public `MicroSurveys` class wired to a real widget tree: calls made before storage loads,
// presenting on the app's navigator, one survey at a time, the app's lifecycle, and inline surveys.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/microsurveysai.dart';
import 'package:microsurveysai/src/runtime/debug.dart';
import 'package:microsurveysai/src/runtime/storage.dart';

import 'support/fakes.dart';

const _thumbs = {
  'id': 'q1',
  'order': 0,
  'type': 'THUMBS',
  'prompt': 'Was this helpful?',
  'required': true,
  'config': <String, Object?>{},
};

Map<String, Object?> _config({List<String> debugUsers = const [], List<Map<String, Object?>>? surveys}) => {
  'projectId': 'p1',
  'debugUsers': debugUsers,
  'surveys':
      surveys ??
      [
        surveyJson(questions: [_thumbs]),
      ],
};

MicroSurveys _sdk(FakeServer server, MemoryStorage storage, {GlobalKey<NavigatorState>? navigatorKey}) => MicroSurveys(
  apiKey: 'ms_test_x',
  baseUrl: 'https://api.example.test',
  appVersion: '3.2.0',
  navigatorKey: navigatorKey,
  storage: storage,
  transport: server,
  platform: 'ios',
);

/// A bare widgets app, like a host app's `MaterialApp`, with nothing MicroSurveys-specific in it.
Widget _app({Widget? home, GlobalKey<NavigatorState>? navigatorKey}) => WidgetsApp(
  color: const Color(0xFFFFFFFF),
  navigatorKey: navigatorKey,
  pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(pageBuilder: (c, _, _) => builder(c)),
  home: home ?? const SizedBox.expand(child: Text('home')),
);

Future<void> _answerThumbsUp(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Thumbs up'));
  await tester.pump();
  await tester.tap(find.bySemanticsLabel('Submit'));
  await tester.pump();
}

/// Ends a test cleanly: stops timers and lets the last sends finish.
Future<void> _finish(WidgetTester tester, MicroSurveys ms) async {
  ms.dispose();
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() => MicroSurveys.loggingEnabled = false);

  testWidgets('a triggered survey shows over the app, then sends its impression and response', (tester) async {
    final server = FakeServer();
    await tester.pumpWidget(_app());
    final ms = _sdk(server, storageWithConfig(_config()))..start();
    // Before storage has loaded: kept and run in order once it has.
    ms
      ..setUser('u1')
      ..track('checkout_completed');
    await tester.runAsync(() => ms.ready);
    await tester.pumpAndSettle();

    expect(find.text('Was this helpful?'), findsOneWidget);
    expect(server.impressions.single['endUserId'], 'u1');
    expect(server.impressions.single['context'], containsPair('appVersion', '3.2.0'));

    await _answerThumbsUp(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Was this helpful?'), findsNothing);
    expect(server.responses.single['answers'], [
      {
        'questionId': 'q1',
        'value': {'value': 'up'},
      },
    ]);
    await _finish(tester, ms);
  });

  testWidgets('a survey triggered during a thank-you waits for it, then shows', (tester) async {
    final server = FakeServer();
    await tester.pumpWidget(_app());
    final second = surveyJson(
      id: 'svy_2',
      questions: [
        {..._thumbs, 'prompt': 'Second?'},
      ],
      triggers: [
        triggerJson(
          id: 't2',
          steps: [
            {'order': 0, 'event': 'next', 'match': {}},
          ],
        ),
      ],
    );
    final ms = _sdk(
      server,
      storageWithConfig(
        _config(
          surveys: [
            surveyJson(questions: [_thumbs]),
            second,
          ],
        ),
      ),
    )..start();
    await tester.runAsync(() => ms.ready);
    ms.track('checkout_completed');
    await tester.pumpAndSettle();
    await _answerThumbsUp(tester);
    expect(find.text('Thanks!'), findsOneWidget);

    ms.track('next');
    await tester.pump();
    expect(find.text('Second?'), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Second?'), findsOneWidget);
    await _finish(tester, ms);
  });

  testWidgets('a survey the app pops itself frees the slot for the next one', (tester) async {
    final server = FakeServer();
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navigatorKey: navigatorKey));
    final ms = _sdk(server, storageWithConfig(_config()), navigatorKey: navigatorKey)..start();
    await tester.runAsync(() => ms.ready);
    ms.track('checkout_completed');
    await tester.pumpAndSettle();
    expect(find.text('Was this helpful?'), findsOneWidget);

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('Was this helpful?'), findsNothing);
    // Shown, but no result: no response is sent.
    expect(server.responses, isEmpty);

    ms.track('checkout_completed');
    await tester.pumpAndSettle();
    expect(find.text('Was this helpful?'), findsOneWidget);
    await _finish(tester, ms);
  });

  testWidgets('in the background a triggered survey is not_presentable and nothing shows', (tester) async {
    final server = FakeServer();
    await tester.pumpWidget(_app());
    final ms = _sdk(server, storageWithConfig(_config(debugUsers: [debugKey('p1', 'u1')])))..start();
    await tester.runAsync(() => ms.ready);
    ms.setUser('u1');
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    ms.track('checkout_completed');
    await tester.pumpAndSettle();

    expect(find.text('Was this helpful?'), findsNothing);
    final entry = (server.bodies('/api/sdk/debug').last['entries'] as List).single as Map;
    expect((entry['decisions'] as List).single['reason'], 'not_presentable');
    expect(server.impressions, isEmpty);
    for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await _finish(tester, ms);
  });

  testWidgets('an inline survey shows in place, sends its impression, and goes away when done', (tester) async {
    final server = FakeServer();
    final ms = _sdk(server, storageWithConfig(_config()))..start();
    SurveyResult? completed;
    await tester.pumpWidget(
      _app(
        home: Column(
          children: [
            const Text('settings'),
            MicroSurvey(microSurveys: ms, surveyId: 'svy_1', onComplete: (r) => completed = r),
          ],
        ),
      ),
    );
    await tester.runAsync(() => ms.ready);
    await tester.pumpAndSettle();
    expect(find.text('Was this helpful?'), findsOneWidget);
    expect(server.impressions.single.containsKey('triggerId'), isFalse);

    await _answerThumbsUp(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Was this helpful?'), findsNothing);
    expect(completed!.completed, isTrue);
    expect(server.responses.single['surveyId'], 'svy_1');
    await _finish(tester, ms);
  });
}
