// The thank-you timing table from the shared contract: every SDK checks the same vectors.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/src/engine/models.dart';
import 'package:microsurveysai/src/runtime/thanks.dart';

void main() {
  final vectors = <(String?, String?, int)>[
    (null, null, 1350),
    ('   ', 'normal', 1350),
    ('Thanks!', 'slow', 2025),
    ('Thanks!', 'fast', 945),
    ('Ok', null, 1300),
    ('Ok', 'fast', 910),
    ('Thanks! We read every response.', null, 2550),
    ('Thanks! We read every response.', 'slow', 3825),
    ('Thanks! We read every response.', 'fast', 1785),
    ('x' * 160, null, 7000),
    ('x' * 160, 'slow', 10500),
    ('x' * 160, 'fast', 4900),
    ('Merci 🌱', null, 1350),
    ('Thanks!', 'unknown', 1350),
  ];

  for (final (message, pace, ms) in vectors) {
    test('($message, $pace) → $ms ms', () => expect(thanksDuration(message, pace).inMilliseconds, ms));
  }

  test('shows the trimmed message, or Thanks! when blank', () {
    expect(thanksMessage(null), 'Thanks!');
    expect(thanksMessage('  \n '), 'Thanks!');
    expect(thanksMessage('  Merci 🌱 '), 'Merci 🌱');
  });

  Survey parsePace(Object? pace) => parseConfig(
    jsonEncode({
      'projectId': 'p',
      'surveys': [
        {
          'id': 's',
          'name': 'Juniper checkout',
          'questions': [],
          'successMessage': 'Thanks for shopping with Juniper!',
          'successPace': pace,
        },
      ],
    }),
  )!.surveys.single;

  test('keeps slow and fast through the config parse; anything else is normal', () {
    expect(parsePace('slow').successPace, 'slow');
    expect(parsePace('fast').successPace, 'fast');
    for (final other in [null, 'normal', 'glacial', 3]) {
      expect(parsePace(other).successPace, isNull);
    }
  });

  test('feeds the parsed pace into the delay', () {
    final survey = parsePace('fast');
    expect(thanksDuration(survey.successMessage, survey.successPace).inMilliseconds, 1855);
  });
}
