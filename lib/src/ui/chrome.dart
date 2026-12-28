// Platform chrome the native SDKs get from the system, drawn here so a Flutter survey looks the
// same on the same device: iOS 26+ floats the sheet inset from the screen edges with concentric
// corners and uses a glass close button; older iOS uses a filled circle with a cut-out cross;
// Android keeps a neutral filled circle.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'survey_theme.dart';

/// Which chrome to draw.
class SurveyChrome {
  /// Creates chrome settings.
  const SurveyChrome({required this.ios, required this.glass});

  /// Chrome for the current platform. [iosMajorVersion] is the iOS version, when known.
  factory SurveyChrome.current({int? iosMajorVersion}) {
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    return SurveyChrome(ios: ios, glass: ios && (iosMajorVersion ?? 0) >= 26);
  }

  /// Running on iOS.
  final bool ios;

  /// iOS 26+ glass chrome.
  final bool glass;

  /// Inset of a floating iOS 26 sheet from the screen edges, measured from the native sheet.
  static const double floatingSheetInset = 8;

  /// Corner radius of a floating iOS 26 sheet on Face ID iPhones.
  static const double floatingSheetRadius = 52;
}

/// The survey's close button.
class SurveyCloseButton extends StatefulWidget {
  /// Creates a button.
  const SurveyCloseButton({
    super.key,
    required this.theme,
    required this.chrome,
    required this.onPressed,
    this.label = 'Close survey',
  });

  /// The look.
  final SurveyTheme theme;

  /// Platform chrome.
  final SurveyChrome chrome;

  /// Tap handler.
  final VoidCallback onPressed;

  /// Screen-reader label, in the language the survey is shown in.
  final String label;

  @override
  State<SurveyCloseButton> createState() => _SurveyCloseButtonState();
}

class _SurveyCloseButtonState extends State<SurveyCloseButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final dark = theme.dark;
    late final double side, cross, thickness;
    late final Color fill, crossColor;
    Border? border;
    List<BoxShadow>? shadow;
    if (widget.chrome.glass) {
      side = 44;
      cross = 19;
      thickness = 2.6;
      fill = dark ? const Color(0xEB48484A) : const Color(0xF0FFFFFF);
      crossColor = dark ? const Color(0xEBFFFFFF) : const Color(0xE0000000);
      border = Border.all(color: dark ? const Color(0x29FFFFFF) : const Color(0x24000000), width: 0.5);
      shadow = [
        BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.3 : 0.08), blurRadius: 8, offset: const Offset(0, 2)),
      ];
    } else if (widget.chrome.ios) {
      side = 31;
      cross = 12;
      thickness = 2.4;
      fill = dark ? const Color(0x99EBEBF5) : const Color(0x993C3C43);
      crossColor = theme.surface;
    } else {
      side = 32;
      cross = 13;
      thickness = 2;
      fill = theme.track;
      crossColor = theme.secondaryText;
    }
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onPressed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onPressed,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Opacity(
              opacity: _pressed ? 0.7 : 1,
              child: Container(
                width: side,
                height: side,
                decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: border, boxShadow: shadow),
                child: CustomPaint(painter: _CrossPainter(crossColor, cross, thickness)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CrossPainter extends CustomPainter {
  _CrossPainter(this.color, this.length, this.thickness);

  final Color color;
  final double length, thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final d = length / 2 / 1.4142;
    final paint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas
      ..drawLine(c.translate(-d, -d), c.translate(d, d), paint)
      ..drawLine(c.translate(-d, d), c.translate(d, -d), paint);
  }

  @override
  bool shouldRepaint(_CrossPainter old) => old.color != color || old.length != length || old.thickness != thickness;
}
