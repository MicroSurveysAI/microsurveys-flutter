// Loads the Google font picked in the dashboard at runtime, in memory only: fonts are never bundled
// in the SDK and never written to disk, the same as the iOS and Android SDKs. The family is
// registered under its own prefixed name, so it never clashes with a font the app ships.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../runtime/transport.dart';

/// Fonts the dashboard offers. Keep in sync with the dashboard picker and the other SDKs.
const List<String> supportedFontFamilies = [
  'Inter',
  'Roboto',
  'Open Sans',
  'Noto Sans',
  'Lato',
  'Montserrat',
  'Poppins',
];

/// Loads Google fonts once per family per launch.
class SurveyFontLoader {
  /// Creates a loader that downloads with [transport].
  SurveyFontLoader(this._transport, {Future<void> Function(String family, List<Uint8List> faces)? register})
    : _register = register ?? _registerWithEngine;

  final Transport _transport;
  final Future<void> Function(String family, List<Uint8List> faces) _register;
  final Map<String, Future<String?>> _loads = {};
  final Map<String, String> _loaded = {};

  /// The family name surveys should use for [family], if it's already loaded.
  String? loaded(String? family) => family == null ? null : _loaded[family];

  /// Loads [family] (400 and 600 weights). Completes with the registered family name, or null when
  /// it isn't offered or can't be fetched (surveys then use the system font).
  Future<String?> load(String? family) {
    if (family == null || !supportedFontFamilies.contains(family)) return Future.value();
    return _loads[family] ??= _fetch(family).then((name) {
      if (name == null) {
        _loads.remove(family); // try again on a later survey
      } else {
        _loaded[family] = name;
      }
      return name;
    });
  }

  Future<String?> _fetch(String family) async {
    try {
      final css = utf8.decode(
        await _transport.download(
          Uri.parse(
            'https://fonts.googleapis.com/css2?family=${family.replaceAll(' ', '+')}:wght@400;600&display=swap',
          ),
          // A non-woff2 user agent makes Google serve plain TTF.
          headers: const {'user-agent': 'Wget/1.20'},
        ),
      );
      final urls = ttfUrls(css);
      if (urls.isEmpty) return null;
      final faces = <Uint8List>[];
      for (final url in urls) {
        try {
          faces.add(Uint8List.fromList(await _transport.download(url)));
        } on Object {
          // A missing face is fine as long as one loads.
        }
      }
      if (faces.isEmpty) return null;
      final name = 'MicroSurveys $family';
      await _register(name, faces);
      return name;
    } on Object {
      return null;
    }
  }

  static Future<void> _registerWithEngine(String family, List<Uint8List> faces) async {
    final loader = FontLoader(family);
    for (final face in faces) {
      loader.addFont(Future.value(ByteData.sublistView(face)));
    }
    await loader.load();
  }
}

/// The `.ttf` URLs in a Google Fonts CSS response.
List<Uri> ttfUrls(String css) => [
  for (final m in RegExp(r'url\((https://[^)]+?\.ttf)\)').allMatches(css)) Uri.parse(m.group(1)!),
];
