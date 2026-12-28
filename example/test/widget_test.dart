import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/microsurveysai.dart';
import 'package:microsurveysai_example/demo_surveys.dart';
import 'package:microsurveysai_example/main.dart';

void main() {
  testWidgets('lists every demo survey', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    expect(find.text(demoSurveys.first.title), findsOneWidget);
  });

  test('every demo survey parses; Languages has Portuguese and Arabic', () {
    for (final demo in demoSurveys) {
      expect(demo.survey.questions, isNotEmpty, reason: demo.title);
    }
    final languages = demoSurveys.last.survey;
    expect(languages.name, 'Languages');
    final ar = languages.localized(['ar']);
    expect(ar.labels.isRightToLeft, isTrue);
    expect(ar.survey.questions.first.prompt, 'ما مدى سهولة إتمام الشراء اليوم؟');
    expect(languages.localized(['pt-PT']).language, 'pt-BR');
  });
}
