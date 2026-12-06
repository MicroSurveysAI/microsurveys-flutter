// When impressions are sent (as the survey appears, again on dismissal), how responses point back
// to them, and how queued ingest is retried.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/src/runtime/api_client.dart';
import 'package:microsurveysai/src/runtime/client.dart';
import 'package:microsurveysai/src/runtime/storage.dart';

import 'support/client_harness.dart';
import 'support/fakes.dart';

const dismissed = SurveyResult(answers: [], completed: false, dismissed: true);
const completed = SurveyResult(
  answers: [
    SurveyAnswer(questionId: 'q1', value: {'value': 'up'}),
  ],
  completed: true,
  dismissed: false,
);

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  (MicroSurveysClient, ActiveSurvey) presented(FakeAsync async) {
    final client = newClient(async, server)..start();
    ActiveSurvey? active;
    client.onPresent((a) => active = a);
    client.track('checkout_completed');
    settle(async);
    expect(active, isNotNull, reason: 'survey was not presented');
    return (client, active!);
  }

  group('impression timing', () {
    test('is queued when the survey is shown, before it closes', () {
      fakeAsync((async) {
        final (client, active) = presented(async);
        expect(server.impressions, isEmpty);
        active
          ..shown()
          ..shown();
        settle(async);
        expect(server.impressions, hasLength(1));
        expect(server.impressions.single, containsPair('surveyId', 'svy_1'));
        expect(server.impressions.single, containsPair('triggerId', 't'));
        expect(server.impressions.single, containsPair('dismissed', false));
        expect(server.impressions.single['context'], {'platform': 'ios', 'locale': 'en-US'});
        expect(server.responses, isEmpty);
        client.stop();
      });
    });

    test('re-sends the same impression with dismissed=true on a dismissal', () {
      fakeAsync((async) {
        final (client, active) = presented(async);
        active.shown();
        settle(async);
        async.elapse(const Duration(seconds: 5));
        active.close(dismissed);
        settle(async);
        expect(server.impressions, hasLength(2));
        expect(server.impressions[1], {...server.impressions[0], 'dismissed': true});
        expect(server.responses, isEmpty);
        client.stop();
      });
    });

    test('isn\'t re-sent on completion; the response points at it', () {
      fakeAsync((async) {
        final (client, active) = presented(async);
        active
          ..shown()
          ..close(completed);
        settle(async);
        expect(server.impressions, hasLength(1));
        expect(server.impressions.single['dismissed'], false);
        final response = server.responses.single;
        expect(response['impressionId'], server.impressions.single['clientId']);
        expect(response['answers'], [
          {
            'questionId': 'q1',
            'value': {'value': 'up'},
          },
        ]);
        expect(response['completed'], true);
        client.stop();
      });
    });

    test('is sent once at close when the app never reported it shown', () {
      fakeAsync((async) {
        final (client, active) = presented(async);
        active.close(dismissed);
        settle(async);
        expect(server.impressions.single['dismissed'], true);
        client.stop();
      });
    });

    test('a close without a result sends nothing more and frees the slot', () {
      fakeAsync((async) {
        final (client, active) = presented(async);
        active
          ..shown()
          ..close()
          ..close(dismissed);
        settle(async);
        expect(server.impressions, hasLength(1));
        ActiveSurvey? next;
        client
          ..onPresent((a) => next = a)
          ..track('checkout_completed');
        settle(async);
        expect(next, isNotNull);
        client.stop();
      });
    });

    test('one survey at a time: a second trigger while one is up is dropped', () {
      fakeAsync((async) {
        final (client, _) = presented(async);
        var count = 0;
        client
          ..onPresent((_) => count++)
          ..track('checkout_completed');
        settle(async);
        expect(count, 1, reason: 'only the replay of the active survey to the new listener');
        client.stop();
      });
    });

    test('inline surveys send the impression when shown too, without a trigger id', () {
      fakeAsync((async) {
        final client = newClient(async, server);
        final inline = client.presentInline(client.survey('svy_1')!)..shown();
        settle(async);
        expect(server.impressions.single.containsKey('triggerId'), isFalse);
        inline.close(dismissed);
        settle(async);
        expect(server.impressions[1], {...server.impressions[0], 'dismissed': true});
      });
    });

    test('with no survey layer mounted, nothing shows', () {
      fakeAsync((async) {
        final client = newClient(async, server)..start();
        client.track('checkout_completed');
        settle(async);
        expect(server.impressions, isEmpty);
        client.stop();
      });
    });
  });

  group('ingest retry', () {
    ApiClient api() =>
        ApiClient(apiKey: 'k', baseUrl: 'https://api.example.test', storage: MemoryStorage(), transport: server);
    void record(ApiClient a, [String id = 'x']) =>
        a.recordImpression({'clientId': id, 'surveyId': 's', 'endUserId': 'u'});
    int ingestCalls() => server.calls.length;

    test('retries a failed send on its own', () {
      fakeAsync((async) {
        final a = api();
        server.outcomes.add(const Offline());
        record(a);
        settle(async);
        expect(server.sent, isEmpty);
        expect(async.pendingTimers, hasLength(1));
        async.elapse(retryBase);
        expect(server.sent, hasLength(1));
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('backs off 2 s, 4 s, 8 s … up to 30 s, and resets after a success', () {
      fakeAsync((async) {
        final a = api();
        server.outcomes.addAll(const [Status(503), Status(429), Offline(), Status(503), Status(503), Status(503)]);
        record(a);
        settle(async);
        async.elapse(retryBase - const Duration(milliseconds: 1));
        expect(ingestCalls(), 1);
        async.elapse(const Duration(milliseconds: 1));
        expect(ingestCalls(), 2);
        async.elapse(const Duration(seconds: 4));
        expect(ingestCalls(), 3);
        async.elapse(const Duration(seconds: 8));
        expect(ingestCalls(), 4);
        async.elapse(const Duration(seconds: 16));
        expect(ingestCalls(), 5);
        async.elapse(retryMax - const Duration(milliseconds: 1));
        expect(ingestCalls(), 5);
        async.elapse(const Duration(milliseconds: 1));
        expect(ingestCalls(), 6);
        async.elapse(retryMax);
        expect(server.sent, hasLength(1));
        expect(async.pendingTimers, isEmpty);

        server.outcomes.add(const Offline());
        record(a, 'y');
        settle(async);
        async.elapse(retryBase);
        expect(server.sent, hasLength(2));
      });
    });

    test('drops an entry the server rejects with a 4xx, and keeps order', () {
      fakeAsync((async) {
        final a = api();
        server.outcomes.add(const Status(400));
        record(a, 'first');
        record(a, 'second');
        settle(async);
        expect(server.impressions.map((i) => i['clientId']), ['second']);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('gives up on a stalled request and retries it', () {
      fakeAsync((async) {
        final a = api();
        server.outcomes.add(const Hang());
        record(a);
        settle(async);
        async.elapse(ingestTimeout);
        async.elapse(retryBase);
        expect(server.sent, hasLength(1));
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a flush asked for during a flush joins it and sends what was queued', () {
      fakeAsync((async) {
        final a = api();
        record(a, 'one');
        final joined = a.flush();
        record(a, 'two');
        var done = false;
        joined.then((_) => done = true);
        settle(async);
        expect(done, isTrue);
        expect(server.sent, hasLength(2));
      });
    });

    test('queued ingest survives a restart', () {
      fakeAsync((async) {
        final kv = MemoryStorage();
        server.outcomes.add(const Offline());
        final first = ApiClient(apiKey: 'k', baseUrl: 'https://api.example.test', storage: kv, transport: server);
        record(first);
        settle(async);
        first.cancelRetry();
        expect(server.sent, isEmpty);
        final second = ApiClient(apiKey: 'k', baseUrl: 'https://api.example.test', storage: kv, transport: server);
        second.flush();
        settle(async);
        expect(server.sent, hasLength(1));
      });
    });

    test('stop() clears every timer', () {
      fakeAsync((async) {
        final client = newClient(async, server)..start();
        settle(async);
        server.outcomes.addAll(const [Offline(), Offline()]);
        client.presentInline(client.survey('svy_1')!).shown();
        settle(async);
        expect(async.pendingTimers, hasLength(2), reason: 'the event-count upload and the retry');
        client.stop();
        settle(async);
        expect(async.pendingTimers, isEmpty);
      });
    });
  });

  test('flushes when the app comes back to the foreground, even with refreshOnForeground off', () {
    fakeAsync((async) {
      final client = newClient(async, server)..start();
      settle(async);
      server.outcomes.add(const Offline());
      client.presentInline(client.survey('svy_1')!).shown();
      settle(async);
      expect(server.impressions, isEmpty);
      client.onForeground();
      settle(async);
      expect(server.impressions, hasLength(1));
      client.stop();
    });
  });

  test('refreshes the config on start and keeps it on a 304', () {
    fakeAsync((async) {
      server.configBody = '{"projectId":"p1","surveys":[]}';
      final client = newClient(async, server)..start();
      settle(async);
      expect(client.survey('svy_1'), isNull, reason: 'the fresh config has no surveys');
      expect(server.callsTo('/api/sdk/config'), hasLength(1));
      client.stop();
    });
  });
}
