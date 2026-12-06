// The live debugger: why the engine did or didn't schedule each survey for an event, reported only
// from test devices the dashboard picked.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/src/engine/models.dart';
import 'package:microsurveysai/src/engine/trigger_engine.dart';
import 'package:microsurveysai/src/runtime/debug.dart';
import 'package:microsurveysai/src/runtime/identity.dart';
import 'package:microsurveysai/src/runtime/persistence.dart';
import 'package:microsurveysai/src/runtime/storage.dart';

import 'support/client_harness.dart';
import 'support/fakes.dart';

Survey survey({List<String> platforms = const [], Map<String, Object?> match = const {}}) => Survey(
  id: 'svy_1',
  name: 'Test',
  questions: const [],
  platforms: platforms,
  triggers: [
    Trigger(
      id: 't',
      type: TriggerType.single,
      delaySeconds: 2,
      steps: [TriggerStep(order: 0, event: 'checkout', match: match)],
    ),
  ],
);

List<Map<String, Object?>> decide(Survey s, String name, [Map<String, Object?> props = const {}]) {
  final decisions = <Map<String, Object?>>[];
  final engine = TriggerEngine(
    store: TriggerStateStore(MemoryStorage()),
    surveys: () => [s],
    identity: () => const Identity(anonymousId: 'u1'),
    onPresent: (_, _, _) {},
    platform: 'android',
    onDecision: (d) => decisions.add(d.toJson()),
  );
  engine
    ..process(name, props)
    ..stop();
  return decisions;
}

void main() {
  test('the engine reports eligible, property mismatches and platform skips', () {
    expect(decide(survey(), 'checkout'), [
      {'surveyId': 'svy_1', 'triggerId': 't', 'reason': 'eligible', 'delaySeconds': 2},
    ]);
    expect(decide(survey(match: {'screen': 'cart'}), 'checkout').single['reason'], 'property_mismatch');
    expect(decide(survey(platforms: ['ios']), 'checkout').single['reason'], 'platform');
    expect(decide(survey(), 'app_opened'), isEmpty);
  });

  test('debugKey is the FNV-1a hash every SDK computes', () {
    expect(debugKey('p1', 'u1'), '309cd11f');
    expect(debugKey('prj_juniper', 'josé'), 'c6b8cdec');
  });

  test('debugProperties keeps scalars and summarises the rest', () {
    expect(
      debugProperties({
        'a': 'x' * 250,
        'b': 2,
        'c': [1, 2],
        'd': {'k': 1},
        'e': null,
      }),
      {'a': '${'x' * 200}…', 'b': 2, 'c': '[2 items]', 'd': '{…}', 'e': null},
    );
  });

  group('client', () {
    Map<String, Object?> config(List<String> debugUsers) => {
      'projectId': 'p1',
      'debugUsers': debugUsers,
      'surveys': [
        surveyJson(
          triggers: [
            triggerJson(
              delaySeconds: 2,
              steps: [
                {'order': 0, 'event': 'checkout', 'match': {}},
              ],
            ),
          ],
        ),
      ],
    };

    test('a test device sends each event with its decisions, then the later "shown"', () {
      fakeAsync((async) {
        final server = FakeServer();
        final client = newClient(async, server, platform: 'android', config: config([debugKey('p1', 'u1')]))
          ..setUser('u1');
        client.onPresent((_) {});
        client.track('checkout', {'cart': 2});
        async.elapse(const Duration(seconds: 2));
        final uploads = server.bodies('/api/sdk/debug');
        expect(uploads.first['endUserId'], 'u1');
        final first = (uploads.first['entries'] as List).single as Map;
        expect(first['event'], 'checkout');
        expect(first['properties'], {'cart': 2});
        expect((first['decisions'] as List).single['reason'], 'eligible');
        expect(uploads.first['context'], containsPair('sdk', 'flutter'));
        final later = (uploads.last['entries'] as List).single as Map;
        expect(later['event'], isNull);
        expect((later['decisions'] as List).single['reason'], 'shown');
      });
    });

    test('reports not_presentable when no survey layer is mounted', () {
      fakeAsync((async) {
        final server = FakeServer();
        final client = newClient(async, server, config: config([debugKey('p1', 'u1')]))..setUser('u1');
        client.track('checkout');
        async.elapse(const Duration(seconds: 2));
        final last = (server.bodies('/api/sdk/debug').last['entries'] as List).single as Map;
        expect((last['decisions'] as List).single['reason'], 'not_presentable');
      });
    });

    test('any other device sends nothing', () {
      fakeAsync((async) {
        final server = FakeServer();
        final client = newClient(async, server, config: config([debugKey('p1', 'someone_else')]))..setUser('u1');
        client.track('checkout');
        async.elapse(const Duration(seconds: 3));
        expect(server.bodies('/api/sdk/debug'), isEmpty);
      });
    });
  });
}
