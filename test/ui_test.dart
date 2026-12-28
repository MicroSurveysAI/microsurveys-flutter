// The survey UI: answers, required questions, every way to close, and the theme mapping.

import 'dart:convert';
// Prefixed: widgets.dart only exports Brightness on newer Flutter versions.
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/microsurveysai.dart';
import 'package:microsurveysai/src/ui/font_loader.dart';
import 'package:microsurveysai/src/ui/survey_theme.dart';

import 'support/fakes.dart';

Question q(String id, QuestionType type, QuestionConfig config, {bool required = true, int order = 0}) =>
    Question(id: id, order: order, type: type, prompt: 'Prompt $id', required: required, config: config);

/// A bare widgets app with a button that presents [survey] and stores the result.
class Harness extends StatefulWidget {
  const Harness(this.survey, {super.key, this.theme});
  final Survey survey;
  final Map<String, Object?>? theme;

  @override
  State<Harness> createState() => HarnessState();
}

class HarnessState extends State<Harness> {
  SurveyResult? result;
  bool closed = false;

  @override
  Widget build(BuildContext context) => WidgetsApp(
    color: const Color(0xFFFFFFFF),
    pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(pageBuilder: (c, _, _) => builder(c)),
    home: Builder(
      builder: (context) => GestureDetector(
        onTap: () async {
          result = await MicroSurveysUI.present(context, widget.survey, theme: widget.theme);
          closed = true;
        },
        child: const ColoredBox(
          color: Color(0xFFEEEEEE),
          child: SizedBox.expand(child: Text('open')),
        ),
      ),
    ),
  );
}

Future<HarnessState> open(WidgetTester tester, Survey survey, {Map<String, Object?>? theme}) async {
  await tester.pumpWidget(Harness(survey, theme: theme));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return tester.state<HarnessState>(find.byType(Harness));
}

void main() {
  final thumbs = Survey(id: 's1', name: 'Thumbs', questions: [q('q1', QuestionType.thumbs, const ThumbsConfig())]);

  testWidgets('answering and submitting reports the answer, then shows thanks and closes', (tester) async {
    final h = await open(tester, thumbs);
    expect(find.text('Prompt q1'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Thumbs up'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Submit'));
    await tester.pump();
    expect(find.text('Thanks!'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(h.closed, isTrue);
    expect(h.result!.completed, isTrue);
    expect(h.result!.answers.single.value, {'value': 'up'});
  });

  testWidgets('a required question can\'t be submitted without an answer', (tester) async {
    final h = await open(tester, thumbs);
    await tester.tap(find.bySemanticsLabel('Submit'));
    await tester.pump();
    expect(find.text('Thanks!'), findsNothing);
    expect(h.result, isNull);
  });

  testWidgets('the close button, a scrim tap and the back button dismiss', (tester) async {
    for (final how in ['close', 'scrim', 'back']) {
      final h = await open(tester, thumbs);
      switch (how) {
        case 'close':
          await tester.tap(find.bySemanticsLabel('Close survey'));
        case 'scrim':
          await tester.tapAt(const Offset(20, 20));
        case 'back':
          await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(h.closed, isTrue, reason: how);
      expect(h.result!.dismissed, isTrue, reason: how);
      expect(h.result!.answers, isEmpty, reason: how);
    }
  });

  testWidgets('a required survey has no close button and ignores scrim and back', (tester) async {
    final h = await open(tester, Survey(id: 's', name: 'Req', questions: thumbs.questions, dismissible: false));
    expect(find.bySemanticsLabel('Close survey'), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(h.closed, isFalse);
    expect(find.text('Prompt q1'), findsOneWidget);
  });

  testWidgets('multi-question: progress, and a dismissal reports only answers moved past', (tester) async {
    final survey = Survey(
      id: 'm',
      name: 'Multi',
      questions: [
        q('b', QuestionType.nps, const ScaleConfig(min: 0, max: 10), order: 1),
        q('a', QuestionType.csatStar, const StarsConfig(count: 5)),
        q('c', QuestionType.openText, const OpenTextConfig(), required: false, order: 2),
      ],
    );
    final h = await open(tester, survey);
    expect(find.text('1 of 3'), findsOneWidget);
    expect(find.text('Prompt a'), findsOneWidget, reason: 'sorted by order');
    await tester.tap(find.bySemanticsLabel('Rating 4 of 5'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Next'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('9'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Close survey'));
    await tester.pumpAndSettle();
    expect(h.result!.dismissed, isTrue);
    expect(h.result!.answers.map((a) => a.questionId), ['a']);
    expect(h.result!.answers.single.value, {'value': 4});
  });

  testWidgets('each question type emits the API\'s answer shape', (tester) async {
    Future<JsonMapLike> answer(Question question, Future<void> Function() act) async {
      final h = await open(tester, Survey(id: 's', name: 'S', questions: [question]));
      await act();
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Submit'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      return h.result!.answers.single.value;
    }

    expect(
      await answer(
        q('n', QuestionType.nps, const ScaleConfig(min: 0, max: 10)),
        () => tester.tap(find.bySemanticsLabel('7')),
      ),
      {'value': 7},
    );
    expect(
      await answer(
        q(
          'e',
          QuestionType.csatEmoji,
          const EmojiConfig(
            options: [EmojiOption(value: 'great', emoji: '😍', label: 'Great')],
          ),
        ),
        () => tester.tap(find.bySemanticsLabel('Great')),
      ),
      {'value': 'great'},
    );
    expect(
      await answer(
        q(
          'c',
          QuestionType.singleChoice,
          const SingleChoiceConfig(
            options: [ChoiceOption(value: 'buy', label: 'Buy a plant')],
          ),
        ),
        () => tester.tap(find.bySemanticsLabel('Buy a plant')),
      ),
      {'choice': 'buy'},
    );
    expect(
      await answer(
        q('t', QuestionType.openText, const OpenTextConfig(maxLength: 10)),
        () => tester.enterText(find.byType(EditableText), '  Love the ferns, thanks  '),
      ),
      {'text': 'Love the'},
      reason: 'cut at maxLength (10 characters, spaces included), then trimmed',
    );
  });

  group('theme', () {
    test('uses the defaults, then the project\'s keys', () {
      final light = SurveyTheme.resolve(null);
      expect(light.accent, const Color(0xFF2E7272));
      expect(light.position, SurveyPosition.bottom);
      final dark = SurveyTheme.resolve(null, brightness: ui.Brightness.dark);
      expect(dark.surface, const Color(0xFF1A1A1E));

      final custom = SurveyTheme.resolve({
        'accent': '#f60',
        'cornerRadius': 10,
        'controlPill': true,
        'controlHeight': 60,
        'position': 'center',
        'titleWeight': 'Bold',
        'textScale': 0.1,
      });
      expect(custom.accent, const Color(0xFFFF6600));
      expect([custom.cornerRadius, custom.sheetCornerRadius, custom.controlRadius], [10, 10, 30]);
      expect(custom.nativeSheetCorners, isFalse);
      expect(custom.position, SurveyPosition.center);
      expect(custom.titleWeight, FontWeight.w700);
      expect(custom.textScale, 0.5);
    });

    test('the survey\'s own presentation wins over the theme position', () {
      expect(SurveyTheme.resolve({'position': 'center'}, presentation: 'sheet').position, SurveyPosition.bottom);
      expect(SurveyTheme.resolve(null, presentation: 'dialog').position, SurveyPosition.center);
    });

    test('ignores invalid colors', () {
      expect(parseColor('#12345'), isNull);
      expect(parseColor('nope'), isNull);
      expect(parseColor('#11223380'), const Color(0x80112233));
      expect(SurveyTheme.resolve({'accent': 'red'}).accent, const Color(0xFF2E7272));
    });
  });

  group('fonts', () {
    test('finds the TTF faces in the Google Fonts CSS', () {
      const css =
          '@font-face { src: url(https://fonts.gstatic.com/s/inter/v1/a.ttf) format("truetype"); }\n'
          '@font-face { src: url(https://fonts.gstatic.com/s/inter/v1/b.ttf) format("truetype"); }';
      expect(ttfUrls(css).map((u) => u.path), ['/s/inter/v1/a.ttf', '/s/inter/v1/b.ttf']);
    });

    test('loads an offered family once, under its own name; skips the rest', () async {
      final server = FakeServer();
      const cssUrl = 'https://fonts.googleapis.com/css2?family=Open+Sans:wght@400;600&display=swap';
      server.files[cssUrl] = utf8.encode('src: url(https://fonts.gstatic.com/o.ttf)');
      server.files['https://fonts.gstatic.com/o.ttf'] = [0, 1, 2];
      final registered = <String>[];
      final loader = SurveyFontLoader(server, register: (family, faces) async => registered.add(family));
      expect(await loader.load('Open Sans'), 'MicroSurveys Open Sans');
      expect(await loader.load('Open Sans'), 'MicroSurveys Open Sans');
      expect(registered, ['MicroSurveys Open Sans']);
      expect(loader.loaded('Open Sans'), 'MicroSurveys Open Sans');
      expect(await loader.load('Comic Sans'), isNull);
      expect(server.downloads, hasLength(2));
    });

    test('a failed download falls back to the system font and is retried later', () async {
      final server = FakeServer();
      final loader = SurveyFontLoader(server, register: (_, _) async {});
      expect(await loader.load('Inter'), isNull);
      expect(await loader.load('Inter'), isNull);
      expect(server.downloads, hasLength(2));
    });
  });
}

typedef JsonMapLike = Map<String, Object?>;
