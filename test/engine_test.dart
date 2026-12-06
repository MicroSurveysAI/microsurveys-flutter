// The engine's shared cross-platform rules. The FNV vectors and sequencing cases mirror the iOS,
// Android and React Native tests: the same inputs must give the same answers in every SDK.

import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/src/engine/models.dart';
import 'package:microsurveysai/src/engine/sampling.dart';
import 'package:microsurveysai/src/engine/trigger_engine.dart';
import 'package:microsurveysai/src/engine/trigger_sequencer.dart';
import 'package:microsurveysai/src/engine/trigger_state.dart';
import 'package:microsurveysai/src/runtime/identity.dart';
import 'package:microsurveysai/src/runtime/persistence.dart';
import 'package:microsurveysai/src/runtime/storage.dart';

import 'support/fakes.dart';

Trigger sequenceTrigger(num? window) => Trigger(
  id: 't',
  type: TriggerType.sequence,
  sequenceWindowSeconds: window,
  steps: const [
    TriggerStep(order: 0, event: 'page_view', match: {'screen': 'Wallet'}),
    TriggerStep(order: 1, event: 'wallet_tap'),
  ],
);

const Trigger singleTrigger = Trigger(
  id: 's',
  type: TriggerType.single,
  steps: [
    TriggerStep(order: 0, event: 'booking_completed', match: {'plan': 'pro'}),
  ],
);

Trigger withFrequency(int warmupCount, int fireEvery) => Trigger(
  id: 's',
  type: TriggerType.single,
  steps: singleTrigger.steps,
  warmupCount: warmupCount,
  fireEvery: fireEvery,
);

void main() {
  group('FNV-1a sampling', () {
    test('matches the 32-bit reference vectors shared with every SDK', () {
      expect(fnv1a32(''), 0x811c9dc5);
      expect(fnv1a32('a'), 0xe40c292c);
      expect(fnv1a32('foobar'), 0xbf9cf968);
    });

    test('hashes UTF-8 bytes, so non-ASCII ids bucket exactly like the other SDKs', () {
      // Computed with the React Native SDK's implementation; iOS and Android match it.
      const vectors = {
        'user-123:svy_1': 2199136985,
        'josé@juniper.example:svy_1': 3736228506,
        '🌱 user:svy_1': 2184738424,
        '日本語:svy_2': 1719457236,
        'anon_0f8e:clx9': 1273130305,
      };
      vectors.forEach((input, hash) => expect(fnv1a32(input), hash, reason: input));
    });

    test('stays a 32-bit unsigned value for long input', () {
      final h = fnv1a32('x' * 10000);
      expect(h >= 0 && h <= 0xFFFFFFFF, isTrue);
    });

    test('is sticky for the same user and survey', () {
      expect(inSample('user-123', 'svy_1', 50), inSample('user-123', 'svy_1', 50));
    });

    test('honors the 0 and 100 boundaries', () {
      expect(inSample('x', 'y', 100), isTrue);
      expect(inSample('x', 'y', 0), isFalse);
    });

    test('equals the documented bucket formula', () {
      final bucket = fnv1a32('user-123:svy_1') % 100;
      expect(inSample('user-123', 'svy_1', bucket + 1), isTrue);
      expect(inSample('user-123', 'svy_1', bucket), isFalse);
    });
  });

  group('match evaluation', () {
    test('compares as strings, so 42 and 42.0 are equal', () {
      expect(matchString(42), '42');
      expect(matchString(42.0), '42');
      expect(matchString(42.5), '42.5');
      expect(matchString('Wallet'), 'Wallet');
      expect(matchString(true), 'true');
      expect(matchString(null), isNull);
      expect(matchString(const <String, Object?>{}), isNull);
    });

    test('matches an event by name and match properties; extra properties are ignored', () {
      const step = TriggerStep(order: 0, event: 'page_view', match: {'screen': 'Wallet'});
      expect(eventMatchesStep('page_view', {'screen': 'Wallet', 'extra': 1}, step), isTrue);
      expect(eventMatchesStep('page_view', {'screen': 'Home'}, step), isFalse);
      expect(eventMatchesStep('other_event', {'screen': 'Wallet'}, step), isFalse);
    });

    test('matches by name alone when match is empty', () {
      expect(eventMatchesStep('wallet_tap', {}, const TriggerStep(order: 0, event: 'wallet_tap')), isTrue);
    });

    test('audience is a subset check', () {
      const audience = {'plan': 'pro'};
      expect(audienceMatches(audience, {'plan': 'pro', 'x': 1}), isTrue);
      expect(audienceMatches(audience, {'plan': 'free'}), isFalse);
      expect(audienceMatches(audience, {}), isFalse);
    });
  });

  group('trigger sequencing', () {
    test('SINGLE is satisfied by a matching event only', () {
      expect(advance(singleTrigger, TriggerRecord(), 'booking_completed', {'plan': 'pro'}, 0).satisfied, isTrue);
      expect(advance(singleTrigger, TriggerRecord(), 'booking_completed', {'plan': 'free'}, 0).satisfied, isFalse);
    });

    test('SEQUENCE completes in order within the window', () {
      final t = sequenceTrigger(60);
      final s0 = advance(t, TriggerRecord(), 'page_view', {'screen': 'Wallet'}, 0);
      expect(s0.satisfied, isFalse);
      expect(s0.record.stepIndex, 1);
      final s1 = advance(t, s0.record, 'wallet_tap', {}, 10);
      expect(s1.satisfied, isTrue);
      expect(s1.record.stepIndex, 0);
      expect(s1.record.satisfiedCount, 1);
    });

    test('SEQUENCE resets when the second step comes after the window', () {
      final t = sequenceTrigger(60);
      final rec = advance(t, TriggerRecord(), 'page_view', {'screen': 'Wallet'}, 0).record;
      final late = advance(t, rec, 'wallet_tap', {}, 100);
      expect(late.satisfied, isFalse);
      expect(late.record.stepIndex, 0);
    });

    test('SEQUENCE ignores out-of-order events', () {
      final r = advance(sequenceTrigger(null), TriggerRecord(), 'wallet_tap', {}, 0);
      expect(r.satisfied, isFalse);
      expect(r.record.stepIndex, 0);
    });

    test('SEQUENCE restarts the window on a repeated first step', () {
      final t = sequenceTrigger(60);
      final rec = advance(t, TriggerRecord(), 'page_view', {'screen': 'Wallet'}, 0).record;
      final restart = advance(t, rec, 'page_view', {'screen': 'Wallet'}, 50);
      expect(restart.satisfied, isFalse);
      expect(restart.record.stepIndex, 1);
      expect(restart.record.startedAt, 50);
    });

    test('never changes the record passed in', () {
      final rec = TriggerRecord();
      advance(sequenceTrigger(60), rec, 'page_view', {'screen': 'Wallet'}, 0);
      expect(rec.stepIndex, 0);
      expect(rec.startedAt, isNull);
    });

    test('windowExpired only trips for a positive window past its deadline', () {
      expect(windowExpired(60, 0, 100), isTrue);
      expect(windowExpired(60, 0, 30), isFalse);
      expect(windowExpired(null, 0, 1e9), isFalse);
      expect(windowExpired(60, null, 1e9), isFalse);
    });
  });

  group('frequency (warmup + fireEvery)', () {
    test('ignores the first warmupCount occurrences', () {
      final t = withFrequency(2, 1);
      expect([1, 2, 3].map((o) => passesFrequency(t, o)), [false, false, true]);
    });

    test('fires every Nth occurrence after the warmup', () {
      final t = withFrequency(1, 2);
      expect([1, 2, 3, 4, 5].map((o) => passesFrequency(t, o)), [false, false, true, false, true]);
    });
  });

  group('config parsing', () {
    test('normalizes a CES question with its config and defaults', () {
      final cfg = parseConfig(
        jsonEncode({
          'projectId': 'prj_1',
          'theme': {'accent': '#4F46E5', 'cornerRadius': 14, 'position': 'bottom'},
          'surveys': [
            {
              'id': 'svy_1',
              'name': 'Juniper checkout effort',
              'questions': [
                {
                  'id': 'qst_1',
                  'order': 0,
                  'type': 'CES',
                  'prompt': 'How easy was checkout?',
                  'required': true,
                  'config': {'min': 1, 'max': 7, 'minLabel': 'Very difficult', 'maxLabel': 'Very easy'},
                },
              ],
            },
          ],
        }),
      )!;
      expect(cfg.theme!['accent'], '#4F46E5');
      final q = cfg.surveys.single.questions.single;
      expect(q.type, QuestionType.ces);
      expect(q.required, isTrue);
      final scale = q.config as ScaleConfig;
      expect([scale.min, scale.max, scale.minLabel, scale.maxLabel], [1, 7, 'Very difficult', 'Very easy']);
    });

    test('defaults NPS to 0–10 and CES to 1–7', () {
      final s = parseSurvey({
        'id': 's',
        'name': 'S',
        'questions': [
          {'id': 'a', 'type': 'NPS', 'prompt': '?'},
          {'id': 'b', 'type': 'CES', 'prompt': '?'},
        ],
      });
      final nps = s.questions[0].config as ScaleConfig, ces = s.questions[1].config as ScaleConfig;
      expect([nps.min, nps.max, ces.min, ces.max], [0, 10, 1, 7]);
    });

    test('returns null for an unusable payload', () {
      expect(parseConfig('not json'), isNull);
      expect(parseConfig(jsonEncode({'surveys': []})), isNull);
    });

    test('reads the server events and debugger fields, and treats missing ones as off', () {
      final on = parseConfig(
        jsonEncode({
          'projectId': 'p1',
          'surveys': [],
          'pendingEvents': true,
          'serverEvents': ['journey_completed', 3],
          'eventSignals': true,
          'debugUsers': ['ab', 1],
        }),
      )!;
      expect(
        [on.pendingEvents, on.serverEvents, on.eventSignals, on.debugUsers],
        [
          true,
          ['journey_completed'],
          true,
          ['ab'],
        ],
      );
      final off = parseConfig(jsonEncode({'projectId': 'p1', 'surveys': []}))!;
      expect(
        [off.pendingEvents, off.serverEvents, off.eventSignals, off.debugUsers],
        [false, <String>[], false, <String>[]],
      );
    });
  });

  group('config bounds', () {
    List<Question> parseQuestions(List<Map<String, Object?>> questions) =>
        parseSurvey({'id': 's', 'name': 'S', 'questions': questions}).questions;

    test('leaves real configs as authored', () {
      final qs = parseQuestions([
        {
          'id': 'q1',
          'type': 'NPS',
          'prompt': '?',
          'config': {'min': 0, 'max': 10},
        },
        {
          'id': 'q2',
          'type': 'CSAT_STAR',
          'prompt': '?',
          'config': {'count': 5},
        },
        {
          'id': 'q3',
          'type': 'SINGLE_CHOICE',
          'prompt': '?',
          'config': {
            'options': [
              {'value': 'Yes', 'label': 'Yes'},
            ],
          },
        },
      ]);
      expect((qs[0].config as ScaleConfig).max, 10);
      expect((qs[1].config as StarsConfig).count, 5);
      expect((qs[2].config as SingleChoiceConfig).options.single.label, 'Yes');
    });

    test('bounds absurd values so a survey can\'t freeze the app', () {
      final options = [
        for (var i = 0; i < 5000; i++) {'value': '$i', 'label': '$i'},
      ];
      final qs = parseQuestions([
        {
          'id': 'q1',
          'type': 'NPS',
          'prompt': '?',
          'config': {'min': 0, 'max': 1e9},
        },
        {
          'id': 'q2',
          'type': 'CSAT_STAR',
          'prompt': '?',
          'config': {'count': 1e9},
        },
        {
          'id': 'q3',
          'type': 'SINGLE_CHOICE',
          'prompt': '?',
          'config': {'options': options},
        },
      ]);
      final scale = qs[0].config as ScaleConfig;
      expect([scale.min, scale.max], [0, 100]);
      expect((qs[1].config as StarsConfig).count, 100);
      expect((qs[2].config as SingleChoiceConfig).options, hasLength(100));
    });

    test('a choice without a label shows its value', () {
      final q = parseQuestions([
        {
          'id': 'q',
          'type': 'SINGLE_CHOICE',
          'prompt': '?',
          'config': {
            'options': [
              {'value': 7},
            ],
          },
        },
      ]).single;
      final option = (q.config as SingleChoiceConfig).options.single;
      expect([option.value, option.label], ['7', '7']);
    });
  });

  test('a survey this SDK version can\'t show is skipped, not the whole config', () {
    final cfg = parseConfig(
      jsonEncode({
        'projectId': 'p',
        'surveys': [
          {
            'id': 'new',
            'name': 'New',
            'questions': [
              {'id': 'q', 'type': 'MATRIX', 'prompt': '?'},
            ],
          },
          {
            'id': 'seq',
            'name': 'Seq',
            'questions': [],
            'triggers': [
              {'id': 't', 'type': 'FUNNEL', 'steps': []},
            ],
          },
          {
            'id': 'ok',
            'name': 'Ok',
            'questions': [
              {'id': 'q', 'type': 'THUMBS', 'prompt': '?'},
            ],
            'triggers': [
              {'id': 't2', 'steps': []},
            ],
          },
        ],
      }),
    )!;
    expect(cfg.surveys.map((s) => s.id), ['ok']);
    expect(cfg.surveys.single.triggers.single.type, TriggerType.single);
  });

  group('engine', () {
    final start = DateTime.utc(2026, 12, 2);
    const ping = TriggerStep(order: 0, event: 'ping');

    Survey survey({List<String> platforms = const [], num samplePercent = 100}) => Survey(
      id: 'svy_1',
      name: 'Test',
      questions: const [],
      samplePercent: samplePercent,
      maxPerUserDays: 0,
      platforms: platforms,
      triggers: const [
        Trigger(id: 't', type: TriggerType.single, steps: [ping]),
      ],
    );

    int run(
      String platform,
      Survey Function() surveyOf, {
      TriggerStateStore? store,
      String user = 'u1',
      int events = 1,
    }) {
      var shown = 0;
      fakeAsync((async) {
        final engine = TriggerEngine(
          store: store ?? TriggerStateStore(MemoryStorage()),
          surveys: () => [surveyOf()],
          identity: () => Identity(anonymousId: user),
          onPresent: (_, _, _) => shown++,
          platform: platform,
          now: () => start.add(async.elapsed),
        );
        for (var i = 0; i < events; i++) {
          engine.process('ping');
          async.elapse(const Duration(seconds: 1));
        }
      });
      return shown;
    }

    test('presents when the survey targets every platform', () => expect(run('android', survey), 1));
    test(
      'presents when this platform is in the list',
      () => expect(run('android', () => survey(platforms: ['android', 'ios'])), 1),
    );
    test('skips when this platform is excluded', () => expect(run('android', () => survey(platforms: ['ios'])), 0));

    test('lets a sampled-out user in once the sample % is raised', () {
      final store = TriggerStateStore(MemoryStorage());
      final bucket = fnv1a32('sample-raise:svy_1') % 100;
      expect(
        run(
          'ios',
          () => survey(samplePercent: bucket),
          store: store,
          user: 'sample-raise',
        ),
        0,
      );
      expect(
        run(
          'ios',
          () => survey(samplePercent: bucket + 1),
          store: store,
          user: 'sample-raise',
        ),
        1,
      );
    });

    test('ignores a sampling decision saved by an older SDK version', () {
      final kv = MemoryStorage()
        ..setItem(
          'com.microsurveys.triggerstate.sample-saved',
          jsonEncode({
            'triggers': {},
            'surveys': {
              'svy_1': {'sampleDecision': false},
            },
          }),
        );
      expect(run('ios', survey, store: TriggerStateStore(kv), user: 'sample-saved'), 1);
    });

    test('waits delaySeconds, and the cap holds across shows', () {
      final shown = <DateTime>[];
      fakeAsync((async) {
        final capped = Survey(
          id: 'svy_1',
          name: 'Capped',
          questions: const [],
          maxPerUserDays: 1,
          triggers: const [
            Trigger(id: 't', type: TriggerType.single, delaySeconds: 5, steps: [ping]),
          ],
        );
        final engine = TriggerEngine(
          store: TriggerStateStore(MemoryStorage()),
          surveys: () => [capped],
          identity: () => const Identity(anonymousId: 'u1'),
          onPresent: (_, _, _) => shown.add(start.add(async.elapsed)),
          platform: 'ios',
          now: () => start.add(async.elapsed),
        );
        engine.process('ping');
        async.elapse(const Duration(seconds: 4));
        expect(shown, isEmpty);
        async.elapse(const Duration(seconds: 1));
        expect(shown, [start.add(const Duration(seconds: 5))]);
        engine.process('ping');
        async.elapse(const Duration(hours: 1));
        expect(shown, hasLength(1));
        async.elapse(const Duration(days: 1));
        engine.process('ping');
        async.elapse(const Duration(seconds: 5));
        expect(shown, hasLength(2));
      });
    });

    test('respects the survey window', () {
      final decisions = <String>[];
      final engine = TriggerEngine(
        store: TriggerStateStore(MemoryStorage()),
        surveys: () => [
          const Survey(
            id: 'a',
            name: 'Later',
            questions: [],
            startsAt: '2027-01-01T00:00:00Z',
            triggers: [
              Trigger(id: 't1', type: TriggerType.single, steps: [ping]),
            ],
          ),
          const Survey(
            id: 'b',
            name: 'Over',
            questions: [],
            endsAt: '2026-01-01T00:00:00Z',
            triggers: [
              Trigger(id: 't2', type: TriggerType.single, steps: [ping]),
            ],
          ),
        ],
        identity: () => const Identity(anonymousId: 'u1'),
        onPresent: (_, _, _) {},
        platform: 'ios',
        now: () => start,
        onDecision: (d) => decisions.add(d.reason.wire),
      );
      engine.process('ping');
      engine.stop();
      expect(decisions, ['not_started', 'ended']);
    });
  });
}
