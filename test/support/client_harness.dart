import 'package:fake_async/fake_async.dart';
import 'package:microsurveysai/src/runtime/client.dart';
import 'package:microsurveysai/src/runtime/storage.dart';

import 'fakes.dart';

/// 2027-01-15T08:00:00Z, the fake clock's start.
final DateTime t0 = DateTime.utc(2027, 1, 15, 8);

/// A client on a fake clock and a fake server, with [config] already cached.
MicroSurveysClient newClient(
  FakeAsync async,
  FakeServer server, {
  Map<String, Object?>? config,
  KeyValueStorage? storage,
  String platform = 'ios',
  bool refreshOnForeground = false,
  String? osVersion,
  String? appVersion,
}) => MicroSurveysClient(
  apiKey: 'ms_test_x',
  platform: platform,
  storage:
      storage ??
      storageWithConfig(
        config ??
            {
              'projectId': 'p1',
              'surveys': [surveyJson()],
            },
        storedAt: t0,
      ),
  transport: server,
  baseUrl: 'https://api.example.test',
  refreshOnForeground: refreshOnForeground,
  osVersion: osVersion,
  appVersion: appVersion,
  locale: () => 'en-US',
  now: () => t0.add(async.elapsed),
);

/// Lets queued sends finish.
void settle(FakeAsync async) => async.elapse(Duration.zero);
