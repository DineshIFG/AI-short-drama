import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'server_connection.dart';

class ApiException implements Exception {
  final int? statusCode;
  final String message;

  const ApiException(this.message, {this.statusCode});

  bool get isAuth => statusCode == 401;
  bool get isOffline => statusCode == null;

  @override
  String toString() => message;
}

/// JSON client for the studio server on your PC. The connection can change at runtime (pairing).
class ApiClient {
  final http.Client _http;
  ServerConnection? _connection;

  ApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  ServerConnection? get connection => _connection;
  set connection(ServerConnection? c) => _connection = c;

  ServerConnection get _conn {
    final c = _connection;
    if (c == null) throw const ApiException('Not connected to a studio server');
    return c;
  }

  Map<String, String> get _authHeaders => {
        if (_conn.token.isNotEmpty) 'authorization': 'Bearer ${_conn.token}',
      };

  Uri _uri(String path) => Uri.parse('${_conn.baseUrl}$path');

  /// Absolute URL for a "/media/..." path, with the token so Image.network / video players can load it.
  String mediaUrl(String relative) {
    if (relative.startsWith('file://')) return relative; // phone mode: a file on this phone
    final c = _connection;
    if (c == null) return relative;
    final uri = Uri.parse(relative.startsWith('http') ? relative : '${c.baseUrl}$relative');
    if (c.token.isEmpty) return uri.toString();
    return uri.replace(queryParameters: {...uri.queryParameters, 'token': c.token}).toString();
  }

  Future<dynamic> get(String path, {Duration timeout = const Duration(seconds: 20)}) =>
      _send(() => _http.get(_uri(path), headers: _authHeaders), timeout);

  Future<dynamic> post(String path, [Map<String, dynamic>? body]) => _send(
        () => _http.post(
          _uri(path),
          headers: {..._authHeaders, 'content-type': 'application/json'},
          body: jsonEncode(body ?? const {}),
        ),
        const Duration(seconds: 30),
      );

  Future<dynamic> patch(String path, Map<String, dynamic> body) => _send(
        () => _http.patch(
          _uri(path),
          headers: {..._authHeaders, 'content-type': 'application/json'},
          body: jsonEncode(body),
        ),
        const Duration(seconds: 30),
      );

  Future<dynamic> delete(String path) =>
      _send(() => _http.delete(_uri(path), headers: _authHeaders), const Duration(seconds: 30));

  /// Multipart upload of a file on the phone (streamed from disk, so big clips are fine). Form field "file".
  Future<dynamic> upload(String path, String filePath, {String? filename}) => _send(() async {
        final request = http.MultipartRequest('POST', _uri(path))
          ..headers.addAll(_authHeaders)
          ..files.add(await http.MultipartFile.fromPath('file', filePath, filename: filename));
        return http.Response.fromStream(await _http.send(request));
      }, const Duration(minutes: 10));

  /// Download a media file to [target] (for sharing / saving to Photos).
  Future<File> download(String relativeUrl, File target) async {
    final req = http.Request('GET', Uri.parse(mediaUrl(relativeUrl)));
    final res = await _http.send(req).timeout(const Duration(minutes: 5));
    if (res.statusCode >= 400) throw ApiException('Download failed (HTTP ${res.statusCode})', statusCode: res.statusCode);
    final sink = target.openWrite();
    await res.stream.pipe(sink);
    return target;
  }

  Future<dynamic> _send(Future<http.Response> Function() call, Duration timeout) async {
    http.Response res;
    try {
      res = await call().timeout(timeout);
    } on TimeoutException {
      throw ApiException('The studio on ${_connection?.hostLabel ?? 'your PC'} did not answer in time.');
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException(
        'Cannot reach the studio at ${_connection?.hostLabel ?? '?'}. '
        'Check that start-studio.bat is running on your PC and the phone is on the same Wi-Fi.',
      );
    }
    dynamic data;
    if (res.body.isNotEmpty) {
      try {
        data = jsonDecode(res.body);
      } catch (_) {
        data = res.body;
      }
    }
    if (res.statusCode >= 400) {
      final msg = data is Map && data['error'] != null ? data['error'].toString() : 'HTTP ${res.statusCode}';
      throw ApiException(msg, statusCode: res.statusCode);
    }
    return data;
  }
}
