import 'dart:async';
import 'dart:convert';

import 'package:microsurveysai/src/engine/models.dart';
import 'package:microsurveysai/src/runtime/persistence.dart';
import 'package:microsurveysai/src/runtime/storage.dart';
import 'package:microsurveysai/src/runtime/transport.dart';

/// One request the fake server received.
class SentRequest {
  SentRequest(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, dynamic>? body;
}

/// What the fake server does with one ingest request.
sealed class Outcome {
  const Outcome();
}

class Ok extends Outcome {
  const Ok();
}

class Offline extends Outcome {
  const Offline();
}

class Hang extends Outcome {
  const Hang();
}

class Status extends Outcome {
  const Status(this.code);
  final int code;
}

/// A stand-in for the API. Config answers 304 unless [configBody] is set; the mailbox returns
/// [pendingPages] one per call; everything else follows [outcomes], then succeeds.
class FakeServer implements Transport {
  final List<SentRequest> calls = [];
  final List<SentRequest> sent = [];
  final List<Outcome> outcomes = [];
  final List<List<Map<String, Object?>>> pendingPages = [];
  bool pendingHangs = false;
  String? configBody;

  @override
  Future<TransportResponse> send(String method, Uri url, {Map<String, String> headers = const {}, String? body}) {
    final decoded = body == null ? null : jsonDecode(body) as Map<String, dynamic>;
    final request = SentRequest(method, url.path, decoded);
    calls.add(request);
    if (url.path == '/api/sdk/config') {
      final config = configBody;
      return Future.value(
        config == null
            ? const TransportResponse(304)
            : TransportResponse(200, body: config, headers: const {'etag': 'e2'}),
      );
    }
    if (url.path == '/api/sdk/pending') {
      if (pendingHangs) return Completer<TransportResponse>().future;
      final page = pendingPages.isEmpty ? <Map<String, Object?>>[] : pendingPages.removeAt(0);
      return Future.value(TransportResponse(200, body: jsonEncode({'events': page})));
    }
    final outcome = outcomes.isEmpty ? const Ok() : outcomes.removeAt(0);
    switch (outcome) {
      case Offline():
        return Future.error(Exception('offline'));
      case Hang():
        return Completer<TransportResponse>().future;
      case Status(:final code):
        return Future.value(TransportResponse(code));
      case Ok():
        sent.add(request);
        return Future.value(const TransportResponse(200, body: '{}'));
    }
  }

  final Map<String, List<int>> files = {};
  final List<Uri> downloads = [];

  @override
  Future<List<int>> download(Uri url, {Map<String, String> headers = const {}}) {
    downloads.add(url);
    final bytes = files[url.toString()];
    return bytes == null ? Future.error(Exception('404')) : Future.value(bytes);
  }

  List<Map<String, dynamic>> bodies(String path) => [
    for (final s in sent)
      if (s.path == path) s.body!,
  ];

  List<Map<String, dynamic>> get impressions => [
    for (final b in bodies('/api/sdk/impressions')) (b['impressions'] as List).first as Map<String, dynamic>,
  ];

  List<Map<String, dynamic>> get responses => [
    for (final b in bodies('/api/sdk/responses')) (b['responses'] as List).first as Map<String, dynamic>,
  ];

  List<SentRequest> callsTo(String path) => [
    for (final c in calls)
      if (c.path == path) c,
  ];
}

/// Storage holding a cached config, like after an earlier launch.
MemoryStorage storageWithConfig(Map<String, Object?> config, {DateTime? storedAt}) {
  final kv = MemoryStorage();
  kv.setItem(
    configCacheKey,
    jsonEncode({
      'rawConfig': jsonEncode(config),
      'etag': 'e1',
      'storedAt': (storedAt ?? DateTime.now()).millisecondsSinceEpoch,
    }),
  );
  return kv;
}

/// A trigger in wire form.
Map<String, Object?> triggerJson({
  String id = 't',
  String type = 'SINGLE',
  num delaySeconds = 0,
  num? window,
  List<Map<String, Object?>> steps = const [],
}) => {
  'id': id,
  'type': type,
  'delaySeconds': delaySeconds,
  'sequenceWindowSeconds': window,
  'fireEvery': 1,
  'warmupCount': 0,
  'steps': steps,
};

/// A survey in wire form.
Map<String, Object?> surveyJson({
  String id = 'svy_1',
  List<Map<String, Object?>>? triggers,
  List<String> platforms = const [],
  num samplePercent = 100,
  List<Map<String, Object?>> questions = const [],
}) => {
  'id': id,
  'name': 'Test',
  'questions': questions,
  'samplePercent': samplePercent,
  'maxPerUserDays': 0,
  'platforms': platforms,
  'triggers':
      triggers ??
      [
        triggerJson(
          steps: [
            {'order': 0, 'event': 'checkout_completed', 'match': {}},
          ],
        ),
      ],
};

/// Parses one survey through the real config parser.
Survey parseSurvey(Map<String, Object?> json) => parseConfig(
  jsonEncode({
    'projectId': 'p1',
    'surveys': [json],
  }),
)!.surveys.single;
