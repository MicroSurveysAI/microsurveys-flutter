// The pure state machine that advances a trigger's SINGLE or SEQUENCE progress on one event. No
// clock, storage or timers, so the ordering and window rules are unit-testable. Same rules as the
// other SDKs' sequencers.

import 'models.dart';
import 'sampling.dart';
import 'trigger_state.dart';

/// The outcome of one event for one trigger.
class AdvanceResult {
  /// Creates a result.
  const AdvanceResult(this.record, {required this.satisfied});

  /// The updated progress.
  final TriggerRecord record;

  /// The trigger's full condition was met by this event.
  final bool satisfied;
}

/// True when the sequence window has passed since the first step matched.
bool windowExpired(num? window, double? startedAt, double nowT) {
  if (window == null || window <= 0 || startedAt == null) return false;
  return nowT - startedAt > window;
}

/// Advances [record] for one event at [nowT] (unix seconds: now for a live event, its
/// `occurredAt` for a replayed server event). Returns a new record; the input isn't changed.
AdvanceResult advance(
  Trigger trigger,
  TriggerRecord record,
  String eventName,
  Map<String, Object?> properties,
  double nowT,
) {
  final next = record.copy();
  final steps = [...trigger.steps]..sort((a, b) => a.order.compareTo(b.order));
  if (steps.isEmpty) return AdvanceResult(next, satisfied: false);

  bool matchesStep(int index) => eventMatchesStep(eventName, properties, steps[index]);

  var satisfied = false;
  if (trigger.type == TriggerType.single) {
    satisfied = matchesStep(0);
  } else {
    final expected = next.stepIndex < steps.length - 1 ? next.stepIndex : steps.length - 1;

    // A later step can't have happened before the sequence started (a replayed server event older
    // than the first step): ignore it for this sequence, without resetting.
    final startedAt = next.startedAt;
    if (expected != 0 && startedAt != null && nowT < startedAt) {
      return AdvanceResult(next, satisfied: false);
    }

    if (matchesStep(expected)) {
      if (expected == 0) {
        next.startedAt = nowT;
        next.stepIndex = 1;
      } else if (windowExpired(trigger.sequenceWindowSeconds, next.startedAt, nowT)) {
        // The window lapsed: restart, checking whether this event is a new first step.
        if (matchesStep(0)) {
          next.startedAt = nowT;
          next.stepIndex = 1;
        } else {
          next.stepIndex = 0;
          next.startedAt = null;
        }
      } else {
        next.stepIndex = expected + 1;
      }

      if (next.stepIndex >= steps.length) {
        satisfied = true;
        next.stepIndex = 0;
        next.startedAt = null;
      }
    } else if (expected != 0 && matchesStep(0)) {
      // An out-of-order event that is the first step: restart the sequence.
      next.startedAt = nowT;
      next.stepIndex = 1;
      if (steps.length == 1) {
        satisfied = true;
        next.stepIndex = 0;
        next.startedAt = null;
      }
    }
  }

  if (satisfied) next.satisfiedCount += 1;
  return AdvanceResult(next, satisfied: satisfied);
}
