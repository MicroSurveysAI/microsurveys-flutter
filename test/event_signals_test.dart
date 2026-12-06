// Event signals: when the project turns them on, the SDK uploads how often each event fired, with
// property names but never values.

import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/src/runtime/event_counter.dart';
import 'package:microsurveysai/src/version.dart';

import 'support/client_harness.dart';
import 'support/fakes.dart';

void main() {
  test('counts each name and keeps property names, not values', () {
    final c = EventCounter()
      ..record('checkout', {'cart': 3, 'coupon': 'SAVE10'}, DateTime.utc(2027, 1, 1, 0, 0, 1))
      ..record('checkout', {'cart': 1, 'screen': 'cart'}, DateTime.utc(2027, 1, 1, 0, 0, 3));
    final checkout = c.drain().single;
    expect(checkout, {
      'name': 'checkout',
      'count': 2,
      'firstSeenAt': '2027-01-01T00:00:01.000Z',
      'lastSeenAt': '2027-01-01T00:00:03.000Z',
      'propertyKeys': ['cart', 'coupon', 'screen'],
    });
    expect(jsonEncode(checkout), isNot(contains('SAVE10')));
    expect(c.size, 0);
  });

  test('caps distinct names and property names per window', () {
    final c = EventCounter();
    final at = DateTime.utc(2027);
    for (var i = 0; i < eventCounterMaxNames + 5; i++) {
      c.record('e$i', const {}, at);
    }
    expect(c.size, eventCounterMaxNames);
    c.record('e0', {for (var i = 0; i < 30; i++) 'k$i': i}, at);
    expect(c.drain().first['propertyKeys'], hasLength(eventCounterMaxKeys));
  });

  test('uploads counts with the device context and SDK version when the project has them on', () {
    fakeAsync((async) {
      final server = FakeServer();
      final client = newClient(
        async,
        server,
        platform: 'android',
        osVersion: '16',
        appVersion: '3.2.0',
        config: {'projectId': 'p1', 'surveys': [], 'eventSignals': true},
      );
      client
        ..track('checkout', {'cart': 2})
        ..flushEventCounts();
      settle(async);
      final upload = server.bodies('/api/sdk/events').single;
      expect(upload['context'], {
        'platform': 'android',
        'appVersion': '3.2.0',
        'osVersion': '16',
        'locale': 'en-US',
        'sdk': 'flutter',
        'sdkVersion': sdkVersion,
      });
      expect((upload['events'] as List).single, containsPair('propertyKeys', ['cart']));
    });
  });

  test('uploads every minute and when the app goes to the background', () {
    fakeAsync((async) {
      final server = FakeServer();
      final client = newClient(async, server, config: {'projectId': 'p1', 'surveys': [], 'eventSignals': true})
        ..start();
      client.track('app_opened');
      async.elapse(const Duration(minutes: 1));
      expect(server.bodies('/api/sdk/events'), hasLength(1));
      client
        ..track('app_opened')
        ..onBackground();
      settle(async);
      expect(server.bodies('/api/sdk/events'), hasLength(2));
      client.stop();
    });
  });

  test('counts nothing when the project has them off', () {
    fakeAsync((async) {
      final server = FakeServer();
      newClient(async, server, config: {'projectId': 'p1', 'surveys': []})
        ..track('checkout', {'cart': 2})
        ..flushEventCounts();
      settle(async);
      expect(server.bodies('/api/sdk/events'), isEmpty);
    });
  });
}
