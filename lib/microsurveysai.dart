/// In-app micro-surveys for Flutter apps on iOS and Android.
///
/// Create one [MicroSurveys] when the app starts, call `start()`, and `track` the events your
/// surveys trigger on. Published surveys show over the app on their own.
library;

export 'src/engine/models.dart'
    show
        Survey,
        Question,
        QuestionType,
        QuestionConfig,
        ScaleConfig,
        StarsConfig,
        EmojiConfig,
        EmojiOption,
        ThumbsConfig,
        SingleChoiceConfig,
        ChoiceOption,
        OpenTextConfig,
        Trigger,
        TriggerType,
        TriggerStep,
        SurveyTranslation,
        QuestionTranslation;
export 'src/microsurveys.dart' show MicroSurveys;
export 'src/runtime/client.dart' show SurveyResult, SurveyAnswer;
export 'src/ui/micro_survey.dart' show MicroSurvey;
export 'src/ui/microsurveys_ui.dart' show MicroSurveysUI, surveyFromJson;
export 'src/ui/survey_language.dart' show SurveyLabels, LocalizedSurvey, SurveyLocalization;
export 'src/version.dart' show sdkVersion;
