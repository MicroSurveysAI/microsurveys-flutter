// Who the user is: the end-user id order every SDK uses, persisted properties, and the outbox cap.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:microsurveysai/src/runtime/identity.dart';
import 'package:microsurveysai/src/runtime/outbox.dart';
import 'package:microsurveysai/src/runtime/storage.dart';

void main() {
  test('endUserId prefers the Amplitude user id, then device id, then setUser, then anonymous', () {
    final store = IdentityStore(MemoryStorage());
    final anon = store.snapshot().endUserId;
    expect(anon, startsWith('anon_'));
    store.setUser('host-1');
    expect(store.snapshot().endUserId, 'host-1');
    store.updateFromAnalytics(const AnalyticsIdentity(deviceId: 'dev-1'));
    expect(store.snapshot().endUserId, 'dev-1');
    store.updateFromAnalytics(const AnalyticsIdentity(userId: 'amp-1'));
    expect(store.snapshot().endUserId, 'amp-1');
  });

  test('keeps the anonymous id and user properties across launches, but not the user id', () {
    final kv = MemoryStorage();
    final first = IdentityStore(kv)..setUser('u1', {'plan': 'pro', 'signup': DateTime.utc(2027, 1, 2)});
    final second = IdentityStore(kv);
    expect(second.snapshot().anonymousId, first.snapshot().anonymousId);
    expect(second.snapshot().userProperties, {'plan': 'pro', 'signup': '2027-01-02T00:00:00.000Z'});
    expect(second.snapshot().hostUserId, isNull);
  });

  test('analytics updates set, set once and unset properties', () {
    final kv = MemoryStorage();
    IdentityStore(kv)
      ..setUser(null, {'plan': 'free', 'country': 'AE'})
      ..updateFromAnalytics(
        const AnalyticsIdentity(
          userProperties: {'plan': 'pro'},
          setOnceProperties: {'plan': 'x', 'cohort': 'a'},
          unsetProperties: ['country'],
        ),
      );
    expect(jsonDecode(kv.getItem('com.microsurveys.userProperties')!), {'plan': 'pro', 'cohort': 'a'});
  });

  test('uuid is a v4 UUID', () {
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(uuid()), isTrue);
  });

  test('the outbox keeps the newest 200 entries, in order', () {
    final outbox = Outbox(MemoryStorage());
    for (var i = 0; i < outboxMaxEntries + 3; i++) {
      outbox.enqueue('/p', '$i');
    }
    final entries = outbox.snapshot();
    expect(entries, hasLength(outboxMaxEntries));
    expect(entries.first.body, '3');
    outbox.remove(entries.first.id);
    expect(outbox.snapshot().first.body, '4');
  });
}
