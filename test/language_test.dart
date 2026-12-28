// Languages: the shared matching cases every SDK runs, the translation overlay, the card's words
// and direction, and what's reported back.

import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/microsurveysai.dart';
import 'package:microsurveysai/src/engine/models.dart' show parseConfig;
import 'package:microsurveysai/src/runtime/client.dart';
import 'package:microsurveysai/src/runtime/storage.dart';
import 'package:microsurveysai/src/runtime/thanks.dart';
import 'package:microsurveysai/src/ui/survey_language.dart';
import 'package:microsurveysai/src/ui/survey_strings.dart';

import 'support/client_harness.dart';
import 'support/fakes.dart';

final Map<String, Object?> _cases = (jsonDecode(File('test/support/locale_cases.json').readAsStringSync()) as Map)
    .cast<String, Object?>();

List<Map<String, Object?>> _group(String name) => [
  for (final c in _cases[name]! as List) (c as Map).cast<String, Object?>(),
];

Map<String, Object?> _surveyJson() => {
  ...surveyJson(id: 's1'),
  'name': 'Checkout',
  'sourceLanguage': 'en',
  'successMessage': 'Thanks for helping us grow!',
  'successPace': 'slow',
  'dismissible': false,
  'platforms': ['ios'],
  'questions': [
    {
      'id': 'q1',
      'order': 0,
      'type': 'CES',
      'prompt': 'How easy was checkout?',
      'required': true,
      'config': {'min': 1, 'max': 7, 'minLabel': 'Very difficult', 'maxLabel': 'Very easy'},
    },
    {
      'id': 'q2',
      'order': 1,
      'type': 'SINGLE_CHOICE',
      'prompt': 'Who are the plants for?',
      'required': false,
      'config': {
        'options': [
          {'value': 'Me', 'label': 'Me'},
          {'value': 'A gift', 'label': 'A gift'},
        ],
      },
    },
    {
      'id': 'q3',
      'order': 2,
      'type': 'CSAT_EMOJI',
      'prompt': 'How was delivery?',
      'required': true,
      'config': {
        'options': [
          {'value': '1', 'emoji': '🙁', 'label': 'Bad'},
          {'value': '2', 'emoji': '😍', 'label': 'Great'},
        ],
      },
    },
    {
      'id': 'q4',
      'order': 3,
      'type': 'OPEN_TEXT',
      'prompt': 'Anything else?',
      'required': false,
      'config': {'placeholder': 'Type here', 'maxLength': 200},
    },
  ],
  'translations': {
    'pt-BR': {
      'successMessage': 'Obrigado por nos ajudar a crescer!',
      'questions': {
        'q1': {'prompt': 'Quão fácil foi finalizar a compra?', 'minLabel': 'Muito difícil', 'maxLabel': '  '},
        'q2': {
          'options': {'A gift': 'Um presente', 'Me': 42},
        },
        'q3': {
          'prompt': 'Como foi a entrega?',
          'options': {'2': 'Ótima'},
        },
        'q4': {'placeholder': 'Escreva aqui', 'prompt': 7},
      },
    },
    'ar': {
      'questions': {
        'q1': {'prompt': 'ما مدى سهولة الدفع؟'},
      },
    },
    'de': 'not an object',
    'fr': {'questions': 'nope', 'successMessage': 3},
  },
};

Survey _survey() => parseSurvey(_surveyJson());

void main() {
  group('shared cases', () {
    test('normalize', () {
      for (final c in _group('normalize')) {
        expect(normalizeLanguage(c['tag'] as String?), c['expect'], reason: 'normalize ${c['tag']}');
      }
    });

    test('match', () {
      for (final c in _group('match')) {
        final prefs = [for (final p in c['prefs']! as List) p as String?];
        final available = [for (final a in c['available']! as List) a as String];
        expect(matchLanguage(prefs, available), c['expect'], reason: 'match $prefs in $available');
      }
    });

    test('labels', () {
      for (final c in _group('labels')) {
        expect(labelLanguage(c['shown'] as String?), c['expect'], reason: 'labels for ${c['shown']}');
      }
    });

    test('every shipped language has every key', () {
      final keys = surveyStringsTable['en']!.keys.toSet();
      expect(keys, hasLength(12));
      for (final lang in surveyStringsShipped) {
        expect(surveyStringsTable[lang]?.keys.toSet(), keys, reason: lang);
      }
    });
  });

  group('config', () {
    test('a malformed language or field is dropped, not fatal', () {
      final s = _survey();
      expect(s.sourceLanguage, 'en');
      expect(s.translations!.keys.toList()..sort(), ['ar', 'fr', 'pt-BR']);
      expect(s.translations!['fr']!.questions, isNull);
      expect(s.translations!['fr']!.successMessage, isNull);
      final pt = s.translations!['pt-BR']!;
      expect(pt.questions!['q2']!.options, {'A gift': 'Um presente'});
      expect(pt.questions!['q4']!.prompt, isNull);
      expect(pt.questions!['q4']!.placeholder, 'Escreva aqui');
    });

    test('a survey cached by the previous version (no language fields) still loads', () {
      final s = parseSurvey(surveyJson());
      expect(s.sourceLanguage, isNull);
      expect(s.translations, isNull);
      expect(s.localized(['pt-BR']).language, isNull);
    });

    test('translations that aren\'t an object are ignored', () {
      final config = parseConfig(
        jsonEncode({
          'projectId': 'p',
          'surveys': [
            {...surveyJson(), 'translations': 'x', 'sourceLanguage': 5},
          ],
        }),
      )!;
      expect(config.surveys.single.translations, isNull);
      expect(config.surveys.single.sourceLanguage, isNull);
    });
  });

  group('overlay', () {
    test('translated text over the source; ids, values and settings unchanged', () {
      final source = _survey();
      final l = source.localized(['pt-BR', 'en-US']);
      expect(l.language, 'pt-BR');
      expect(l.labels.language, 'pt-BR');
      final s = l.survey;
      final q1 = s.questions[0];
      expect(q1.prompt, 'Quão fácil foi finalizar a compra?');
      final scale = q1.config as ScaleConfig;
      expect(scale.minLabel, 'Muito difícil');
      expect(scale.maxLabel, 'Very easy', reason: 'blank translation falls back to the source');
      expect((scale.min, scale.max), (1, 7));

      final q2 = s.questions[1];
      expect(q2.prompt, 'Who are the plants for?');
      final choices = (q2.config as SingleChoiceConfig).options;
      expect([for (final o in choices) o.value], ['Me', 'A gift']);
      expect([for (final o in choices) o.label], ['Me', 'Um presente']);

      final q3 = s.questions[2];
      expect(q3.prompt, 'Como foi a entrega?');
      final emoji = (q3.config as EmojiConfig).options;
      expect([for (final o in emoji) o.value], ['1', '2']);
      expect([for (final o in emoji) o.emoji], ['🙁', '😍']);
      expect([for (final o in emoji) o.label], ['Bad', 'Ótima']);

      final q4 = s.questions[3];
      expect(q4.prompt, 'Anything else?');
      expect((q4.config as OpenTextConfig).placeholder, 'Escreva aqui');
      expect((q4.config as OpenTextConfig).maxLength, 200);

      expect(s.successMessage, 'Obrigado por nos ajudar a crescer!');
      // Everything that isn't text stays as configured.
      expect([for (final q in s.questions) q.id], [for (final q in source.questions) q.id]);
      expect([for (final q in s.questions) q.type], [for (final q in source.questions) q.type]);
      expect([for (final q in s.questions) q.order], [for (final q in source.questions) q.order]);
      expect([for (final q in s.questions) q.required], [for (final q in source.questions) q.required]);
      expect(s.id, source.id);
      expect(s.name, source.name);
      expect(s.dismissible, false);
      expect(s.successPace, 'slow');
      expect(s.platforms, ['ios']);
      expect(s.samplePercent, source.samplePercent);
      expect(s.maxPerUserDays, source.maxPerUserDays);
      expect(s.triggers, same(source.triggers));
      expect(s.sourceLanguage, 'en');
      expect(s.translations, same(source.translations));
    });

    test('a regional preference matches; no match shows the source unchanged', () {
      final s = _survey();
      expect(s.localized(['pt-PT']).language, 'pt-BR');
      final fr = s.localized(['ja-JP']);
      expect(fr.language, 'en');
      expect(fr.survey, same(s));
      expect(fr.labels.language, 'en');
      expect(s.localized(['en-GB']).survey, same(s), reason: 'the source language is not overlaid');
    });

    test('Arabic is right to left with Arabic words; an English survey on an Arabic phone is not', () {
      final l = _survey().localized(['ar-AE']);
      expect(l.language, 'ar');
      expect(l.labels.isRightToLeft, isTrue);
      expect(l.labels.next, surveyStringsTable['ar']!['next']);
      const plain = Survey(id: 's2', name: 'n', questions: [], sourceLanguage: 'en');
      final english = plain.localized(['ar']);
      expect(english.labels.isRightToLeft, isFalse);
      expect(english.labels.submit, 'Submit');
    });

    test('only a known language sets the card direction', () {
      expect(SurveyLabels('ar').forcesDirection, isTrue);
      expect(SurveyLabels('en').forcesDirection, isTrue);
      expect(SurveyLabels('sw').forcesDirection, isTrue, reason: 'a known language without shipped words');
      expect(SurveyLabels(null).forcesDirection, isFalse);
      expect(SurveyLabels('not a tag').forcesDirection, isFalse);
      expect(SurveyLabels.english.forcesDirection, isFalse, reason: 'the default keeps the app direction');
      expect(SurveyLabels(null), SurveyLabels.english);
      expect(SurveyLabels('en'), isNot(SurveyLabels.english));
    });

    test('a survey written in Spanish has Spanish words', () {
      const s = Survey(id: 's3', name: 'n', questions: [], sourceLanguage: 'es');
      final l = s.localized(['en-US']);
      expect(l.language, 'es');
      expect(l.labels.submit, 'Enviar');
      expect(l.labels.progress(1, 3), '1 de 3');
    });

    test('an unknown source language uses English words', () {
      final l = const Survey(id: 's4', name: 'n', questions: []).localized(['de-DE']);
      expect(l.language, isNull);
      expect(l.labels.forcesDirection, isFalse, reason: 'the card keeps the app direction');
      expect(l.labels.isRightToLeft, isFalse);
      expect(l.labels.thanks, 'Thanks!');
      expect(l.labels.rating(2, 5), 'Rating 2 of 5');
    });

    test('the default thank-you follows the shown language', () {
      final es = SurveyLabels('es');
      expect(thanksMessage(null, defaultMessage: es.thanks), '¡Gracias!');
      expect(thanksMessage('  '), 'Thanks!');
      expect(thanksDuration(null, null, es.thanks), thanksDuration('¡Gracias!'));
    });
  });

  group('reported back', () {
    Map<String, Object?> config() => {
      'projectId': 'p1',
      'surveys': [_surveyJson()..remove('platforms')],
    };

    MicroSurveysClient client(FakeAsync async, FakeServer server, {String? appLanguage}) => MicroSurveysClient(
      apiKey: 'ms_test_x',
      platform: 'ios',
      storage: storageWithConfig(config(), storedAt: t0),
      transport: server,
      baseUrl: 'https://api.example.test',
      refreshOnForeground: false,
      locale: () => 'pt-BR',
      preferredLanguages: () => ['pt-BR', 'en'],
      appLanguage: () => appLanguage,
      now: () => t0.add(async.elapsed),
    );

    test('impressions and responses carry the shown language and the app language', () {
      fakeAsync((async) {
        final server = FakeServer();
        final c = client(async, server, appLanguage: 'pt-BR')..start();
        ActiveSurvey? active;
        c.onPresent((a) => active = a);
        c.track('checkout_completed');
        settle(async);
        expect(active!.localized.language, 'pt-BR');
        expect(active!.localized.survey.questions.first.prompt, 'Quão fácil foi finalizar a compra?');
        active!
          ..shown()
          ..close(
            const SurveyResult(
              answers: [
                SurveyAnswer(questionId: 'q2', value: {'choice': 'A gift'}),
              ],
              completed: true,
              dismissed: false,
            ),
          );
        settle(async);
        final expected = {'platform': 'ios', 'locale': 'pt-BR', 'appLanguage': 'pt-BR', 'surveyLanguage': 'pt-BR'};
        expect(server.impressions.single['context'], expected);
        expect(server.responses.single['context'], expected);
        // The answer carries the option's value, never the translated label.
        expect((server.responses.single['answers']! as List).single, {
          'questionId': 'q2',
          'value': {'choice': 'A gift'},
        });
        c.stop();
      });
    });

    test('unknown languages are left out', () {
      fakeAsync((async) {
        final server = FakeServer();
        final c = newClient(async, server)..start();
        ActiveSurvey? active;
        c.onPresent((a) => active = a);
        c.track('checkout_completed');
        settle(async);
        active!.shown();
        settle(async);
        expect(server.impressions.single['context'], {'platform': 'ios', 'locale': 'en-US'});
        c.stop();
      });
    });

    test('inline surveys are localized too', () {
      fakeAsync((async) {
        final server = FakeServer();
        final c = client(async, server);
        final inline = c.presentInline(c.survey('s1')!);
        expect(inline.localized.language, 'pt-BR');
        inline.shown();
        settle(async);
        expect(server.impressions.single['context'], {'platform': 'ios', 'locale': 'pt-BR', 'surveyLanguage': 'pt-BR'});
      });
    });
  });

  group('setLocale', () {
    testWidgets('overrides the device languages until cleared', (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('de', 'DE'), Locale('en', 'US')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      final ms = MicroSurveys(apiKey: 'ms_test_x', storage: MemoryStorage(), transport: FakeServer(), platform: 'ios');
      expect(ms.preferredLanguages, ['de-DE', 'en-US']);
      ms.setLocale('ar');
      expect(ms.preferredLanguages, ['ar']);
      ms.setLocale('  ');
      expect(ms.preferredLanguages, ['de-DE', 'en-US']);
      ms.setLocale('pt-BR');
      ms.setLocale(null);
      expect(ms.preferredLanguages, ['de-DE', 'en-US']);
      await tester.pumpWidget(const SizedBox());
      ms.dispose();
    });

    testWidgets('a triggered survey shows in the set language and reports it', (tester) async {
      final server = FakeServer();
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFFFFFFFF),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(pageBuilder: (c, _, _) => builder(c)),
          home: const SizedBox.expand(child: Text('home')),
        ),
      );
      final ms = MicroSurveys(
        apiKey: 'ms_test_x',
        baseUrl: 'https://api.example.test',
        appVersion: '1.0.0',
        storage: storageWithConfig({
          'projectId': 'p1',
          'surveys': [_surveyJson()..remove('platforms')],
        }),
        transport: server,
        platform: 'ios',
      )..setLocale('ar_AE');
      ms
        ..start()
        ..track('checkout_completed');
      await tester.runAsync(() => ms.ready);
      await tester.pumpAndSettle();
      final prompt = find.text('ما مدى سهولة الدفع؟');
      expect(prompt, findsOneWidget);
      expect(Directionality.of(tester.element(prompt)), TextDirection.rtl);
      expect(server.impressions.single['context'], containsPair('surveyLanguage', 'ar'));
      // The app's language is reported in one spelling, like every other language tag.
      expect(server.impressions.single['context'], containsPair('appLanguage', 'ar-AE'));
      expect(server.impressions.single['context'], containsPair('locale', 'ar_AE'));
      ms.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('card', () {
    final survey = parseSurvey({
      ...surveyJson(id: 's5'),
      'sourceLanguage': 'en',
      'questions': [
        {'id': 'q1', 'order': 0, 'type': 'THUMBS', 'prompt': 'Were the care tips helpful?', 'required': true},
        {
          'id': 'q2',
          'order': 1,
          'type': 'CSAT_STAR',
          'prompt': 'Rate your plant',
          'required': true,
          'config': {'count': 5},
        },
      ],
      'translations': {
        'ar': {
          'successMessage': 'شكرًا!',
          'questions': {
            'q1': {'prompt': 'هل كانت نصائح العناية مفيدة؟'},
          },
        },
      },
    });

    /// A bare app that presents [survey] with [preferred] languages; [ambient] is the app's own
    /// direction around its navigator.
    Future<void> open(WidgetTester tester, List<String>? preferred, {TextDirection ambient = TextDirection.ltr}) async {
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xFFFFFFFF),
          builder: (context, child) => Directionality(textDirection: ambient, child: child!),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(pageBuilder: (c, _, _) => builder(c)),
          home: Builder(
            builder: (context) => GestureDetector(
              onTap: () => MicroSurveysUI.present(context, survey, preferredLanguages: preferred),
              child: const SizedBox.expand(child: Text('open')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('in Arabic: right to left, Arabic text and words', (tester) async {
      final ar = surveyStringsTable['ar']!;
      await open(tester, ['ar']);
      final prompt = find.text('هل كانت نصائح العناية مفيدة؟');
      expect(prompt, findsOneWidget);
      expect(Directionality.of(tester.element(prompt)), TextDirection.rtl);
      expect(find.text(ar['next']!), findsOneWidget);
      expect(find.text(ar['progress']!.replaceAll('{current}', '1').replaceAll('{total}', '2')), findsOneWidget);
      expect(find.bySemanticsLabel(ar['close']!), findsOneWidget);
      // The close button sits on the left when right to left.
      final close = tester.getCenter(find.bySemanticsLabel(ar['close']!));
      expect(close.dx, lessThan(tester.getSize(find.byType(WidgetsApp)).width / 2));
      // Thumbs: up comes first, so it's on the right.
      final up = tester.getCenter(find.bySemanticsLabel(ar['thumbsUp']!));
      final down = tester.getCenter(find.bySemanticsLabel(ar['thumbsDown']!));
      expect(up.dx, greaterThan(down.dx));
      await tester.tap(find.bySemanticsLabel(ar['thumbsUp']!));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(ar['next']!));
      await tester.pumpAndSettle();
      expect(find.text('Rate your plant'), findsOneWidget, reason: 'untranslated prompt shows as written');
      expect(find.bySemanticsLabel(ar['rating']!.replaceAll('{n}', '1').replaceAll('{max}', '5')), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(ar['rating']!.replaceAll('{n}', '4').replaceAll('{max}', '5')));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(ar['submit']!));
      await tester.pump();
      expect(find.text('شكرًا!'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    testWidgets('an English survey in a right-to-left app on an Arabic phone stays left to right', (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('ar')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      // Defaults to the device's languages: Arabic matches the survey's Arabic translation...
      await open(tester, null, ambient: TextDirection.rtl);
      expect(Directionality.of(tester.element(find.text('هل كانت نصائح العناية مفيدة؟'))), TextDirection.rtl);
      await tester.tap(find.bySemanticsLabel(surveyStringsTable['ar']!['close']!));
      await tester.pumpAndSettle();
      // ...while English, picked over it, lays out left to right even inside an RTL app.
      await open(tester, ['en'], ambient: TextDirection.rtl);
      final prompt = find.text('Were the care tips helpful?');
      expect(Directionality.of(tester.element(prompt)), TextDirection.ltr);
      expect(find.text('Next'), findsOneWidget);
      expect(find.text('1 of 2'), findsOneWidget);
      final close = tester.getCenter(find.bySemanticsLabel('Close survey'));
      expect(close.dx, greaterThan(tester.getSize(find.byType(WidgetsApp)).width / 2));
      await tester.tap(find.bySemanticsLabel('Close survey'));
      await tester.pumpAndSettle();
    });

    testWidgets('a survey without languages keeps the app direction, as it always has', (tester) async {
      final plain = parseSurvey({
        ...surveyJson(id: 's6'),
        'questions': [
          {
            'id': 'q1',
            'order': 0,
            'type': 'CES',
            'prompt': 'How easy was checkout?',
            'required': true,
            'config': {'min': 1, 'max': 5, 'minLabel': 'Hard', 'maxLabel': 'Easy'},
          },
        ],
      });
      expect(plain.sourceLanguage, isNull);
      expect(plain.translations, isNull);
      for (final ambient in TextDirection.values) {
        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFFFFFFFF),
            builder: (context, child) => Directionality(textDirection: ambient, child: child!),
            pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(pageBuilder: (c, _, _) => builder(c)),
            home: Builder(
              builder: (context) => GestureDetector(
                onTap: () => MicroSurveysUI.present(context, plain, preferredLanguages: const ['ar']),
                child: const SizedBox.expand(child: Text('open')),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final prompt = find.text('How easy was checkout?');
        expect(Directionality.of(tester.element(prompt)), ambient, reason: 'not forced either way');
        expect(find.text('Submit'), findsOneWidget);
        // As before languages: the close button and the scale end label stay on the right.
        final width = tester.getSize(find.byType(WidgetsApp)).width;
        expect(tester.getCenter(find.bySemanticsLabel('Close survey')).dx, greaterThan(width / 2));
        expect(tester.widget<Text>(find.text('Easy')).textAlign, TextAlign.right);
        await tester.tap(find.bySemanticsLabel('Close survey'));
        await tester.pumpAndSettle();
      }
    });
  });
}
