// The public entry point. It wires the core client to the app: storage (shared_preferences), the
// app's lifecycle, its version and language, and presentation on the app's navigator. An app sets
// it up in two lines:
//
//     final ms = MicroSurveys(apiKey: 'ms_live_…');
//     ms.start();
//
// Storage loads asynchronously, so calls made before it's ready wait and run in order.

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'runtime/client.dart';
import 'runtime/identity.dart';
import 'runtime/log.dart';
import 'runtime/platform_info.dart';
import 'runtime/prefs_storage.dart';
import 'runtime/storage.dart';
import 'runtime/transport.dart';
import 'ui/font_loader.dart';
import 'ui/microsurveys_ui.dart';
import 'ui/survey_language.dart';

/// In-app micro-surveys. Create one when the app starts, call [start], and [track] the events your
/// surveys trigger on. Published surveys then show over the app on their own.
class MicroSurveys {
  /// Creates the SDK for the project with [apiKey] (`ms_live_…` or `ms_test_…`, from the
  /// dashboard). Call it in `main()` or later; it doesn't need `runApp` to have run.
  ///
  /// - [baseUrl]: only for self-hosted deployments.
  /// - [appVersion]: your app's version, sent with responses. Read from the app when omitted.
  /// - [navigatorKey]: the navigator to show surveys on. Surveys find the app's root navigator on
  ///   their own; pass this only if they should show somewhere else.
  /// - [refreshOnForeground]: refresh a cached config older than 12 hours when the app comes back
  ///   to the foreground. On by default.
  MicroSurveys({
    required String apiKey,
    String baseUrl = defaultBaseUrl,
    String? appVersion,
    GlobalKey<NavigatorState>? navigatorKey,
    bool refreshOnForeground = true,
    @visibleForTesting KeyValueStorage? storage,
    @visibleForTesting Transport? transport,
    @visibleForTesting String? platform,
  }) : _navigatorKey = navigatorKey {
    WidgetsFlutterBinding.ensureInitialized();
    final resolvedTransport = transport ?? defaultTransport();
    _fonts = SurveyFontLoader(resolvedTransport);
    final resolvedPlatform = platform ?? platformName();
    if (resolvedPlatform == null) {
      msLog('this platform is not supported (iOS and Android only); surveys are off');
      ready = Future.value();
      return;
    }
    ready = _setUp(
      apiKey: apiKey,
      baseUrl: baseUrl,
      appVersion: appVersion,
      refreshOnForeground: refreshOnForeground,
      storage: storage,
      transport: resolvedTransport,
      platform: resolvedPlatform,
    );
  }

  /// Whether the SDK logs what it does to the console, prefixed "[MicroSurveys]". On in debug
  /// builds, off in release builds.
  static bool get loggingEnabled => msLoggingEnabled;
  static set loggingEnabled(bool value) => msLoggingEnabled = value;

  /// Completes once storage has loaded and the SDK is ready. Calls made before then are kept and
  /// run in order, so there's no need to wait for it.
  late final Future<void> ready;

  final GlobalKey<NavigatorState>? _navigatorKey;
  late final SurveyFontLoader _fonts;
  final ValueNotifier<String?> _loadedFont = ValueNotifier(null);
  MicroSurveysClient? _client;
  List<void Function(MicroSurveysClient client)>? _pending = [];
  AppLifecycleListener? _lifecycle;
  final Queue<ActiveSurvey> _queue = Queue();
  bool _showing = false;

  Future<void> _setUp({
    required String apiKey,
    required String baseUrl,
    required String? appVersion,
    required bool refreshOnForeground,
    required KeyValueStorage? storage,
    required Transport transport,
    required String platform,
  }) async {
    final kv = storage ?? await PrefsStorage.load();
    final client = _client = MicroSurveysClient(
      apiKey: apiKey,
      baseUrl: baseUrl,
      platform: platform,
      storage: kv,
      transport: transport,
      osVersion: osVersion(),
      appVersion: appVersion ?? await _readAppVersion(),
      locale: () => preferredLanguages.firstOrNull,
      preferredLanguages: () => preferredLanguages,
      appLanguage: () => normalizeLanguage(_localeOverride),
      refreshOnForeground: refreshOnForeground,
      canPresent: _canPresent,
    );
    client
      ..onPresent(_enqueue)
      ..onConfigChange(_loadFont);
    _loadFont();
    // Shown/hidden rather than resumed/inactive: pulling down a system panel isn't a new session.
    _lifecycle = AppLifecycleListener(onShow: client.onForeground, onHide: client.onBackground);
    final pending = _pending ?? const [];
    _pending = null;
    for (final run in pending) {
      run(client);
    }
  }

  static Future<String?> _readAppVersion() async {
    try {
      final version = (await PackageInfo.fromPlatform()).version;
      return version.isEmpty ? null : version;
    } on Object {
      return null;
    }
  }

  void _withClient(void Function(MicroSurveysClient client) run) {
    final client = _client;
    if (client != null) {
      run(client);
    } else {
      _pending?.add(run);
    }
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────────

  /// Sends anything queued from earlier sessions, loads the config and starts checking for
  /// surveys. Call it once when the app starts.
  void start() => _withClient((c) {
    msLog('starting');
    c.start();
  });

  /// Stops checking for surveys and cancels any waiting to show. Answers not yet sent are kept for
  /// the next [start].
  void stop() => _withClient((c) => c.stop());

  /// Fetches the latest config now. Surveys refresh on their own; this is for testing a change
  /// right after publishing it.
  Future<void> refreshConfig() async {
    await ready;
    await _client?.refreshConfig();
  }

  // ── Identity and events ───────────────────────────────────────────────────────

  /// Sets the signed-in user (null when signed out) and merges [properties] into the properties
  /// audience targeting matches on, e.g. `{'plan': 'pro'}`.
  void setUser(String? userId, [Map<String, Object?>? properties]) => _withClient((c) => c.setUser(userId, properties));

  /// Records an event, e.g. `track('checkout_completed', {'cart_size': 3})`. A survey that
  /// triggers on it shows after its delay, if this user is eligible.
  void track(String name, [Map<String, Object?> properties = const {}]) =>
      _withClient((c) => c.track(name, properties));

  /// Identity from an analytics SDK, e.g. Amplitude's user id and device id. Its ids take
  /// precedence over [setUser].
  void updateAnalyticsIdentity({
    String? userId,
    String? deviceId,
    Map<String, Object?>? userProperties,
    Map<String, Object?>? setOnceProperties,
    List<String>? unsetProperties,
  }) => _withClient(
    (c) => c.updateAnalyticsIdentity(
      AnalyticsIdentity(
        userId: userId,
        deviceId: deviceId,
        userProperties: userProperties,
        setOnceProperties: setOnceProperties,
        unsetProperties: unsetProperties,
      ),
    ),
  );

  // ── Language ──────────────────────────────────────────────────────────────────

  String? _localeOverride;

  /// The language surveys are shown in when the app picks it itself (an in-app language setting):
  /// a BCP 47 tag such as `'pt-BR'`. Null (or blank) goes back to the device's languages. Only
  /// surveys you added languages to in the dashboard change; the rest show as written.
  void setLocale(String? tag) {
    final trimmed = tag?.trim();
    _localeOverride = trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  /// The user's languages, most preferred first: the [setLocale] value, else the device's list.
  @visibleForTesting
  List<String> get preferredLanguages => switch (_localeOverride) {
    final tag? => [tag],
    null => deviceLanguages(),
  };

  // ── Presentation ──────────────────────────────────────────────────────────────

  /// The Google font picked in the dashboard, if any.
  String? get _font => switch (_client?.theme?['font']) {
    final String font => font,
    _ => null,
  };

  /// Loads the project's font ahead of time, so surveys open in it.
  void _loadFont() {
    if (_font case final font?) {
      unawaited(
        _fonts.load(font).then((name) {
          if (_font == font) _loadedFont.value = name;
        }),
      );
    } else {
      _loadedFont.value = null;
    }
  }

  /// A survey can show when the app is on screen and has a navigator. Before the first frame the
  /// app is still launching: assume it can, and wait for the navigator when presenting.
  bool _canPresent() {
    final binding = WidgetsBinding.instance;
    final state = binding.lifecycleState;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden || state == AppLifecycleState.detached) {
      return false;
    }
    if (binding.rootElement == null) return true;
    // The element tree can't be walked while it's being built; check again when presenting.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) return true;
    return _findNavigator() != null;
  }

  NavigatorState? _findNavigator() {
    final keyed = _navigatorKey?.currentState;
    if (keyed != null && keyed.mounted) return keyed;
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;
    // Breadth first, so the first navigator found is the app's root one.
    final elements = Queue<Element>()..add(root);
    while (elements.isNotEmpty) {
      final element = elements.removeFirst();
      if (element is StatefulElement && element.state is NavigatorState) return element.state as NavigatorState;
      element.visitChildElements(elements.add);
    }
    return null;
  }

  /// Waits for a frame (at most a few) until the app has a navigator.
  Future<NavigatorState?> _navigatorWhenReady() async {
    for (var frame = 0; frame < 10; frame++) {
      if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.persistentCallbacks) {
        final navigator = _findNavigator();
        if (navigator != null) return navigator;
      }
      SchedulerBinding.instance.scheduleFrame();
      await SchedulerBinding.instance.endOfFrame;
    }
    return null;
  }

  /// One survey on screen at a time: one triggered while another is still showing its thank-you
  /// waits its turn.
  void _enqueue(ActiveSurvey active) {
    if (_showing) {
      _queue.add(active);
    } else {
      unawaited(_show(active));
    }
  }

  Future<void> _show(ActiveSurvey active) async {
    _showing = true;
    try {
      final navigator = await _navigatorWhenReady();
      if (navigator == null) {
        msLog("can't show '${active.survey.name}': the app has no navigator");
        active.close();
        return;
      }
      msLog("presenting '${active.survey.name}'");
      final localized = active.localized;
      final closed = pushSurvey(
        navigator,
        localized.survey,
        labels: localized.labels,
        theme: _client?.theme,
        fontFamily: _fonts.loaded(_font),
        onResult: (result) {
          msLog(
            "'${active.survey.name}' closed "
            '(completed: ${result.completed}, dismissed: ${result.dismissed}, answers: ${result.answers.length})',
          );
          active.close(result);
        },
      );
      active.shown();
      await closed;
    } on Object catch (error) {
      msLog("couldn't show '${active.survey.name}': $error");
    } finally {
      // Normally closed by onResult already; this frees the slot if the app removed the route.
      active.close();
      _showing = false;
      if (_queue.isNotEmpty) unawaited(_show(_queue.removeFirst()));
    }
  }

  /// Stops listening to the app's lifecycle. For tests; an app keeps one instance for its lifetime.
  @visibleForTesting
  void dispose() {
    _lifecycle?.dispose();
    _client?.stop();
  }
}

/// The core client once ready, for the inline widget. Not exported.
MicroSurveysClient? clientOf(MicroSurveys ms) => ms._client;

/// The registered family of the project's font once it has loaded, so an inline survey already on
/// screen can switch to it. Not exported.
ValueListenable<String?> loadedFontOf(MicroSurveys ms) => ms._loadedFont;
