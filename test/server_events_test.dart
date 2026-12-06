// Server events: events the app's backend sends to Amplitude wait in a mailbox. The SDK checks it on
// start, on foreground and on short timers, and replays what it gets at the time each event happened.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/src/engine/models.dart';
import 'package:microsurveysai/src/engine/trigger_engine.dart';
import 'package:microsurveysai/src/engine/trigger_sequencer.dart';
import 'package:microsurveysai/src/engine/trigger_state.dart';
import 'package:microsurveysai/src/runtime/client.dart';
import 'package:microsurveysai/src/runtime/debug.dart';
import 'package:microsurveysai/src/runtime/identity.dart';
import 'package:microsurveysai/src/runtime/persistence.dart';
import 'package:microsurveysai/src/runtime/storage.dart';

import 'support/client_harness.dart';
import 'support/fakes.dart';

const Trigger sequence = Trigger(
  id: 't',
  type: TriggerType.sequence,
  sequenceWindowSeconds: 7200,
  steps: [
    TriggerStep(order: 0, event: 'book_click'),
    TriggerStep(order: 1, event: 'journey_completed'),
  ],
);

final Map<String, Object?> sequenceJson = triggerJson(
  type: 'SEQUENCE',
  window: 7200,
  steps: [
    {'order': 0, 'event': 'book_click', 'match': {}},
    {'order': 1, 'event': 'journey_completed', 'match': {}},
  ],
);

Map<String, Object?> config([Map<String, Object?> extra = const {}]) => {
  'projectId': 'p1',
  'surveys': [
    surveyJson(triggers: [sequenceJson]),
  ],
  'pendingEvents': true,
  'serverEvents': ['journey_completed'],
  ...extra,
};

Map<String, Object?> pending(String id, String name, DateTime at, [Map<String, Object?> props = const {}]) => {
  'id': id,
  'name': name,
  'properties': props,
  'occurredAt': at.toIso8601String(),
};

void main() {
  final tSec = unixSeconds(t0);

  test('the sequencer ignores a later step from before the sequence started, without resetting', () {
    final started = TriggerRecord(stepIndex: 1, startedAt: tSec);
    final early = advance(sequence, started, 'journey_completed', {}, tSec - 60);
    expect(early.satisfied, isFalse);
    expect(early.record.toJson(), started.toJson());
    expect(advance(sequence, started, 'journey_completed', {}, tSec).satisfied, isTrue);
  });

  group('engine event time', () {
    List<String> run({required bool replayed}) {
      final presented = <String>[];
      fakeAsync((async) {
        var now = t0;
        final engine = TriggerEngine(
          store: TriggerStateStore(MemoryStorage()),
          surveys: () => [
            const Survey(id: 'svy_1', name: 'T', questions: [], triggers: [sequence]),
          ],
          identity: () => const Identity(anonymousId: 'u1'),
          onPresent: (s, _, _) => presented.add(s.id),
          platform: 'ios',
          now: () => now,
        );
        engine.process('book_click');
        now = t0.add(const Duration(hours: 20)); // the app opens the next morning
        engine.process('journey_completed', const {}, replayed ? t0.add(const Duration(minutes: 40)) : null);
        async.elapse(const Duration(seconds: 1));
      });
      return presented;
    }

    test('measures the sequence window by when events happened', () => expect(run(replayed: true), ['svy_1']));
    test('still lapses the window for a live event at the same moment', () => expect(run(replayed: false), isEmpty));
  });

  group('mailbox', () {
    late FakeServer server;
    setUp(() => server = FakeServer());

    MicroSurveysClient client(
      FakeAsync async, {
      Map<String, Object?> extra = const {},
      bool refreshOnForeground = false,
    }) => newClient(async, server, config: config(extra), refreshOnForeground: refreshOnForeground)..setUser('u1');

    int pendingCalls() => server.callsTo('/api/sdk/pending').length;

    test('sends the analytics ids, falling back to the setUser id, and omits missing ones', () {
      fakeAsync((async) {
        final c = client(async)
          ..updateAnalyticsIdentity(const AnalyticsIdentity(deviceId: 'd1'))
          ..start();
        settle(async);
        c.stop();
        expect(server.callsTo('/api/sdk/pending').first.body, {'userId': 'u1', 'deviceId': 'd1'});
      });
    });

    test('makes no request without a user or device id', () {
      fakeAsync((async) {
        final c = newClient(async, server, config: config())..start();
        settle(async);
        c.stop();
        expect(pendingCalls(), 0);
      });
    });

    test('calls once more when a full page of 50 comes back', () {
      fakeAsync((async) {
        final page = [for (var i = 0; i < 50; i++) pending('e$i', 'other', t0)];
        server.pendingPages.addAll([page, page]);
        final c = client(async)..start();
        settle(async);
        c.stop();
        expect(pendingCalls(), 2);
      });
    });

    test('checks after the start refresh, then 30 s and 90 s later, then every 5 minutes', () {
      fakeAsync((async) {
        final c = client(async)..start();
        settle(async);
        expect(pendingCalls(), 1);
        async.elapse(const Duration(seconds: 30));
        expect(pendingCalls(), 2);
        async.elapse(const Duration(seconds: 60));
        expect(pendingCalls(), 3);
        async.elapse(const Duration(minutes: 5) - const Duration(seconds: 90));
        expect(pendingCalls(), 4);
        c.stop();
      });
    });

    test('checks on every foreground, whatever the refresh setting, without refetching a fresh config', () {
      for (final refresh in [true, false]) {
        fakeAsync((async) {
          server = FakeServer();
          final c = client(async, refreshOnForeground: refresh)..start();
          settle(async);
          c.onForeground();
          settle(async);
          expect(pendingCalls(), 2);
          expect(server.callsTo('/api/sdk/config'), hasLength(1));
          c.stop();
        });
      }
    });

    test('does nothing when the config has no pendingEvents', () {
      fakeAsync((async) {
        final c = client(async, extra: {'pendingEvents': false})..start();
        settle(async);
        c.onForeground();
        async.elapse(const Duration(minutes: 10));
        c.stop();
        expect(pendingCalls(), 0);
      });
    });

    test('stops its timers in the background and on stop', () {
      fakeAsync((async) {
        final c = client(async)..start();
        settle(async);
        c.onBackground();
        async.elapse(const Duration(hours: 1));
        expect(pendingCalls(), 1);
        c.stop();
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('keeps one request in flight', () {
      fakeAsync((async) {
        server.pendingHangs = true;
        final c = client(async)..start();
        settle(async);
        c
          ..onForeground()
          ..onForeground();
        async.elapse(const Duration(seconds: 90));
        c.stop();
        expect(pendingCalls(), 1);
      });
    });

    test('checks every minute while a sequence waits on a server event, for up to 3 hours', () {
      fakeAsync((async) {
        final c = client(async)..start();
        settle(async);
        c.track('book_click');
        async.elapse(const Duration(seconds: 90)); // start, 30 s, 60 s (waiting), 90 s
        expect(pendingCalls(), 4);
        async.elapse(const Duration(seconds: 60)); // 120 s (waiting)
        expect(pendingCalls(), 5);
        async.elapse(const Duration(hours: 3));
        final before = pendingCalls();
        async.elapse(const Duration(minutes: 10));
        expect(pendingCalls() - before, 2, reason: 'only the 5-minute checks');
        c.stop();
      });
    });

    test('a replayed event completes a sequence and isn\'t counted in event signals', () {
      fakeAsync((async) {
        final c = client(async, extra: {'eventSignals': true});
        final presented = <String>[];
        c
          ..onPresent((a) => presented.add(a.survey.id))
          ..start();
        settle(async);
        c
          ..track('book_click')
          ..flushEventCounts();
        settle(async);
        server.sent.clear();
        server.pendingPages.add([pending('e1', 'journey_completed', t0.add(const Duration(minutes: 40)))]);
        async.elapse(const Duration(seconds: 31));
        c.flushEventCounts();
        settle(async);
        c.stop();
        expect(presented, ['svy_1']);
        expect(server.bodies('/api/sdk/events'), isEmpty);
      });
    });

    test('replays in occurredAt order', () {
      fakeAsync((async) {
        final c = client(async);
        final presented = <String>[];
        c.onPresent((a) => presented.add(a.survey.id));
        server.pendingPages.add([
          pending('e2', 'journey_completed', t0.add(const Duration(minutes: 1))),
          pending('e1', 'book_click', t0),
        ]);
        c.start();
        settle(async);
        c.stop();
        expect(presented, ['svy_1']);
      });
    });

    test('reports replayed events to the live debugger at the time they happened', () {
      fakeAsync((async) {
        final c = client(
          async,
          extra: {
            'debugUsers': [debugKey('p1', 'u1')],
          },
        );
        final at = t0.subtract(const Duration(minutes: 10));
        server.pendingPages.add([
          pending('e1', 'book_click', at, {'flow': 'airport'}),
        ]);
        c.start();
        settle(async);
        c.stop();
        final entry = (server.bodies('/api/sdk/debug').first['entries'] as List).single as Map;
        expect(entry['at'], at.toIso8601String());
        expect(entry['event'], 'book_click');
      });
    });
  });
}
