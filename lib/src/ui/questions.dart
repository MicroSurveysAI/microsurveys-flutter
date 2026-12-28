// One input per question type. Each emits the exact answer JSON the API expects
// (`{value: 9}`, `{value: "up"}`, `{choice: "Price"}`, `{text: "…"}`), and takes every visual
// value from the resolved theme. Built from Flutter's base widgets only, so the host app's
// Material or Cupertino theme never leaks in.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../engine/models.dart';
import 'survey_language.dart';
import 'survey_theme.dart';
import 'text_field.dart';

/// The input for [question]. [value] is the current answer (null for none).
class QuestionInput extends StatelessWidget {
  /// Creates an input.
  const QuestionInput({
    super.key,
    required this.question,
    required this.theme,
    required this.value,
    required this.onChanged,
    this.autofocus = false,
    this.labels = SurveyLabels.english,
  });

  /// The card's own words, for screen-reader labels, and its direction.
  final SurveyLabels labels;

  /// The question.
  final Question question;

  /// The look.
  final SurveyTheme theme;

  /// The current answer.
  final JsonMap? value;

  /// Called with each new answer, or null when the answer is cleared.
  final ValueChanged<JsonMap?> onChanged;

  /// Focus a text field as soon as it shows.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final picked = value?['value'];
    return switch (question.config) {
      ScaleConfig(:final min, :final max, :final minLabel, :final maxLabel) => _ScaleInput(
        min: min,
        max: max,
        minLabel: minLabel,
        maxLabel: maxLabel,
        theme: theme,
        rtl: labels.isRightToLeft,
        value: picked is num ? picked : null,
        onPick: (n) => onChanged({'value': n}),
      ),
      StarsConfig(:final count) => _StarsInput(
        count: count,
        theme: theme,
        labels: labels,
        value: picked is num ? picked : null,
        onPick: (n) => onChanged({'value': n}),
      ),
      EmojiConfig(:final options) => _EmojiInput(
        options: options,
        theme: theme,
        value: picked is String ? picked : null,
        onPick: (v) => onChanged({'value': v}),
      ),
      ThumbsConfig() => _ThumbsInput(
        theme: theme,
        labels: labels,
        value: picked is String ? picked : null,
        onPick: (v) => onChanged({'value': v}),
      ),
      SingleChoiceConfig(:final options) => _ChoiceInput(
        options: options,
        theme: theme,
        value: value?['choice'] as String?,
        onPick: (v) => onChanged({'choice': v}),
      ),
      OpenTextConfig(:final placeholder, :final maxLength) => _OpenTextInput(
        key: ValueKey(question.id),
        placeholder: placeholder,
        maxLength: maxLength,
        theme: theme,
        rtl: labels.isRightToLeft,
        autofocus: autofocus,
        // The answer is the trimmed text; empty text is no answer.
        onText: (t) => onChanged(t.trim().isEmpty ? null : {'text': t.trim()}),
      ),
    };
  }
}

/// Whether [value] satisfies the question's `required` rule.
bool isAnswerValid(Question question, JsonMap? value) => !question.required || value != null;

/// A text style at [size] (scaled by the theme) in the theme font.
TextStyle surveyFont(SurveyTheme theme, double size, {FontWeight weight = FontWeight.w400, Color? color}) => TextStyle(
  fontSize: size * theme.textScale,
  fontWeight: weight,
  fontFamily: theme.fontFamily,
  color: color ?? theme.text,
  decoration: TextDecoration.none,
  height: 1.25,
);

/// Controls stop growing past this text scale, so large accessibility sizes don't break rows.
const double maxControlTextScale = 1.6;

Widget _clampText(BuildContext context, Widget child) =>
    MediaQuery.withClampedTextScaling(maxScaleFactor: maxControlTextScale, child: child);

/// A pressable box with the survey's control styling: fill, border, radius, press dimming, and
/// button semantics.
class SurveyControl extends StatefulWidget {
  /// Creates a control.
  const SurveyControl({
    super.key,
    required this.onTap,
    required this.child,
    required this.radius,
    required this.fill,
    required this.borderColor,
    this.label,
    this.selected,
    this.inMutuallyExclusiveGroup = false,
    this.padding = EdgeInsets.zero,
    this.width,
    this.height,
    this.minHeight,
    this.enabled = true,
    this.borderWidth = 1,
  });

  /// Tap handler.
  final VoidCallback onTap;

  /// Contents.
  final Widget child;

  /// Corner radius.
  final double radius;

  /// Background.
  final Color fill;

  /// Outline.
  final Color borderColor;

  /// Screen reader label.
  final String? label;

  /// Selected state for screen readers.
  final bool? selected;

  /// A radio button (one of several).
  final bool inMutuallyExclusiveGroup;

  /// Inner padding.
  final EdgeInsetsGeometry padding;

  /// Fixed width.
  final double? width;

  /// Fixed height.
  final double? height;

  /// Minimum height.
  final double? minHeight;

  /// Tappable.
  final bool enabled;

  /// Outline width.
  final double borderWidth;

  @override
  State<SurveyControl> createState() => _SurveyControlState();
}

class _SurveyControlState extends State<SurveyControl> {
  bool _pressed = false;

  void _press(bool down) {
    if (_pressed != down && mounted) setState(() => _pressed = down);
  }

  @override
  Widget build(BuildContext context) {
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: widget.width,
      height: widget.height,
      constraints: widget.minHeight == null ? null : BoxConstraints(minHeight: widget.minHeight!),
      padding: widget.padding,
      decoration: BoxDecoration(
        color: widget.fill,
        borderRadius: BorderRadius.circular(widget.radius),
        border: widget.borderWidth > 0 ? Border.all(color: widget.borderColor, width: widget.borderWidth) : null,
      ),
      // Centers inside a fixed size, and shrink-wraps the content otherwise.
      child: Center(widthFactor: 1, heightFactor: 1, child: widget.child),
    );
    return Semantics(
      button: !widget.inMutuallyExclusiveGroup,
      inMutuallyExclusiveGroup: widget.inMutuallyExclusiveGroup,
      checked: widget.inMutuallyExclusiveGroup ? (widget.selected ?? false) : null,
      selected: widget.inMutuallyExclusiveGroup ? null : widget.selected,
      enabled: widget.enabled,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: widget.enabled ? widget.onTap : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => _press(true) : null,
        onTapUp: widget.enabled ? (_) => _press(false) : null,
        onTapCancel: () => _press(false),
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 90),
          opacity: !widget.enabled ? 0.45 : (_pressed ? 0.85 : 1),
          child: box,
        ),
      ),
    );
  }
}

// ── Scale (NPS / CES) ───────────────────────────────────────────────────────────

const double _chipGap = 8;
const double _chipMinSide = 44;

class _ScaleInput extends StatelessWidget {
  const _ScaleInput({
    required this.min,
    required this.max,
    required this.minLabel,
    required this.maxLabel,
    required this.theme,
    required this.rtl,
    required this.value,
    required this.onPick,
  });

  final int min, max;
  final String? minLabel, maxLabel;
  final SurveyTheme theme;
  final bool rtl;
  final num? value;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    // A malformed (reversed) range from the server still draws.
    final lo = math.min(min, max), hi = math.max(min, max);
    final points = [for (var i = lo; i <= hi; i++) i];
    // Short scales (up to 7, e.g. CES 1–7) stretch to fill the row like a segmented control, never
    // taller than wide. Longer ones (NPS 0–10) wrap as centered rows of square chips.
    final compact = points.length <= 7;
    final labels = minLabel != null || maxLabel != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final chipWidth = compact ? (width - _chipGap * (points.length - 1)) / points.length : _chipMinSide;
        final chipHeight = compact ? math.min(theme.controlHeight, chipWidth) : _chipMinSide;
        Widget chip(int n) {
          final on = value == n;
          return SurveyControl(
            onTap: () => onPick(n),
            label: '$n',
            selected: on,
            width: compact ? chipWidth : null,
            height: chipHeight,
            radius: clampRadius(theme.controlRadius, compact ? chipWidth : _chipMinSide, chipHeight),
            fill: on ? theme.accent : theme.surface,
            borderColor: on ? theme.accent : theme.border,
            // Flutter draws the 1pt border outside the padding: 9 + 1 matches the native 10pt inset.
            padding: compact ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 9),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: compact ? 0 : _chipMinSide - 20),
              child: _clampText(
                context,
                Text(
                  '$n',
                  textAlign: TextAlign.center,
                  style: surveyFont(theme, 16, weight: FontWeight.w500, color: on ? theme.accentText : theme.text),
                ),
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact)
              Row(
                children: [
                  for (final (i, n) in points.indexed) ...[if (i > 0) const SizedBox(width: _chipGap), chip(n)],
                ],
              )
            else
              Wrap(
                alignment: WrapAlignment.center,
                spacing: _chipGap,
                runSpacing: _chipGap,
                children: [for (final n in points) chip(n)],
              ),
            if (labels)
              Padding(
                padding: const EdgeInsets.only(top: 10, left: 2, right: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        minLabel ?? '',
                        maxLines: 2,
                        style: surveyFont(theme, 13, color: theme.secondaryText),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        maxLabel ?? '',
                        maxLines: 2,
                        // The end of the row: the left side when the card is right to left.
                        textAlign: rtl ? TextAlign.left : TextAlign.right,
                        style: surveyFont(theme, 13, color: theme.secondaryText),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

// ── Stars (CSAT_STAR) ───────────────────────────────────────────────────────────

class _StarsInput extends StatelessWidget {
  const _StarsInput({
    required this.count,
    required this.theme,
    required this.labels,
    required this.value,
    required this.onPick,
  });

  final int count;
  final SurveyTheme theme;
  final SurveyLabels labels;
  final num? value;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final total = math.max(1, count);
    return LayoutBuilder(
      builder: (context, constraints) {
        // 40pt stars, smaller when many don't fit in one row.
        final side = math.min(40.0, (constraints.maxWidth - 6 * (total - 1)) / total);
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var n = 1; n <= total; n++) ...[
              if (n > 1) const SizedBox(width: 6),
              Semantics(
                button: true,
                selected: value == n,
                label: labels.rating(n, total),
                excludeSemantics: true,
                onTap: () => onPick(n),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onPick(n),
                  child: SizedBox(
                    width: math.max(side, 1),
                    height: 48,
                    child: Center(
                      child: CustomPaint(
                        size: Size.square(math.max(side, 1)),
                        painter: StarPainter(color: theme.accent, filled: value != null && n <= value!),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A five-pointed star, filled or outlined.
class StarPainter extends CustomPainter {
  /// Creates a painter.
  const StarPainter({required this.color, required this.filled});

  /// Star color.
  final Color color;

  /// Filled rather than outlined.
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero).translate(0, r * 0.05);
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final radius = i.isEven ? r : r * 0.45;
      final angle = -math.pi / 2 + i * math.pi / 5;
      final p = c + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true
      ..strokeJoin = StrokeJoin.round;
    if (filled) {
      canvas.drawPath(path, paint..style = PaintingStyle.fill);
      canvas.drawPath(
        path,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.08,
      );
    } else {
      canvas.drawPath(
        path,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.09,
      );
    }
  }

  @override
  bool shouldRepaint(StarPainter old) => old.color != color || old.filled != filled;
}

// ── Emoji (CSAT_EMOJI) ──────────────────────────────────────────────────────────

class _EmojiInput extends StatelessWidget {
  const _EmojiInput({required this.options, required this.theme, required this.value, required this.onPick});

  final List<EmojiOption> options;
  final SurveyTheme theme;
  final String? value;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 12,
      children: [
        for (final o in options)
          SurveyControl(
            onTap: () => onPick(o.value),
            label: (o.label?.isNotEmpty ?? false) ? o.label : o.value,
            selected: value == o.value,
            radius: theme.controlRadius,
            fill: value == o.value ? theme.accentTintStrong : theme.surface,
            borderColor: value == o.value ? theme.accent : theme.border,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 42),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MediaQuery.withNoTextScaling(
                    child: Text(
                      o.emoji,
                      style: const TextStyle(fontSize: 32, height: 1.25, decoration: TextDecoration.none),
                    ),
                  ),
                  if (o.label?.isNotEmpty ?? false)
                    _clampText(
                      context,
                      Text(
                        o.label!,
                        textAlign: TextAlign.center,
                        style: surveyFont(theme, 13, color: theme.secondaryText),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ── Thumbs ──────────────────────────────────────────────────────────────────────

class _ThumbsInput extends StatelessWidget {
  const _ThumbsInput({required this.theme, required this.labels, required this.value, required this.onPick});

  final SurveyTheme theme;
  final SurveyLabels labels;
  final String? value;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    Widget side(String v, String emoji, String label) => Expanded(
      child: SurveyControl(
        onTap: () => onPick(v),
        label: label,
        selected: value == v,
        height: theme.controlHeight,
        radius: clampRadius(theme.controlRadius, double.infinity, theme.controlHeight),
        fill: value == v ? theme.accent : theme.surface,
        borderColor: value == v ? theme.accent : theme.border,
        child: MediaQuery.withNoTextScaling(
          child: Text(emoji, style: const TextStyle(fontSize: 28, height: 1.2, decoration: TextDecoration.none)),
        ),
      ),
    );
    return Row(
      children: [side('up', '👍', labels.thumbsUp), const SizedBox(width: 16), side('down', '👎', labels.thumbsDown)],
    );
  }
}

// ── Single choice ───────────────────────────────────────────────────────────────

class _ChoiceInput extends StatelessWidget {
  const _ChoiceInput({required this.options, required this.theme, required this.value, required this.onPick});

  final List<ChoiceOption> options;
  final SurveyTheme theme;
  final String? value;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, o) in options.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          SurveyControl(
            onTap: () => onPick(o.value),
            label: o.label,
            selected: value == o.value,
            inMutuallyExclusiveGroup: true,
            minHeight: theme.controlHeight,
            radius: clampRadius(theme.controlRadius, double.infinity, theme.controlHeight),
            fill: value == o.value ? theme.accentTint : theme.surface,
            borderColor: value == o.value ? theme.accent : theme.border,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            child: Row(
              children: [
                Expanded(child: Text(o.label, style: surveyFont(theme, 16))),
                const SizedBox(width: 12),
                _Radio(on: value == o.value, theme: theme),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Radio extends StatelessWidget {
  const _Radio({required this.on, required this.theme});

  final bool on;
  final SurveyTheme theme;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? theme.accent : null,
        border: Border.all(color: on ? theme.accent : theme.border, width: 1.5),
      ),
      child: on ? CustomPaint(painter: CheckPainter(color: theme.accentText, strokeWidth: 2)) : null,
    );
  }
}

/// A check mark, centered in its box.
class CheckPainter extends CustomPainter {
  /// Creates a painter.
  const CheckPainter({required this.color, required this.strokeWidth});

  /// Stroke color.
  final Color color;

  /// Stroke width.
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final o = Offset((size.width - s) / 2, (size.height - s) / 2);
    final path = Path()
      ..moveTo(o.dx + s * 0.28, o.dy + s * 0.52)
      ..lineTo(o.dx + s * 0.44, o.dy + s * 0.67)
      ..lineTo(o.dx + s * 0.73, o.dy + s * 0.35);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(CheckPainter old) => old.color != color || old.strokeWidth != strokeWidth;
}

// ── Open text ───────────────────────────────────────────────────────────────────

class _OpenTextInput extends StatefulWidget {
  const _OpenTextInput({
    super.key,
    required this.placeholder,
    required this.maxLength,
    required this.theme,
    required this.rtl,
    required this.autofocus,
    required this.onText,
  });

  final String? placeholder;
  final int? maxLength;
  final SurveyTheme theme;
  final bool rtl;
  final bool autofocus;
  final ValueChanged<String> onText;

  @override
  State<_OpenTextInput> createState() => _OpenTextInputState();
}

class _OpenTextInputState extends State<_OpenTextInput> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SurveyTextField(
          controller: _controller,
          focusNode: _focus,
          autofocus: widget.autofocus,
          placeholder: widget.placeholder,
          maxLength: widget.maxLength,
          theme: theme,
          minHeight: theme.controlHeight * 2,
          onChanged: (t) {
            setState(() {});
            widget.onText(t);
          },
        ),
        if (widget.maxLength != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${_controller.text.characters.length}/${widget.maxLength}',
              textAlign: widget.rtl ? TextAlign.left : TextAlign.right,
              style: surveyFont(theme, 13, color: theme.secondaryText),
            ),
          ),
      ],
    );
  }
}
