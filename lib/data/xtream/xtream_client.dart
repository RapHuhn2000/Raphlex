import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart';

import '../../core/utils/json_parse.dart';
import 'xtream_models.dart';

/// Fehler bei der Kommunikation mit einem Xtream-Server.
class XtreamException implements Exception {
  const XtreamException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

/// HTTP-Client für die Xtream-Codes-API (`player_api.php`).
///
/// Große Listen (VOD/Serien mit 50.000+ Einträgen) werden von dio im
/// Hintergrund-Isolate dekodiert, die UI bleibt flüssig.
class XtreamClient {
  XtreamClient(this.credentials, {Dio? dio}) : _dio = dio ?? createDio();

  final XtreamCredentials credentials;
  final Dio _dio;

  /// Viele Panels blockieren unbekannte User-Agents; okhttp ist der
  /// Standard der verbreiteten Android-Player und wird praktisch überall
  /// akzeptiert.
  static const userAgent = 'okhttp/4.12.0';

  static Dio createDio() => Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(minutes: 3),
          sendTimeout: const Duration(seconds: 15),
          headers: {HttpHeaders.userAgentHeader: userAgent},
          responseType: ResponseType.json,
          followRedirects: true,
          maxRedirects: 5,
        ),
      );

  String get _apiUrl => '${credentials.baseUrl}/player_api.php';

  Future<Object?> _get(Map<String, Object?> params) async {
    try {
      final response = await _dio.get<Object?>(
        _apiUrl,
        queryParameters: {
          'username': credentials.username,
          'password': credentials.password,
          ...params,
        },
      );
      final data = response.data;
      // Manche Server liefern JSON mit falschem Content-Type als String.
      if (data is String) {
        final body = data.trim();
        if (body.isEmpty) return null;
        try {
          return body.length > 50 * 1024
              ? await Isolate.run(() => jsonDecode(body))
              : jsonDecode(body);
        } on FormatException catch (e) {
          throw XtreamException('Ungültige Antwort vom Server', cause: e);
        }
      }
      return data;
    } on DioException catch (e) {
      throw XtreamException(_describe(e), cause: e);
    }
  }

  static String _describe(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return 'Zeitüberschreitung – Server antwortet nicht.';
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode;
        if (code == 401 || code == 403) {
          return 'Zugang verweigert (HTTP $code). Benutzername/Passwort prüfen.';
        }
        if (code == 404) return 'player_api.php nicht gefunden (HTTP 404).';
        return 'Serverfehler (HTTP $code).';
      case DioExceptionType.connectionError:
        return 'Keine Verbindung zum Server.';
      case DioExceptionType.badCertificate:
        return 'Ungültiges SSL-Zertifikat.';
      case DioExceptionType.cancel:
        return 'Abgebrochen.';
      case DioExceptionType.unknown:
        return 'Netzwerkfehler: ${e.message ?? e.error}';
    }
  }

  // ---------------------------------------------------------------- Account

  Future<XtreamAccountInfo> authenticate() async {
    final data = asMap(await _get(const {}));
    if (data.isEmpty || !data.containsKey('user_info')) {
      throw const XtreamException(
          'Keine Xtream-Antwort. Ist die Server-URL korrekt?');
    }
    final info = XtreamAccountInfo.fromJson(data);
    if (!info.authenticated) {
      throw XtreamException(
          info.message ?? 'Anmeldung fehlgeschlagen. Zugangsdaten prüfen.');
    }
    return info;
  }

  // ------------------------------------------------------------- Kategorien

  Future<List<XtreamCategory>> _categories(String action) async {
    final data = await _get({'action': action});
    return [
      for (final c in asList(data)) XtreamCategory.fromJson(asMap(c)),
    ];
  }

  Future<List<XtreamCategory>> getLiveCategories() =>
      _categories('get_live_categories');
  Future<List<XtreamCategory>> getVodCategories() =>
      _categories('get_vod_categories');
  Future<List<XtreamCategory>> getSeriesCategories() =>
      _categories('get_series_categories');

  // ---------------------------------------------------------------- Inhalte

  Future<List<XtreamLiveStream>> getLiveStreams() async {
    final data = await _get({'action': 'get_live_streams'});
    return asList(data)
        .map((e) => XtreamLiveStream.tryParse(asMap(e)))
        .whereType<XtreamLiveStream>()
        .toList();
  }

  Future<List<XtreamVodStream>> getVodStreams() async {
    final data = await _get({'action': 'get_vod_streams'});
    return asList(data)
        .map((e) => XtreamVodStream.tryParse(asMap(e)))
        .whereType<XtreamVodStream>()
        .toList();
  }

  Future<List<XtreamSeries>> getSeries() async {
    final data = await _get({'action': 'get_series'});
    return asList(data)
        .map((e) => XtreamSeries.tryParse(asMap(e)))
        .whereType<XtreamSeries>()
        .toList();
  }

  Future<XtreamVodInfo> getVodInfo(int vodId) async {
    final data = await _get({'action': 'get_vod_info', 'vod_id': vodId});
    return XtreamVodInfo.fromJson(asMap(data));
  }

  Future<XtreamSeriesInfo> getSeriesInfo(int seriesId) async {
    final data =
        await _get({'action': 'get_series_info', 'series_id': seriesId});
    return XtreamSeriesInfo.fromJson(asMap(data));
  }

  // -------------------------------------------------------------------- EPG

  Future<List<XtreamEpgEntry>> getShortEpg(int streamId, {int limit = 4}) async {
    final data = await _get({
      'action': 'get_short_epg',
      'stream_id': streamId,
      'limit': limit,
    });
    return asList(asMap(data)['epg_listings'])
        .map((e) => XtreamEpgEntry.tryParse(asMap(e)))
        .whereType<XtreamEpgEntry>()
        .toList();
  }

  /// Lädt das komplette XMLTV in [target] (kann >100 MB groß sein).
  Future<void> downloadXmltv(File target, {CancelToken? cancelToken}) async {
    try {
      await _dio.download(
        credentials.xmltvUrl,
        target.path,
        cancelToken: cancelToken,
        options: Options(receiveTimeout: const Duration(minutes: 10)),
      );
    } on DioException catch (e) {
      throw XtreamException('EPG-Download fehlgeschlagen: ${_describe(e)}',
          cause: e);
    }
  }
}
