// The core client: owns the config cache, identity, trigger state, API client and engine, and turns
// "present" signals from the engine into one survey on screen at a time. No UI and no Flutter here;
// the public `MicroSurveys` class wires it to the app's lifecycle and storage.

import 'dart:async';

import '../engine/models.dart';
import '../engine/trigger_engine.dart';
import '../ui/survey_language.dart';
import '../version.dart';
import 'api_client.dart';
import 'debug.dart';
import 'event_counter.dart';
import 'identity.dart';
import 'persistence.dart';
import 'storage.dart';
import 'transport.dart';

/// The hosted API.
const String defaultBaseUrl = 'https://console.microsurveys.ai';

/// How long a cached config counts as fresh for the foreground refresh, as on iOS and Android. An
/// unchanged config costs a cheap `304`.
const Duration defaultConfigTtl = Duration(hours: 12);

/// How often counted events are uploaded while event signals are on.
const Duration eventCountsInterval = Duration(minutes: 1);

/// Mailbox follow-up checks after each start or foreground: Amplitude streams within about a
/// minute, so these catch an event from just before the app opened.
const List<Duration> pendingFollowUps = [Duration(seconds: 30), Duration(seconds: 90)];

/// Regular mailbox check while the app is in the foreground.
const Duration pendingInterval = Duration(minutes: 5);

/// Faster check while a sequence waits on a server event as its next step.
const Duration pendingWaitingInterval = Duration(minutes: 1);

/// The faster check stops this long after the waiting sequence started.
const Duration pendingWaitingMax = Duration(hours: 3);

/// One answer, as submitted under `answers[]`.
class SurveyAnswer {
  /// Creates an answer. [value] is the per-type shape from the API contract, e.g. `{'value': 9}`,
  /// `{'choice': 'Price'}` or `{'text': '…'}`.
  const SurveyAnswer({required this.questionId, required this.value});

  /// The question.
  final String questionId;

  /// The answer's JSON shape.
  final JsonMap value;

  /// The wire form.
  JsonMap toJson() => {'questionId': questionId, 'value': value};
}

/// How a survey ended.
class SurveyResult {
  /// Creates a result.
  const SurveyResult({required this.answers, required this.completed, required this.dismissed});

  /// The answers given, possibly partial.
  final List<SurveyAnswer> answers;

  /// The last question was submitted.
  final bool completed;

  /// Closed before completing.
  final bool dismissed;
}

/// A survey the app should show. Call [shown] once it's on screen (this sends the impression) and
/// [close] once when it goes away. Both are safe to call more than once.
class ActiveSurvey {
  ActiveSurvey._(this._presentation, this._client);

  final _Presentation _presentation;
  final MicroSurveysClient _client;

  /// The survey, as configured.
  Survey get survey => _presentation.survey;

  /// The survey in the language picked for this user, with the card's words to match. Show this
  /// one: its language is what the impression and response report.
  LocalizedSurvey get localized => _presentation.localized;

  /// The trigger that fired; null for an inline survey.
  Trigger? get trigger => _presentation.trigger;

  /// The survey is on screen: queues its impression.
  void shown() => _client._markShown(_presentation);

  /// The survey went away. A dismissal re-sends the impression with `dismissed: true`; answers are
  /// sent as a response. Without a result (it never got to show) nothing more is sent.
  void close([SurveyResult? result]) => _client._close(_presentation, result);
}

class _Presentation {
  _Presentation(this.survey, this.trigger, this.identity, this.presentedAt, this.localized) : impressionId = uuid();

  final Survey survey;
  final LocalizedSurvey localized;
  final Trigger? trigger;
  final Identity identity;
  final String impressionId;
  DateTime presentedAt;
  JsonMap? impression;
  bool closed = false;
}

/// The core client.
class MicroSurveysClient {
  /// Creates a client. [storage] must already hold its data. [platform] is "ios" or "android".
  /// [canPresent] says whether a survey could go on screen right now; when it returns false a
  /// triggered survey is reported as `not_presentable` instead of being handed to the listeners.
  /// [locale] is the `locale` sent with results; [preferredLanguages] the user's languages, most
  /// preferred first, that pick a survey's language (default: just [locale]); [appLanguage] the
  /// language the app itself runs in, when known.
  MicroSurveysClient({
    required String apiKey,
    required this.platform,
    required KeyValueStorage storage,
    String baseUrl = defaultBaseUrl,
    Transport? transport,
    this.osVersion,
    this.appVersion,
    String? Function()? locale,
    List<String> Function()? preferredLanguages,
    String? Function()? appLanguage,
    this.refreshOnForeground = true,
    this.configTtl = defaultConfigTtl,
    bool Function()? canPresent,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _canPresent = canPresent,
       _locale = locale ?? _noLocale,
       _preferredLanguages = preferredLanguages,
       _appLanguage = appLanguage ?? _noLocale,
       _configStore = ConfigStore(storage),
       _identityStore = IdentityStore(storage),
       _stateStore = TriggerStateStore(storage) {
    _api = ApiClient(apiKey: apiKey, baseUrl: baseUrl, storage: storage, transport: transport ?? defaultTransport());
    _engine = TriggerEngine(
      store: _stateStore,
      surveys: () => _configStore.surveys,
      identity: _identityStore.snapshot,
      onPresent: _handlePresent,
      platform: platform,
      now: _now,
      onDecision: _handleDecision,
    );
  }

  static String? _noLocale() => null;

  /// This device's platform for targeting and results.
  final String platform;

  /// The OS version, sent with results.
  final String? osVersion;

  /// The app's own version, sent with results.
  final String? appVersion;

  /// Refresh a stale config when the app comes back to the foreground.
  final bool refreshOnForeground;

  /// How long a cached config counts as fresh.
  final Duration configTtl;

  final DateTime Function() _now;
  final bool Function()? _canPresent;
  final String? Function() _locale;
  final List<String> Function()? _preferredLanguages;
  final String? Function() _appLanguage;
  final ConfigStore _configStore;
  final IdentityStore _identityStore;
  final TriggerStateStore _stateStore;
  late final ApiClient _api;
  late final TriggerEngine _engine;
  final EventCounter _eventCounter = EventCounter();

  Timer? _eventCountsTimer;
  final List<Timer> _pendingTimers = [];
  bool _pendingInFlight = false;
  List<Decision>? _collecting;

  final List<void Function(ActiveSurvey survey)> _presentListeners = [];
  final List<void Function()> _configListeners = [];
  _Presentation? _active;
  bool _started = false;

  /// The API client (for tests and the host glue).
  ApiClient get api => _api;

  /// Whether [start] has run without a [stop] since.
  bool get isStarted => _started;

  // ── Lifecycle ─────────────────────────────────────────────────────────────────

  /// Sends queued ingest, refreshes config, then starts the mailbox checks and the event-count
  /// upload timer. Safe to call more than once.
  void start() {
    if (_started) return;
    _started = true;
    _api.resumeRetry();
    unawaited(_api.flush());
    unawaited(
      refreshConfig().then((_) {
        if (_started) _startPendingChecks();
      }),
    );
    _eventCountsTimer = Timer.periodic(eventCountsInterval, (_) => flushEventCounts());
  }

  /// Stops timers and scheduled surveys. Queued ingest stays for the next start.
  void stop() {
    _engine.stop();
    flushEventCounts();
    _eventCountsTimer?.cancel();
    _eventCountsTimer = null;
    _stopPendingChecks();
    _api.cancelRetry();
    _started = false;
  }

  /// The app came to the foreground: send queued ingest, refresh a stale config (if enabled), and
  /// check the mailbox.
  void onForeground() {
    if (!_started) return;
    unawaited(_api.flush());
    if (refreshOnForeground) refreshConfigIfStale();
    _startPendingChecks();
  }

  /// The app went to the background, where it may be suspended: upload counts, stop mailbox checks.
  void onBackground() {
    if (!_started) return;
    flushEventCounts();
    _stopPendingChecks();
  }

  /// Fetches the config (sending the cached ETag); keeps the cache on failure.
  Future<void> refreshConfig() async {
    try {
      final result = await _api.fetchConfig(_configStore.etag);
      if (result is ConfigFetched) {
        _configStore.save(result.rawText, result.etag, _now());
        for (final listener in List.of(_configListeners)) {
          listener();
        }
      }
    } on Object {
      // Offline or server trouble: the cached config keeps working.
    }
  }

  /// Refreshes only when the cache is missing or older than [configTtl].
  void refreshConfigIfStale() {
    final storedAt = _configStore.storedAtMs;
    if (storedAt != null && _now().millisecondsSinceEpoch - storedAt < configTtl.inMilliseconds) return;
    unawaited(refreshConfig());
  }

  // ── Identity and events ───────────────────────────────────────────────────────

  /// Sets the signed-in user and merges [properties] into the user properties.
  void setUser(String? userId, [Map<String, Object?>? properties]) => _identityStore.setUser(userId, properties);

  /// Merges identity forwarded by an analytics SDK. Its ids take precedence over [setUser].
  void updateAnalyticsIdentity(AnalyticsIdentity update) => _identityStore.updateFromAnalytics(update);

  /// The current identity.
  Identity get identity => _identityStore.snapshot();

  /// Records an event: counted for event signals (when on), then evaluated against the triggers.
  void track(String name, [Map<String, Object?> properties = const {}]) {
    if (_configStore.eventSignals) {
      _eventCounter.record(name, properties, _now());
      if (_eventCounter.size >= eventCounterMaxNames) flushEventCounts();
    }
    _processEvent(name, properties);
  }

  void _processEvent(String name, Map<String, Object?> properties, [DateTime? occurredAt]) {
    if (!_isDebugDevice()) {
      _engine.process(name, properties, occurredAt);
      return;
    }
    final decisions = _collecting = [];
    try {
      _engine.process(name, properties, occurredAt);
    } finally {
      _collecting = null;
      _sendDebug(name, debugProperties(properties), decisions, occurredAt);
    }
  }

  // ── Server events mailbox ─────────────────────────────────────────────────────

  /// Checks now, then 30 s and 90 s later, every 5 minutes, and every minute while a sequence waits
  /// on a server event. Restarts the schedule; does nothing unless the config has `pendingEvents`.
  void _startPendingChecks() {
    _stopPendingChecks();
    if (!_configStore.pendingEvents) return;
    unawaited(_checkPending());
    for (final delay in pendingFollowUps) {
      _pendingTimers.add(Timer(delay, () => unawaited(_checkPending())));
    }
    _pendingTimers
      ..add(Timer.periodic(pendingInterval, (_) => unawaited(_checkPending())))
      ..add(
        Timer.periodic(pendingWaitingInterval, (_) {
          if (_isWaitingOnServerEvent()) unawaited(_checkPending());
        }),
      );
  }

  void _stopPendingChecks() {
    for (final timer in _pendingTimers) {
      timer.cancel();
    }
    _pendingTimers.clear();
  }

  /// Fetches and replays this user's waiting server events, one request at a time; a full page is
  /// followed by one more call. Failures are silent: the next check retries.
  Future<void> _checkPending() async {
    if (_pendingInFlight || !_configStore.pendingEvents) return;
    final identity = _identityStore.snapshot();
    final userId = identity.amplitudeUserId ?? identity.hostUserId;
    final deviceId = identity.amplitudeDeviceId;
    if (userId == null && deviceId == null) return;
    _pendingInFlight = true;
    try {
      for (var call = 0; call < 2; call++) {
        final events = await _api.fetchPending(userId: userId, deviceId: deviceId);
        _replayPending(events);
        if (events.length < pendingPageSize) break;
      }
    } on Object {
      // Offline or server trouble: the next scheduled check retries.
    } finally {
      _pendingInFlight = false;
    }
  }

  /// Replays server events like [track], oldest first, at the time each happened. Not counted in
  /// event signals: the app didn't send them.
  void _replayPending(List<PendingEvent> events) {
    final sorted = [...events]..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    for (final e in sorted) {
      _processEvent(e.name, e.properties, e.occurredAt);
    }
  }

  bool _isWaitingOnServerEvent() {
    final serverEvents = _configStore.serverEvents;
    if (serverEvents.isEmpty) return false;
    final state = _stateStore.load(_identityStore.snapshot().endUserId);
    final nowT = unixSeconds(_now());
    for (final survey in _configStore.surveys) {
      for (final trigger in survey.triggers) {
        if (trigger.type != TriggerType.sequence) continue;
        final record = state.triggers[trigger.id];
        final startedAt = record?.startedAt;
        if (record == null || record.stepIndex <= 0 || startedAt == null) continue;
        if (nowT - startedAt > pendingWaitingMax.inSeconds) continue;
        final steps = [...trigger.steps]..sort((a, b) => a.order.compareTo(b.order));
        if (steps.isEmpty) continue;
        final next = steps[record.stepIndex < steps.length - 1 ? record.stepIndex : steps.length - 1];
        if (serverEvents.contains(next.event)) return true;
      }
    }
    return false;
  }

  // ── Live debugger ─────────────────────────────────────────────────────────────

  bool _isDebugDevice() {
    final users = _configStore.debugUsers;
    final projectId = _configStore.projectId;
    if (users.isEmpty || projectId == null) return false;
    return users.contains(debugKey(projectId, _identityStore.snapshot().endUserId));
  }

  void _handleDecision(Decision decision) {
    final collecting = _collecting;
    if (collecting != null) {
      collecting.add(decision);
    } else if (_isDebugDevice()) {
      // Made outside an event (a delayed survey's cap check, or presentation): report on its own.
      _sendDebug(null, const {}, [decision]);
    }
  }

  void _sendDebug(String? event, Map<String, Object?> properties, List<Decision> decisions, [DateTime? at]) {
    _api.recordDebug(
      {
        'at': isoString(at ?? _now()),
        'event': event,
        'properties': properties,
        'decisions': [for (final d in decisions) d.toJson()],
      },
      _identityStore.snapshot().endUserId,
      _sdkContext(),
    );
  }

  /// Uploads the events counted since the last upload (nothing when there are none).
  void flushEventCounts() {
    if (_eventCounter.size == 0) return;
    _api.recordEventCounts(_eventCounter.drain(), _sdkContext());
  }

  // ── Config accessors ──────────────────────────────────────────────────────────

  /// The project theme's raw keys.
  JsonMap? get theme => _configStore.theme;

  /// A cached survey by id.
  Survey? survey(String surveyId) {
    for (final s in _configStore.surveys) {
      if (s.id == surveyId) return s;
    }
    return null;
  }

  /// Calls [listener] after each config refresh. Returns a function that removes it.
  void Function() onConfigChange(void Function() listener) {
    _configListeners.add(listener);
    return () => _configListeners.remove(listener);
  }

  // ── Presentation ──────────────────────────────────────────────────────────────

  /// The user's languages, most preferred first.
  List<String> get preferredLanguages => _preferredLanguages?.call() ?? [?_locale()];

  /// Calls [listener] with each auto-triggered survey. If one is already active, the listener gets
  /// it at once. Returns a function that removes it.
  void Function() onPresent(void Function(ActiveSurvey survey) listener) {
    _presentListeners.add(listener);
    final active = _active;
    if (active != null && !active.closed) listener(ActiveSurvey._(active, this));
    return () => _presentListeners.remove(listener);
  }

  void _handlePresent(Survey survey, Trigger trigger, Identity identity) {
    final active = _active;
    if (active != null && !active.closed) {
      _handleDecision(
        Decision(surveyId: survey.id, triggerId: trigger.id, reason: DecisionReason.anotherSurveyShowing),
      );
      return;
    }
    if (_presentListeners.isEmpty || _canPresent?.call() == false) {
      // Nothing can show it: no survey layer, the app is in the background, or there's no screen.
      _handleDecision(Decision(surveyId: survey.id, triggerId: trigger.id, reason: DecisionReason.notPresentable));
      return;
    }
    _handleDecision(Decision(surveyId: survey.id, triggerId: trigger.id, reason: DecisionReason.shown));
    // The language is picked once for this showing, so what's shown and what's reported agree.
    final presentation = _active = _Presentation(
      survey,
      trigger,
      identity,
      _now(),
      survey.localized(preferredLanguages),
    );
    for (final listener in List.of(_presentListeners)) {
      listener(ActiveSurvey._(presentation, this));
    }
  }

  /// An inline survey: no trigger, no gate, and not "the" active survey. Call `shown` when it
  /// appears and `close` with its outcome.
  ActiveSurvey presentInline(Survey survey) => ActiveSurvey._(
    _Presentation(survey, null, _identityStore.snapshot(), _now(), survey.localized(preferredLanguages)),
    this,
  );

  void _markShown(_Presentation p) {
    if (p.impression != null || p.closed) return;
    final impression = p.impression = _impression(p, shownAt: _now(), dismissed: false);
    _api.recordImpression(impression);
  }

  void _close(_Presentation p, SurveyResult? result) {
    if (p.closed) return;
    p.closed = true;
    if (identical(_active, p)) _active = null;
    if (result != null) _recordOutcome(p, result);
  }

  JsonMap _impression(_Presentation p, {required DateTime shownAt, required bool dismissed}) => {
    'clientId': p.impressionId,
    'surveyId': p.survey.id,
    'triggerId': ?p.trigger?.id,
    'endUserId': p.identity.endUserId,
    'shownAt': isoString(shownAt),
    'dismissed': dismissed,
    'context': {..._deviceContext(), 'surveyLanguage': ?p.localized.language},
  };

  void _recordOutcome(_Presentation p, SurveyResult result) {
    var impression = p.impression;
    if (impression == null) {
      // Never reported shown: send the impression now, with the final `dismissed`.
      impression = _impression(p, shownAt: p.presentedAt, dismissed: result.dismissed);
      _api.recordImpression(impression);
    } else if (result.dismissed) {
      // Already sent as shown: the same impression again, now dismissed. The server updates it.
      _api.recordImpression({...impression, 'dismissed': true});
    }
    // A dismissal with no answers is an impression only, not a response.
    if (result.completed || result.answers.isNotEmpty) {
      _api.recordResponse({
        'clientId': uuid(),
        'surveyId': p.survey.id,
        'endUserId': impression['endUserId'],
        'completed': result.completed,
        'submittedAt': isoString(_now()),
        'userProps': p.identity.userProperties,
        'impressionId': p.impressionId,
        'triggerId': ?p.trigger?.id,
        'context': impression['context'],
        'answers': [for (final a in result.answers) a.toJson()],
      });
    }
  }

  /// Where this showing happened. The language is read each time: it can change while the app runs.
  JsonMap _deviceContext() => {
    'platform': platform,
    'appVersion': ?appVersion,
    'osVersion': ?osVersion,
    'locale': ?_locale(),
    'appLanguage': ?_appLanguage(),
  };

  /// The device context plus which SDK sent it, for event signals and the live debugger.
  JsonMap _sdkContext() => {..._deviceContext(), 'sdk': 'flutter', 'sdkVersion': sdkVersion};
}
