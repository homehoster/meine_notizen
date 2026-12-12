import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../Daten/Modelle/note.dart';
import '../../Daten/Modelle/space.dart';
import '../api_contract.dart';
import '../../core/log.dart';
import '../../core/locales.dart';

part 'api_v1_endpoints.dart';

/// Maximale Chunkgröße beim Datei-Upload. Top-level, damit auch das
/// Endpunkt-Mixin (part-Datei) darauf zugreifen kann.
const _uploadChunkSize = 2 * 1024 * 1024;

/// Konkreter HTTP-Adapter für die erste unterstützte Memos-API-Version.
///
/// Die allgemeinen Aufrufer kennen nur [MemosApiContract]. URL-Aufbau,
/// Authentifizierung, HTTP-Transport und JSON-Details bleiben hier gekapselt.
class MemosApi with MemosApiV1Endpoints implements MemosApiContract {
  final http.Client? _client;
  final String base;
  final String token;

  /// Erstellt einen Client mit den regulären Zertifikatsprüfungen.
  MemosApi(
    String url,
    String token, {
    bool allowHttp = false,
    bool allowBadCertificates = false,
  }) : this._(
         url,
         token,
         allowHttp,
         allowBadCertificates ? _createInsecureClient() : null,
       );

  /// Erstellt einen Client mit einem vorgegebenen HTTP-Client (z. B. für Tests).
  MemosApi.withClient(String url, String token, http.Client client)
    : this._(url, token, true, client);

  MemosApi._(String url, this.token, bool allowHttp, this._client)
    : base = normalizeBaseUrl(url, allowHttp: allowHttp) {
    LogService.log('MemosApi: Eingabe-URL="$url" -> verwendet="$base"');
  }

  /// Erstellt einen HTTP-Client, der Zertifikatsfehler bewusst ignoriert.
  /// Nur für ausdrücklich aktivierte Sonderfälle verwenden.
  static http.Client _createInsecureClient() {
    final httpClient = HttpClient();
    httpClient.badCertificateCallback = (
      X509Certificate certificate,
      String host,
      int port,
    ) => true;
    return IOClient(httpClient);
  }

  /// Vereinheitlicht die Serveradresse und prüft Schema sowie HTTP-Freigabe.
  static String normalizeBaseUrl(String url, {bool allowHttp = false}) {
    var u = url.replaceAll(RegExp(r'\s+'), '');
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      u = 'https://$u';
    }
    u = u.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(u);
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw FormatException(tr('invalid_server_url'));
    }
    if (uri.scheme == 'http' && !allowHttp) {
      throw FormatException(tr('http_disabled'));
    }
    return u;
  }

  Uri _u(String path, [Map<String, String>? q]) =>
      Uri.parse('$base/api/$path').replace(queryParameters: q);

  Map<String, String> get _h => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };

  Future<void> _dns(String host) async {
    try {
      final addresses = await InternetAddress.lookup(host)
          .timeout(const Duration(seconds: 8));
      await LogService.log(
        '    DNS $host -> ${addresses.map((entry) => entry.address).join(', ')}',
      );
    } catch (e) {
      await LogService.log('    DNS $host FEHLER: $e');
    }
  }

  /// Führt eine authentifizierte HTTP-Anfrage aus und protokolliert ihre Dauer.
  Future<http.Response> _send(String method, Uri uri, {String? body}) async {
    await LogService.log('--> $method $uri');
    if (LogService.enabled) await _dns(uri.host);
    final sw = Stopwatch()..start();
    try {
      final client = _client;
      final response = await switch (method) {
        'GET' =>
          client == null
              ? http.get(uri, headers: _h)
              : client.get(uri, headers: _h),
        'POST' =>
          client == null
              ? http.post(uri, headers: _h, body: body)
              : client.post(uri, headers: _h, body: body),
        'PATCH' =>
          client == null
              ? http.patch(uri, headers: _h, body: body)
              : client.patch(uri, headers: _h, body: body),
        _ =>
          client == null
              ? http.delete(uri, headers: _h)
              : client.delete(uri, headers: _h),
      }.timeout(const Duration(seconds: 60));
      await LogService.log(
        '<-- ${response.statusCode} nach ${sw.elapsedMilliseconds} ms, '
        '${response.bodyBytes.length} Bytes',
      );
      return response;
    } catch (e) {
      await LogService.log(
        '<-- FEHLER nach ${sw.elapsedMilliseconds} ms '
        '(${e.runtimeType}): $e',
      );
      rethrow;
    }
  }

  /// Wandelt nicht erfolgreiche HTTP-Antworten in [MemosApiException] um.
  void _check(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MemosApiException(
        response.statusCode,
        utf8.decode(response.bodyBytes),
      );
    }
  }

}

