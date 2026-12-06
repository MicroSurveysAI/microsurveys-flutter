// The HTTP layer, kept behind a small interface so tests can stand in for the server and so the
// package still compiles for Flutter targets without `dart:io` (where it does nothing).

export 'transport_stub.dart' if (dart.library.io) 'transport_io.dart' show defaultTransport;

/// One HTTP response.
class TransportResponse {
  /// Creates a response.
  const TransportResponse(this.status, {this.body = '', this.headers = const {}});

  /// HTTP status code.
  final int status;

  /// The body as text.
  final String body;

  /// Response headers, with lower-case names.
  final Map<String, String> headers;
}

/// Sends HTTP requests. Throws on network failure.
abstract interface class Transport {
  /// Sends one request.
  Future<TransportResponse> send(String method, Uri url, {Map<String, String> headers, String? body});

  /// Downloads a file's bytes (fonts). Throws on failure or a non-2xx status.
  Future<List<int>> download(Uri url, {Map<String, String> headers});
}
