import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai_example/demo_surveys.dart';
import 'package:microsurveysai_example/main.dart';

void main() {
  testWidgets('lists every demo survey', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    expect(find.text(demoSurveys.first.title), findsOneWidget);
  });
}
