import 'transport.dart';

/// Flutter targets without `dart:io` (web): the SDK supports iOS and Android only, so requests fail
/// quietly and the outbox keeps them.
Transport defaultTransport() => _UnsupportedTransport();

class _UnsupportedTransport implements Transport {
  @override
  Future<TransportResponse> send(String method, Uri url, {Map<String, String> headers = const {}, String? body}) =>
      Future.error(UnsupportedError('MicroSurveys supports iOS and Android only'));

  @override
  Future<List<int>> download(Uri url, {Map<String, String> headers = const {}}) =>
      Future.error(UnsupportedError('MicroSurveys supports iOS and Android only'));
}
