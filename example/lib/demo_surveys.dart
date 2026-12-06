// The demo surveys, matching the iOS and Android demo apps row for row. Juniper is the example
// plant-delivery shop used across MicroSurveys docs and demos.

import 'package:microsurveysai/microsurveysai.dart';

class DemoSurvey {
  const DemoSurvey(this.title, this.subtitle, this.questions, {this.dismissible = true});

  final String title;
  final String subtitle;
  final List<Question> questions;
  final bool dismissible;

  Survey get survey => Survey(id: 'demo', name: title, questions: questions, dismissible: dismissible);
}

Question _q(String id, int order, QuestionType type, String prompt, bool required, QuestionConfig config) =>
    Question(id: id, order: order, type: type, prompt: prompt, required: required, config: config);

final _emoji = _q(
  'q1',
  0,
  QuestionType.csatEmoji,
  'How was your Juniper delivery?',
  true,
  const EmojiConfig(
    options: [
      EmojiOption(value: '1', emoji: '😡', label: 'Awful'),
      EmojiOption(value: '2', emoji: '🙁', label: 'Bad'),
      EmojiOption(value: '3', emoji: '😐', label: 'Okay'),
      EmojiOption(value: '4', emoji: '🙂', label: 'Good'),
      EmojiOption(value: '5', emoji: '😍', label: 'Great'),
    ],
  ),
);

final _nps = _q(
  'q1',
  0,
  QuestionType.nps,
  'How likely are you to recommend Juniper to a friend?',
  true,
  const ScaleConfig(min: 0, max: 10, minLabel: 'Not likely', maxLabel: 'Very likely'),
);

final List<DemoSurvey> demoSurveys = [
  DemoSurvey('CSAT – Emoji', '', [_emoji]),
  DemoSurvey('NPS 0–10', 'Wraps onto two rows', [_nps]),
  DemoSurvey('CSAT – Stars', '', [
    _q('q1', 0, QuestionType.csatStar, 'How happy are you with your new plant?', true, const StarsConfig(count: 5)),
  ]),
  DemoSurvey('CES 1–7', 'Fills the row; round chips', [
    _q(
      'q1',
      0,
      QuestionType.ces,
      'How easy was it to track your order?',
      true,
      const ScaleConfig(min: 1, max: 7, minLabel: 'Very difficult', maxLabel: 'Very easy'),
    ),
  ]),
  DemoSurvey('Thumbs', '', [
    _q('q1', 0, QuestionType.thumbs, 'Were the care instructions helpful?', true, const ThumbsConfig()),
  ]),
  DemoSurvey('Single choice', '', [
    _q(
      'q1',
      0,
      QuestionType.singleChoice,
      'What brought you to Juniper today?',
      true,
      const SingleChoiceConfig(
        options: [
          ChoiceOption(value: 'buy', label: 'Buy a plant'),
          ChoiceOption(value: 'track', label: 'Track my order'),
          ChoiceOption(value: 'care', label: 'Get plant care help'),
        ],
      ),
    ),
  ]),
  DemoSurvey('Open text', 'Keyboard opens', [
    _q(
      'q1',
      0,
      QuestionType.openText,
      "Anything else you'd like to tell us?",
      false,
      const OpenTextConfig(placeholder: 'Type here…', maxLength: 280),
    ),
  ]),
  DemoSurvey('Multi-question', 'Emoji → NPS → Stars → Text', [
    _q(
      'q1',
      0,
      QuestionType.csatEmoji,
      'How was your delivery?',
      true,
      const EmojiConfig(
        options: [
          EmojiOption(value: '1', emoji: '🙁', label: 'Bad'),
          EmojiOption(value: '2', emoji: '😐', label: 'Okay'),
          EmojiOption(value: '3', emoji: '😍', label: 'Great'),
        ],
      ),
    ),
    _q('q2', 1, QuestionType.nps, 'How likely are you to recommend us?', true, const ScaleConfig(min: 0, max: 10)),
    _q('q3', 2, QuestionType.csatStar, "Rate your plant's condition", true, const StarsConfig(count: 5)),
    _q('q4', 3, QuestionType.openText, 'Anything else?', false, const OpenTextConfig()),
  ]),
  DemoSurvey('Required NPS', 'No close button; back is blocked', [_nps], dismissible: false),
];
