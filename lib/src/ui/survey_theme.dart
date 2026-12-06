// Maps the dashboard theme onto concrete style values, starting from the same light and dark
// defaults as the other SDKs and overriding only the keys the project set. Pure, so it's unit
// tested without a device.

import 'dart:ui' show Brightness, Color, FontWeight;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

/// Where a survey shows.
enum SurveyPosition {
  /// A bottom sheet.
  bottom,

  /// A centered dialog.
  center,
}

/// The resolved look of a survey.
class SurveyTheme {
  /// Creates a theme. Most apps use [SurveyTheme.resolve].
  const SurveyTheme({
    required this.scrim,
    required this.surface,
    required this.text,
    required this.secondaryText,
    required this.accent,
    required this.accentText,
    required this.border,
    required this.track,
    required this.cornerRadius,
    required this.sheetCornerRadius,
    required this.nativeSheetCorners,
    required this.dark,
    required this.controlRadius,
    required this.controlHeight,
    required this.spacing,
    required this.textScale,
    required this.titleSize,
    required this.titleWeight,
    required this.titleLineHeight,
    required this.titleLetterSpacing,
    required this.position,
    required this.centerAligned,
    this.fontFamily,
  });

  /// The theme for [project] (the dashboard theme's raw keys), in light or dark.
  /// [presentation] is the survey's own "sheet" or "dialog", which wins over the theme's position.
  factory SurveyTheme.resolve(
    Map<String, Object?>? project, {
    Brightness brightness = Brightness.light,
    String? presentation,
    String? fontFamily,
  }) {
    final p = project ?? const {};
    final dark = brightness == Brightness.dark;
    final base = dark ? _darkPalette : _lightPalette;

    final accent = parseColor(p['accent']) ?? base.accent;
    final controlHeight = _num(p['controlHeight']) ?? 48;
    var cornerRadius = 16.0;
    var sheetCornerRadius = 28.0;
    var controlRadius = 12.0;
    // A configured cornerRadius overrides the device-like sheet corner too, and seeds the control
    // radius (radius - 2) unless controlRadius is set.
    final configured = _num(p['cornerRadius']);
    if (configured != null) {
      cornerRadius = configured;
      sheetCornerRadius = configured;
      controlRadius = configured - 2 < 0 ? 0 : configured - 2;
    }
    controlRadius = _num(p['controlRadius']) ?? controlRadius;
    if (p['controlPill'] == true) controlRadius = controlHeight / 2;

    var position = p['position'] == 'center' ? SurveyPosition.center : SurveyPosition.bottom;
    switch (presentation) {
      case 'dialog' || 'center':
        position = SurveyPosition.center;
      case 'sheet' || 'bottom':
        position = SurveyPosition.bottom;
    }

    final textScale = _num(p['textScale']) ?? 1;
    final weight = p['titleWeight'];
    return SurveyTheme(
      // A fixed ~40% dim of the configured background.
      scrim: (parseColor(p['background']) ?? base.background).withValues(alpha: 0.4),
      surface: parseColor(p['surface']) ?? base.surface,
      text: parseColor(p['text']) ?? base.text,
      secondaryText: parseColor(p['secondaryText']) ?? base.secondaryText,
      accent: accent,
      accentText: parseColor(p['accentText']) ?? base.accentText,
      border: parseColor(p['border']) ?? base.border,
      track: base.track,
      cornerRadius: cornerRadius,
      sheetCornerRadius: sheetCornerRadius,
      nativeSheetCorners: configured == null,
      dark: dark,
      controlRadius: controlRadius,
      controlHeight: controlHeight,
      spacing: _num(p['spacing']) ?? 16,
      textScale: textScale < 0.5 ? 0.5 : textScale,
      titleSize: _num(p['titleSize']) ?? 20,
      titleWeight: _weights[weight is String ? weight.toLowerCase() : ''] ?? FontWeight.w600,
      titleLineHeight: _num(p['titleLineHeight']) ?? 1.1,
      titleLetterSpacing: _num(p['titleLetterSpacing']) ?? 0,
      position: position,
      centerAligned: p['alignment'] == 'center',
      fontFamily: fontFamily ?? systemFontFamily(),
    );
  }

  /// Dim behind a dialog.
  final Color scrim;

  /// Card background.
  final Color surface;

  /// Main text.
  final Color text;

  /// Labels, hints and progress.
  final Color secondaryText;

  /// Buttons and selected controls.
  final Color accent;

  /// Text on the accent color.
  final Color accentText;

  /// Control outlines.
  final Color border;

  /// Neutral fill (Android close button).
  final Color track;

  /// Dialog corner radius, and the sheet's when the project set one.
  final double cornerRadius;

  /// Sheet top-corner radius.
  final double sheetCornerRadius;

  /// No corner radius configured: sheets keep the platform's own corners.
  final bool nativeSheetCorners;

  /// Dark mode.
  final bool dark;

  /// Control corner radius.
  final double controlRadius;

  /// Height of buttons and controls.
  final double controlHeight;

  /// Base spacing.
  final double spacing;

  /// Multiplier for body text (not the title).
  final double textScale;

  /// Question text size.
  final double titleSize;

  /// Question text weight.
  final FontWeight titleWeight;

  /// Question line height, relative to the font's natural line height.
  final double titleLineHeight;

  /// Question letter spacing.
  final double titleLetterSpacing;

  /// Sheet or dialog.
  final SurveyPosition position;

  /// Question text centered rather than leading.
  final bool centerAligned;

  /// A loaded font family, or null for the system font.
  final String? fontFamily;

  /// Selected choice fill.
  Color get accentTint => accent.withValues(alpha: 0.1);

  /// Selected emoji fill.
  Color get accentTintStrong => accent.withValues(alpha: 0.12);

  /// A copy with a different font.
  SurveyTheme withFont(String? family) => SurveyTheme(
    scrim: scrim,
    surface: surface,
    text: text,
    secondaryText: secondaryText,
    accent: accent,
    accentText: accentText,
    border: border,
    track: track,
    cornerRadius: cornerRadius,
    sheetCornerRadius: sheetCornerRadius,
    nativeSheetCorners: nativeSheetCorners,
    dark: dark,
    controlRadius: controlRadius,
    controlHeight: controlHeight,
    spacing: spacing,
    textScale: textScale,
    titleSize: titleSize,
    titleWeight: titleWeight,
    titleLineHeight: titleLineHeight,
    titleLetterSpacing: titleLetterSpacing,
    position: position,
    centerAligned: centerAligned,
    fontFamily: family,
  );
}

class _Palette {
  const _Palette({
    required this.background,
    required this.surface,
    required this.text,
    required this.secondaryText,
    required this.accent,
    required this.accentText,
    required this.border,
    required this.track,
  });
  final Color background, surface, text, secondaryText, accent, accentText, border, track;
}

const _lightPalette = _Palette(
  background: Color(0xFF09090B),
  surface: Color(0xFFFFFFFF),
  text: Color(0xFF18181B),
  secondaryText: Color(0xFF71717A),
  accent: Color(0xFF2E7272),
  accentText: Color(0xFFFFFFFF),
  border: Color(0xFFE4E4E7),
  track: Color(0xFFF4F4F5),
);

const _darkPalette = _Palette(
  background: Color(0xFF000000),
  surface: Color(0xFF1A1A1E),
  text: Color(0xFFFAFAFA),
  secondaryText: Color(0xFFA1A1AA),
  accent: Color(0xFF41B2B2),
  accentText: Color(0xFFFFFFFF),
  border: Color(0xFF333338),
  track: Color(0xFF27272A),
);

const _weights = {
  'regular': FontWeight.w400,
  'medium': FontWeight.w500,
  'semibold': FontWeight.w600,
  'bold': FontWeight.w700,
};

double? _num(Object? value) => value is num && value.isFinite ? value.toDouble() : null;

/// The platform's UI font when no theme font is set. Without Material, Flutter's fallback on
/// Android isn't Roboto (text came out monospaced), so name it; iOS's default is already SF.
String? systemFontFamily() => defaultTargetPlatform == TargetPlatform.android ? 'Roboto' : null;

/// `#RGB`, `#RRGGBB` or `#RRGGBBAA` (the `#` optional) as a color, or null when invalid so the
/// default stays.
Color? parseColor(Object? value) {
  if (value is! String) return null;
  var hex = value.trim();
  if (hex.startsWith('#')) hex = hex.substring(1);
  if (hex.length == 3) hex = hex.split('').map((c) => '$c$c').join();
  if (!RegExp(r'^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$').hasMatch(hex)) return null;
  final rgb = int.parse(hex.substring(0, 6), radix: 16);
  final alpha = hex.length == 8 ? int.parse(hex.substring(6), radix: 16) : 0xFF;
  return Color((alpha << 24) | rgb);
}

/// A corner radius that fits a control of this size: past half the shorter side a pill distorts.
double clampRadius(double radius, double width, double height) {
  final half = (width < height ? width : height) / 2;
  return radius < half ? radius : half;
}
