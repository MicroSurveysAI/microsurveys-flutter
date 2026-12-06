import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../version.dart';
import 'transport.dart';

/// The transport used in apps: `dart:io`'s `HttpClient`, no dependencies.
Transport defaultTransport() => _IoTransport();

class _IoTransport implements Transport {
  _IoTransport() : _client = HttpClient()..userAgent = 'MicroSurveys-Flutter/$sdkVersion';

  final HttpClient _client;

  @override
  Future<TransportResponse> send(String method, Uri url, {Map<String, String> headers = const {}, String? body}) async {
    final request = await _client.openUrl(method, url);
    headers.forEach(request.headers.set);
    if (body != null) {
      // A known length rather than chunked encoding, which some proxies reject.
      final bytes = utf8.encode(body);
      request
        ..contentLength = bytes.length
        ..add(bytes);
    }
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    final responseHeaders = <String, String>{};
    response.headers.forEach((name, values) => responseHeaders[name.toLowerCase()] = values.join(','));
    return TransportResponse(response.statusCode, body: text, headers: responseHeaders);
  }

  @override
  Future<List<int>> download(Uri url, {Map<String, String> headers = const {}}) async {
    final request = await _client.getUrl(url);
    headers.forEach(request.headers.set);
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await response.drain<void>();
      throw HttpException('download failed: ${response.statusCode}', uri: url);
    }
    final builder = BytesBuilder(copy: false);
    await response.forEach(builder.add);
    return builder.takeBytes();
  }
}
