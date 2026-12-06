// How long the thank-you stays up after the last answer. The same formula runs in every
// MicroSurveys SDK; the test vectors are the shared contract.

/// Shown when the survey has no thank-you text (or a blank one).
const String defaultSuccessMessage = 'Thanks!';

/// The thank-you text: the trimmed `successMessage`, else "Thanks!".
String thanksMessage(String? message) {
  final trimmed = message?.trim() ?? '';
  return trimmed.isEmpty ? defaultSuccessMessage : trimmed;
}

/// How long the thank-you stays: about 200 words a minute of reading plus a second to notice it,
/// kept between 1.3 and 7 seconds, then scaled by the pace (slow 150%, fast 70%). An unknown pace
/// counts as normal.
Duration thanksDuration(String? message, [String? pace]) {
  final chars = thanksMessage(message).runes.length;
  final base = (1000 + 50 * chars).clamp(1300, 7000);
  final percent = switch (pace) {
    'slow' => 150,
    'fast' => 70,
    _ => 100,
  };
  return Duration(milliseconds: (base * percent / 100).round());
}
