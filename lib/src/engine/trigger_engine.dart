// The evaluator. For each event it advances every active survey's triggers and, when one is
// satisfied, walks the eligibility order from the API contract:
//
//   1. window (startsAt/endsAt)          2. trigger condition (advanced here)
//   3. frequency (warmupCount + fireEvery)
//   4. audience (audienceMatch ⊆ user properties)
//   5. sampling (deterministic, sticky)  6. per-user cap (maxPerUserDays)
//
// Eligible surveys show after `delaySeconds`; the cap is checked again then, and `lastShownAt` is
// recorded before presenting. Same rules as the other SDKs.

import 'dart:async';

import '../runtime/identity.dart';
import '../runtime/persistence.dart';
import '../runtime/storage.dart';
import 'models.dart';
import 'sampling.dart';
import 'trigger_sequencer.dart';
import 'trigger_state.dart';

/// Why the engine did or didn't schedule a survey for an event, as the live debugger shows it.
enum DecisionReason {
  /// The survey targets other platforms.
  platform('platform'),

  /// The event had the trigger's name but not its properties.
  propertyMismatch('property_mismatch'),

  /// A step of a sequence matched; more steps are needed.
  sequenceInProgress('sequence_in_progress'),

  /// Before the survey's start date.
  notStarted('not_started'),

  /// After the survey's end date.
  ended('ended'),

  /// Skipped by warmup or "every Nth time".
  frequency('frequency'),

  /// The user isn't in the audience.
  audience('audience'),

  /// The user isn't in the sample.
  sampledOut('sampled_out'),

  /// Shown too recently.
  cap('cap'),

  /// Scheduled to show.
  eligible('eligible'),

  /// Handed to the screen.
  shown('shown'),

  /// Another survey was already on screen.
  anotherSurveyShowing('another_survey_showing'),

  /// Nothing to show it on (the app is in the background or has no survey layer).
  notPresentable('not_presentable');

  const DecisionReason(this.wire);

  /// The value sent to the live debugger.
  final String wire;
}

/// One decision about one survey.
class Decision {
  /// Creates a decision.
  const Decision({required this.surveyId, required this.triggerId, required this.reason, this.delaySeconds});

  /// The survey.
  final String surveyId;

  /// The trigger, if any.
  final String? triggerId;

  /// What happened.
  final DecisionReason reason;

  /// For [DecisionReason.eligible]: seconds until it shows.
  final num? delaySeconds;

  /// The live debugger's JSON shape.
  Map<String, Object?> toJson() => {
    'surveyId': surveyId,
    'triggerId': triggerId,
    'reason': reason.wire,
    if (delaySeconds != null) 'delaySeconds': delaySeconds,
  };
}

/// Called when a survey should be presented.
typedef PresentCallback = void Function(Survey survey, Trigger trigger, Identity identity);

/// Evaluates events against the active surveys.
class TriggerEngine {
  /// Creates an engine. [platform] is this device's platform ("ios" or "android").
  TriggerEngine({
    required TriggerStateStore store,
    required List<Survey> Function() surveys,
    required Identity Function() identity,
    required PresentCallback onPresent,
    required String platform,
    DateTime Function()? now,
    void Function(Decision decision)? onDecision,
  }) : _store = store,
       _surveys = surveys,
       _identity = identity,
       _onPresent = onPresent,
       _platform = platform,
       _now = now ?? DateTime.now,
       _onDecision = onDecision ?? _ignore;

  static void _ignore(Decision _) {}

  final TriggerStateStore _store;
  final List<Survey> Function() _surveys;
  final Identity Function() _identity;
  final PresentCallback _onPresent;
  final String _platform;
  final DateTime Function() _now;
  final void Function(Decision decision) _onDecision;
  final Set<Timer> _timers = {};

  /// Feeds one event in. [eventTime] is when it happened, for a replayed server event; it drives
  /// sequence progress and the sequence window. The survey window, caps and delay always use now.
  void process(String name, [Map<String, Object?> properties = const {}, DateTime? eventTime]) {
    final identity = _identity();
    final endUserId = identity.endUserId;
    final state = _store.load(endUserId);
    final nowT = unixSeconds(_now());
    final atT = eventTime == null ? nowT : unixSeconds(eventTime);

    for (final survey in _surveys()) {
      final triggers = survey.triggers;
      if (triggers.isEmpty) continue;
      // Only surveys whose trigger names this event are reported; the rest have nothing to say.
      bool names(Trigger t) => t.steps.any((s) => s.event == name);

      final platforms = survey.platforms;
      if (platforms != null && platforms.isNotEmpty && !platforms.contains(_platform)) {
        for (final t in triggers) {
          if (names(t)) {
            _onDecision(Decision(surveyId: survey.id, triggerId: t.id, reason: DecisionReason.platform));
            break;
          }
        }
        continue;
      }

      for (final trigger in triggers) {
        final satisfied = _advance(trigger, state, name, properties, atT);
        void skip(DecisionReason reason) =>
            _onDecision(Decision(surveyId: survey.id, triggerId: trigger.id, reason: reason));
        if (!satisfied) {
          if (names(trigger)) {
            // A step matched but the trigger isn't complete (a sequence), or the name matched with
            // the wrong properties.
            final matchedStep = trigger.steps.any((s) => eventMatchesStep(name, properties, s));
            skip(matchedStep ? DecisionReason.sequenceInProgress : DecisionReason.propertyMismatch);
          }
          continue;
        }

        final occurrence = state.triggers[trigger.id]?.satisfiedCount ?? 0;
        final window = _windowState(survey, nowT);
        if (window != null) {
          skip(window);
          continue;
        }
        if (!passesFrequency(trigger, occurrence)) {
          skip(DecisionReason.frequency);
          continue;
        }
        final audience = survey.audienceMatch;
        if (audience != null && !audienceMatches(audience, identity.userProperties)) {
          skip(DecisionReason.audience);
          continue;
        }
        // Recomputed every time, never stored: the bucket is deterministic, so a user stays in while
        // the percentage only goes up, and raising it after launch lets new users in.
        if (!inSample(endUserId, survey.id, survey.samplePercent ?? 100)) {
          skip(DecisionReason.sampledOut);
          continue;
        }
        if (!_passesCap(survey, state, nowT)) {
          skip(DecisionReason.cap);
          continue;
        }

        final delay = trigger.delaySeconds < 0 ? 0 : trigger.delaySeconds;
        _onDecision(
          Decision(surveyId: survey.id, triggerId: trigger.id, reason: DecisionReason.eligible, delaySeconds: delay),
        );
        _schedule(survey, trigger, identity, delay);
      }
    }

    _store.save(endUserId, state);
  }

  /// Cancels every scheduled presentation.
  void stop() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }

  bool _advance(Trigger trigger, UserTriggerState state, String name, Map<String, Object?> properties, double atT) {
    final record = state.triggers[trigger.id] ?? TriggerRecord();
    final result = advance(trigger, record, name, properties, atT);
    state.triggers[trigger.id] = result.record;
    return result.satisfied;
  }

  DecisionReason? _windowState(Survey survey, double nowT) {
    final start = survey.startsAt == null ? null : DateTime.tryParse(survey.startsAt!);
    if (start != null && nowT < unixSeconds(start)) return DecisionReason.notStarted;
    final end = survey.endsAt == null ? null : DateTime.tryParse(survey.endsAt!);
    if (end != null && nowT > unixSeconds(end)) return DecisionReason.ended;
    return null;
  }

  void _schedule(Survey survey, Trigger trigger, Identity identity, num delaySeconds) {
    late final Timer timer;
    timer = Timer(Duration(milliseconds: (delaySeconds * 1000).round()), () {
      _timers.remove(timer);
      final endUserId = identity.endUserId;
      final state = _store.load(endUserId);
      final nowT = unixSeconds(_now());
      // Another survey may have shown during the delay.
      if (!_passesCap(survey, state, nowT)) {
        _onDecision(Decision(surveyId: survey.id, triggerId: trigger.id, reason: DecisionReason.cap));
        return;
      }
      // Record the show now, so the cap holds before the impression is sent.
      (state.surveys[survey.id] ??= SurveyRecord()).lastShownAt = nowT;
      _store.save(endUserId, state);
      _onPresent(survey, trigger, identity);
    });
    _timers.add(timer);
  }
}

/// [occurrence] is 1-based. Ignore the first `warmupCount`, then pass on every `fireEvery`-th.
bool passesFrequency(Trigger trigger, int occurrence) {
  final fireEvery = trigger.fireEvery < 1 ? 1 : trigger.fireEvery;
  final effective = occurrence - trigger.warmupCount;
  return effective >= 1 && effective % fireEvery == 0;
}

bool _passesCap(Survey survey, UserTriggerState state, double nowT) {
  final days = survey.maxPerUserDays ?? 0;
  final lastShown = state.surveys[survey.id]?.lastShownAt;
  if (days <= 0 || lastShown == null) return true;
  return nowT - lastShown >= days * 86400;
}
