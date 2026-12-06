import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/microsurveysai.dart';

void main() {
  test('version is a plain X.Y.Z', () {
    expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(sdkVersion), isTrue);
  });
}
