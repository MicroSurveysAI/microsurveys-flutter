// How long the thank-you stays up after the last answer. The same formula runs in every
// MicroSurveys SDK; the test vectors are the shared contract.

/// Shown when the survey has no thank-you text (or a blank one).
const String defaultSuccessMessage = 'Thanks!';

/// The thank-you text: the trimmed `successMessage`, else [defaultMessage] (the built-in thanks in
/// the language the survey is shown in; English "Thanks!" otherwise).
String thanksMessage(String? message, {String defaultMessage = defaultSuccessMessage}) {
  final trimmed = message?.trim() ?? '';
  return trimmed.isEmpty ? defaultMessage : trimmed;
}

/// How long the thank-you stays: about 200 words a minute of reading plus a second to notice it,
/// kept between 1.3 and 7 seconds, then scaled by the pace (slow 150%, fast 70%). An unknown pace
/// counts as normal.
Duration thanksDuration(String? message, [String? pace, String defaultMessage = defaultSuccessMessage]) {
  final chars = thanksMessage(message, defaultMessage: defaultMessage).runes.length;
  final base = (1000 + 50 * chars).clamp(1300, 7000);
  final percent = switch (pace) {
    'slow' => 150,
    'fast' => 70,
    _ => 100,
  };
  return Duration(milliseconds: (base * percent / 100).round());
}
