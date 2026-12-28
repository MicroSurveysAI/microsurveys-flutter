// The content of a survey: progress ("1 of 3"), close button, the current question and its input,
// and a Next/Submit button. Handles moving through questions, required answers, the thank-you,
// and reporting the result. The caller supplies the frame (sheet, dialog or inline box).

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../engine/models.dart';
import '../runtime/client.dart';
import '../runtime/thanks.dart';
import 'chrome.dart';
import 'questions.dart';
import 'survey_language.dart';
import 'survey_theme.dart';

/// How the card is framed.
enum CardVariant {
  /// In a bottom sheet (room for the grabber).
  sheet,

  /// In a centered dialog.
  dialog,

  /// Inline in the app's own layout.
  inline,
}

/// The survey card.
class SurveyCard extends StatefulWidget {
  /// Creates a card.
  const SurveyCard({
    super.key,
    required this.survey,
    required this.theme,
    required this.chrome,
    required this.variant,
    required this.onResult,
    required this.onClose,
    this.bottomInset = 0,
    this.labels = SurveyLabels.english,
  });

  /// The survey (already in the language it's shown in).
  final Survey survey;

  /// The card's own words (buttons, screen-reader labels, the default thank-you) and direction.
  final SurveyLabels labels;

  /// The look.
  final SurveyTheme theme;

  /// Platform chrome.
  final SurveyChrome chrome;

  /// The frame.
  final CardVariant variant;

  /// Space to keep below the button (e.g. the home indicator).
  final double bottomInset;

  /// Called once, as soon as the outcome is known (submit or dismiss).
  final ValueChanged<SurveyResult> onResult;

  /// Called when the card is done: right after a dismissal, or after the thank-you.
  final VoidCallback onClose;

  @override
  State<SurveyCard> createState() => SurveyCardState();
}

/// The card's state; [dismiss] closes it as the user would (scrim tap, swipe, back).
class SurveyCardState extends State<SurveyCard> {
  late final List<Question> _questions = [...widget.survey.questions]..sort((a, b) => a.order.compareTo(b.order));
  int _index = 0;
  // Answers commit when the user advances, so a dismissal reports only questions moved past.
  final Map<String, JsonMap> _committed = {};
  JsonMap? _current;
  bool _done = false;
  bool _reported = false;
  bool _closed = false;
  Timer? _thanksTimer;
  double _height = 0;

  bool get _dismissible => widget.survey.dismissible != false;

  @override
  void initState() {
    super.initState();
    // A survey with no questions (misconfigured) has nothing to show.
    if (_questions.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => dismiss());
  }

  @override
  void dispose() {
    _thanksTimer?.cancel();
    super.dispose();
  }

  /// Closes the survey as dismissed. Does nothing once the outcome is known.
  void dismiss() {
    if (_report(completed: false)) widget.onClose();
  }

  bool _report({required bool completed}) {
    if (_reported) return false;
    _reported = true;
    widget.onResult(
      SurveyResult(
        answers: [
          for (final q in _questions)
            if (_committed[q.id] != null) SurveyAnswer(questionId: q.id, value: _committed[q.id]!),
        ],
        completed: completed,
        dismissed: !completed,
      ),
    );
    return true;
  }

  void _advance() {
    final question = _questions[_index];
    if (!isAnswerValid(question, _current)) return;
    if (_current != null) _committed[question.id] = _current!;
    if (_index < _questions.length - 1) {
      setState(() {
        _index += 1;
        _current = null;
      });
      return;
    }
    if (_report(completed: true)) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _done = true);
      // Doubled for screen readers, so the message can be read out.
      final duration = thanksDuration(widget.survey.successMessage, widget.survey.successPace, widget.labels.thanks);
      final screenReader = MediaQuery.maybeAccessibleNavigationOf(context) ?? false;
      _thanksTimer = Timer(screenReader ? duration * 2 : duration, _closeThanks);
    }
  }

  void _closeThanks() {
    if (_closed) return;
    _closed = true;
    _thanksTimer?.cancel();
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    // A clean base text style: outside Material, an app's fallback style (heavy, monospaced, with a
    // debug underline) would otherwise leak into anything that doesn't set every property.
    final theme = widget.theme;
    final card = DefaultTextStyle(
      style: TextStyle(
        inherit: false,
        fontSize: 16 * theme.textScale,
        fontWeight: FontWeight.w400,
        fontFamily: theme.fontFamily,
        color: theme.text,
        decoration: TextDecoration.none,
        height: 1.25,
      ),
      child: _build(context),
    );
    // A survey in a known language sets its direction: right to left for Arabic and Hebrew, left to
    // right otherwise, whatever the app's (an English survey in an Arabic app stays left to right).
    // Its language unknown, the card keeps the app's direction.
    if (!widget.labels.forcesDirection) return card;
    return Directionality(
      textDirection: widget.labels.isRightToLeft ? TextDirection.rtl : TextDirection.ltr,
      child: card,
    );
  }

  Widget _build(BuildContext context) {
    if (_questions.isEmpty) return const SizedBox.shrink();
    final theme = widget.theme;
    final pad = theme.spacing + 4;
    // Extra top room on the sheet so the title and close button clear the grabber.
    final topInset = widget.variant == CardVariant.sheet ? pad + 12 : pad;

    if (_done) return _thanks(theme, pad);

    final question = _questions[_index];
    final valid = isAnswerValid(question, _current);
    final isLast = _index == _questions.length - 1;
    final hasProgress = _questions.length > 1;
    final titleStyle = TextStyle(
      fontSize: theme.titleSize,
      fontWeight: theme.titleWeight,
      fontFamily: theme.fontFamily,
      height: 1.2 * theme.titleLineHeight,
      letterSpacing: theme.titleLetterSpacing,
      color: theme.text,
      decoration: TextDecoration.none,
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasProgress)
          Padding(
            padding: EdgeInsets.only(top: topInset, left: pad, right: pad),
            child: Text(
              widget.labels.progress(_index + 1, _questions.length),
              style: surveyFont(theme, 13, color: theme.secondaryText),
            ),
          ),
        Flexible(
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(pad, hasProgress ? theme.spacing : topInset, pad, 4),
            child: _FadeIn(
              key: ValueKey(question.id),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    // Room for the close button, on the side it sits.
                    padding: widget.labels.isRightToLeft
                        ? EdgeInsets.only(left: _dismissible ? 48 : 0)
                        : EdgeInsets.only(right: _dismissible ? 48 : 0),
                    child: Semantics(
                      header: true,
                      child: Text(
                        question.prompt,
                        textAlign: theme.centerAligned ? TextAlign.center : TextAlign.start,
                        style: titleStyle,
                      ),
                    ),
                  ),
                  SizedBox(height: theme.spacing + 8),
                  QuestionInput(
                    question: question,
                    theme: theme,
                    labels: widget.labels,
                    value: _current,
                    autofocus: widget.variant != CardVariant.inline,
                    onChanged: (v) => setState(() => _current = v),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            pad,
            theme.spacing - 4,
            pad,
            pad > widget.bottomInset ? pad : widget.bottomInset,
          ),
          child: SurveyControl(
            onTap: _advance,
            enabled: valid,
            label: isLast ? widget.labels.submit : widget.labels.next,
            height: theme.controlHeight,
            radius: clampRadius(theme.controlRadius, double.infinity, theme.controlHeight),
            fill: theme.accent,
            borderColor: theme.accent,
            borderWidth: 0,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: maxControlTextScale,
              child: Text(
                isLast ? widget.labels.submit : widget.labels.next,
                style: surveyFont(theme, 16, weight: FontWeight.w600, color: theme.accentText),
              ),
            ),
          ),
        ),
      ],
    );

    final ios = widget.chrome.ios;
    return _MeasureSize(
      onChange: (size) => _height = size.height,
      child: Stack(
        children: [
          content,
          if (_dismissible)
            Positioned(
              // iOS pins the 44pt button `pad` from the corner; Android sits a little tighter. It
              // moves to the left corner when the card is right to left (Arabic, Hebrew).
              top: ios ? pad - 4 : (widget.variant == CardVariant.sheet ? pad + 4 : pad - 6),
              left: widget.labels.isRightToLeft ? (ios ? pad - 4 : pad - 6) : null,
              right: widget.labels.isRightToLeft ? null : (ios ? pad - 4 : pad - 6),
              child: SurveyCloseButton(
                theme: theme,
                chrome: widget.chrome,
                label: widget.labels.close,
                onPressed: dismiss,
              ),
            ),
        ],
      ),
    );
  }

  Widget _thanks(SurveyTheme theme, double pad) {
    // Keep the card's height so the sheet doesn't jump; a tap closes it at once.
    return Semantics(
      liveRegion: true,
      // No spoken hint: it would be English in every language (iOS and Android have none either).
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _closeThanks,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: _height),
          child: Padding(
            padding: EdgeInsets.fromLTRB(pad, pad, pad, pad > widget.bottomInset ? pad : widget.bottomInset),
            // heightFactor 1: as tall as the content or the old card, not the whole screen.
            child: Center(
              heightFactor: 1,
              child: _FadeIn(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: theme.accent, shape: BoxShape.circle),
                      child: CustomPaint(painter: CheckPainter(color: theme.accentText, strokeWidth: 3.2)),
                    ),
                    SizedBox(height: theme.spacing),
                    Text(
                      thanksMessage(widget.survey.successMessage, defaultMessage: widget.labels.thanks),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: theme.titleSize,
                        fontWeight: theme.titleWeight,
                        fontFamily: theme.fontFamily,
                        height: 1.2 * theme.titleLineHeight,
                        letterSpacing: theme.titleLetterSpacing,
                        color: theme.text,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades its child in when it first shows (each question, the thank-you).
class _FadeIn extends StatefulWidget {
  const _FadeIn({super.key, required this.child});

  final Widget child;

  @override
  State<_FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<_FadeIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _controller, child: widget.child);
}

/// Reports its child's size after layout.
class _MeasureSize extends StatefulWidget {
  const _MeasureSize({required this.onChange, required this.child});

  final ValueChanged<Size> onChange;
  final Widget child;

  @override
  State<_MeasureSize> createState() => _MeasureSizeState();
}

class _MeasureSizeState extends State<_MeasureSize> {
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final size = context.size;
      if (mounted && size != null) widget.onChange(size);
    });
    return widget.child;
  }
}
