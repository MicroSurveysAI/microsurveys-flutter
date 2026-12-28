// `MicroSurvey` shows one survey inline, in the app's own layout (a settings or feedback screen),
// instead of over the app. It ignores triggers and platform targeting: placing it is the app's
// choice. It sends an impression when it appears and the answers when it closes.

import 'package:flutter/widgets.dart';

import '../engine/models.dart';
import '../microsurveys.dart';
import '../runtime/client.dart';
import '../runtime/platform_info.dart';
import 'chrome.dart';
import 'survey_card.dart';
import 'survey_language.dart';
import 'survey_theme.dart';

/// A survey from the dashboard, shown inline. Takes no space until the survey is in the cached
/// config, and none again after it closes.
class MicroSurvey extends StatefulWidget {
  /// Shows the survey with [surveyId] (from the dashboard) using [microSurveys].
  const MicroSurvey({super.key, required this.microSurveys, required this.surveyId, this.onComplete});

  /// The SDK instance.
  final MicroSurveys microSurveys;

  /// The survey's id.
  final String surveyId;

  /// Called with the outcome once the survey has closed.
  final ValueChanged<SurveyResult>? onComplete;

  @override
  State<MicroSurvey> createState() => _MicroSurveyState();
}

class _MicroSurveyState extends State<MicroSurvey> {
  MicroSurveysClient? _client;
  Survey? _survey;
  ActiveSurvey? _showing;
  SurveyResult? _result;
  bool _closed = false;
  void Function()? _unsubscribe;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(MicroSurvey old) {
    super.didUpdateWidget(old);
    if (old.microSurveys != widget.microSurveys || old.surveyId != widget.surveyId) {
      _detach();
      _closed = false;
      _attach();
    }
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  void _attach() {
    final ms = widget.microSurveys;
    final surveyId = widget.surveyId;
    ms.ready.then((_) {
      if (!mounted || widget.microSurveys != ms || widget.surveyId != surveyId) return;
      final client = clientOf(ms);
      if (client == null) return;
      _client = client;
      // The survey may not be cached yet on a first launch: look again after each refresh.
      _unsubscribe = client.onConfigChange(_lookUp);
      _lookUp();
    });
  }

  void _detach() {
    _unsubscribe?.call();
    _unsubscribe = null;
    // Left the screen without finishing: nothing more to send for this showing.
    _showing?.close();
    _showing = null;
    _survey = null;
  }

  void _lookUp() {
    final survey = _client?.survey(widget.surveyId);
    if (!mounted || survey == null || _closed || _showing != null) return;
    setState(() {
      _survey = survey;
      _showing = _client!.presentInline(survey);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _showing?.shown());
  }

  @override
  Widget build(BuildContext context) {
    final survey = _survey;
    final client = _client;
    if (survey == null || client == null || _closed) return const SizedBox.shrink();
    return ValueListenableBuilder<String?>(
      valueListenable: loadedFontOf(widget.microSurveys),
      builder: (context, font, _) => _card(context, client, survey, font),
    );
  }

  Widget _card(BuildContext context, MicroSurveysClient client, Survey survey, String? font) {
    final theme = SurveyTheme.resolve(
      client.theme,
      brightness: MediaQuery.platformBrightnessOf(context),
      fontFamily: font,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surface,
        borderRadius: BorderRadius.circular(theme.cornerRadius),
        border: Border.all(color: theme.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(theme.cornerRadius),
        child: SurveyCard(
          survey: _showing?.localized.survey ?? survey,
          labels: _showing?.localized.labels ?? SurveyLabels.english,
          theme: theme,
          chrome: SurveyChrome.current(iosMajorVersion: iosMajorVersion()),
          variant: CardVariant.inline,
          onResult: (result) {
            _result = result;
            _showing?.close(result);
          },
          onClose: () {
            setState(() => _closed = true);
            final result = _result;
            if (result != null) widget.onComplete?.call(result);
          },
        ),
      ),
    );
  }
}
