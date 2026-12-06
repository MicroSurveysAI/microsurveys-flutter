// The client for the SDK endpoints, plus the outbox flush. Every impression and response carries a
// random `clientId`, so the server upserts and a retry never counts twice.
//
// A flush that stops on a retryable failure (offline, 429, 5xx, timeout) schedules its own retry:
// 2 s, doubling per failure in a row, at most 30 s.

import 'dart:async';
import 'dart:convert';

import '../engine/models.dart';
import 'outbox.dart';
import 'storage.dart';
import 'transport.dart';

const String _apiVersion = '2026-06-30';

/// First retry after a failed flush; doubles per failure in a row.
const Duration retryBase = Duration(seconds: 2);

/// Longest wait between retries.
const Duration retryMax = Duration(seconds: 30);

/// An ingest request that hasn't answered by then is given up and retried later.
const Duration ingestTimeout = Duration(seconds: 15);

/// The most events `/api/sdk/pending` returns per call.
const int pendingPageSize = 50;

/// What a config fetch returned.
sealed class ConfigFetchResult {
  const ConfigFetchResult();
}

/// 304: keep the cached config.
class ConfigNotModified extends ConfigFetchResult {
  /// Creates the result.
  const ConfigNotModified();
}

/// A fresh config body.
class ConfigFetched extends ConfigFetchResult {
  /// Creates the result.
  const ConfigFetched(this.rawText, this.etag);

  /// The raw body.
  final String rawText;

  /// Its ETag.
  final String? etag;
}

/// One server event waiting in the mailbox.
class PendingEvent {
  /// Creates an event.
  const PendingEvent({required this.id, required this.name, required this.properties, required this.occurredAt});

  /// Server id.
  final String id;

  /// Event name.
  final String name;

  /// Event properties.
  final Map<String, Object?> properties;

  /// When it happened (not when it arrived).
  final DateTime occurredAt;
}

/// A request failed in a way worth retrying.
class RetryableError implements Exception {
  /// Creates the error.
  const RetryableError(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'RetryableError: $message';
}

/// Talks to the SDK API.
class ApiClient {
  /// Creates a client. [baseUrl] loses any trailing slash.
  ApiClient({
    required String apiKey,
    required String baseUrl,
    required KeyValueStorage storage,
    required Transport transport,
  }) : _apiKey = apiKey,
       _baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
       _outbox = Outbox(storage),
       _transport = transport;

  final String _apiKey;
  final String _baseUrl;
  final Outbox _outbox;
  final Transport _transport;

  bool _flushing = false;
  Future<void> _flushFuture = Future.value();
  bool _flushAgain = false;
  Timer? _retryTimer;
  int _failures = 0;
  bool _retryStopped = false;

  Map<String, String> get _headers => {'authorization': 'Bearer $_apiKey', 'ms-api-version': _apiVersion};

  Map<String, String> get _jsonHeaders => {..._headers, 'content-type': 'application/json; charset=utf-8'};

  Uri _url(String path) => Uri.parse('$_baseUrl$path');

  // ── Config ────────────────────────────────────────────────────────────────────

  /// `GET /api/sdk/config`, sending the cached ETag. Throws on network or server errors.
  Future<ConfigFetchResult> fetchConfig(String? etag) async {
    final res = await _transport.send('GET', _url('/api/sdk/config'), headers: {..._headers, 'if-none-match': ?etag});
    if (res.status == 304) return const ConfigNotModified();
    if (res.status < 200 || res.status >= 300) throw RetryableError('config fetch failed: ${res.status}');
    return ConfigFetched(res.body, res.headers['etag']);
  }

  // ── Server events mailbox ─────────────────────────────────────────────────────

  /// `POST /api/sdk/pending`: this user's waiting server events. Each is handed out once, so this
  /// isn't queued. Returns nothing without a request when there's no id to ask for. Malformed
  /// entries are dropped. Throws on network or HTTP errors.
  Future<List<PendingEvent>> fetchPending({String? userId, String? deviceId}) async {
    final body = {'userId': ?userId, 'deviceId': ?deviceId};
    if (body.isEmpty) return const [];
    final res = await _transport.send('POST', _url('/api/sdk/pending'), headers: _jsonHeaders, body: jsonEncode(body));
    if (res.status < 200 || res.status >= 300) throw RetryableError('pending fetch failed: ${res.status}');
    final root = jsonDecode(res.body);
    final events = root is Map && root['events'] is List ? root['events'] as List : const [];
    final out = <PendingEvent>[];
    for (final raw in events) {
      if (raw is! Map) continue;
      final id = raw['id'], name = raw['name'], at = raw['occurredAt'];
      if (id is! String || name is! String || at is! String) continue;
      final occurredAt = DateTime.tryParse(at);
      if (occurredAt == null) continue;
      final props = raw['properties'];
      out.add(
        PendingEvent(
          id: id,
          name: name,
          properties: props is Map ? props.cast<String, Object?>() : const {},
          occurredAt: occurredAt,
        ),
      );
    }
    return out;
  }

  // ── Ingest ──────────────────────────────────────────────────────────────────

  /// Queues an impression (`{impressions: [payload]}`).
  void recordImpression(Map<String, Object?> payload) => _enqueue('/api/sdk/impressions', {
    'impressions': [payload],
  });

  /// Queues a response (`{responses: [payload]}`).
  void recordResponse(Map<String, Object?> payload) => _enqueue('/api/sdk/responses', {
    'responses': [payload],
  });

  /// Queues one upload window of event counts. No idempotency key: a re-sent batch can count
  /// twice, which is fine for "last seen" and trends.
  void recordEventCounts(List<Map<String, Object?>> events, JsonMap context) {
    if (events.isEmpty) return;
    _enqueue('/api/sdk/events', {'events': events, 'context': context});
  }

  /// Queues one live-debugger entry from a test device.
  void recordDebug(JsonMap entry, String endUserId, JsonMap context) => _enqueue('/api/sdk/debug', {
    'entries': [entry],
    'endUserId': endUserId,
    'context': context,
  });

  void _enqueue(String path, Object value) {
    _outbox.enqueue(path, jsonEncode(value));
    unawaited(flush());
  }

  // ── Flush ─────────────────────────────────────────────────────────────────────

  /// Sends queued entries in order. Stops at the first retryable failure and schedules a retry.
  /// Entries queued during a flush are sent by the same flush. Completes when done; never throws.
  Future<void> flush() {
    if (_flushing) {
      // The running flush makes one more pass, so nothing queued after its last look is left.
      _flushAgain = true;
      return _flushFuture;
    }
    _flushing = true;
    _clearRetry();
    return _flushFuture = _runFlush();
  }

  /// Stops retrying (the client is stopping). Queued entries stay for later.
  void cancelRetry() {
    _retryStopped = true;
    _clearRetry();
  }

  /// Allows retries again after [cancelRetry].
  void resumeRetry() => _retryStopped = false;

  Future<void> _runFlush() async {
    var failed = false;
    // Guards against re-sending an entry whose removal didn't persist.
    final sent = <String>{};
    try {
      do {
        _flushAgain = false;
        while (true) {
          final pending = _outbox.snapshot().where((e) => !sent.contains(e.id)).toList();
          if (pending.isEmpty) break;
          for (final entry in pending) {
            try {
              await _post(entry.path, entry.body);
              _outbox.remove(entry.id);
              sent.add(entry.id);
            } on Object {
              failed = true;
              break;
            }
          }
          if (failed) break;
        }
      } while (!failed && _flushAgain);
    } finally {
      _flushAgain = false;
      _flushing = false;
    }
    if (failed) {
      _failures += 1;
      _scheduleRetry();
    } else {
      _failures = 0;
    }
  }

  void _scheduleRetry() {
    if (_retryStopped || _retryTimer != null) return;
    final exponent = _failures - 1 < 0 ? 0 : (_failures - 1 > 10 ? 10 : _failures - 1);
    var delay = retryBase * (1 << exponent);
    if (delay > retryMax) delay = retryMax;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      unawaited(flush());
    });
  }

  void _clearRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  /// 429 and 5xx throw, to retry later. Other 4xx are permanent for this body: treated as done so
  /// the queue doesn't wedge.
  Future<void> _post(String path, String body) async {
    final res = await _transport.send('POST', _url(path), headers: _jsonHeaders, body: body).timeout(ingestTimeout);
    if (res.status == 429 || (res.status >= 500 && res.status < 600)) {
      throw RetryableError('status ${res.status}');
    }
  }
}
