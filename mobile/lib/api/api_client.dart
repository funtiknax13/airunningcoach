import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final int statusCode;
  final String message;
  final dynamic detail;
  ApiException(this.statusCode, this.message, [this.detail]);
  @override
  String toString() => message;
}

/// Same backend and contracts as the PWA. No model keys live on the device.
class ApiClient {
  ApiClient({
    this.baseUrl = const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'https://airunningcoach.pro/api',
    ),
    http.Client? transport,
  }) : _http = transport ?? http.Client();
  final String baseUrl;
  final http.Client _http;
  String? _token;
  void Function()? onUnauthorized;
  void setToken(String? token) => _token = token;
  Uri uri(String path) => Uri.parse('$baseUrl$path');
  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (_token != null) 'Authorization': 'Bearer $_token',
  };
  dynamic _decode(http.Response response, String? requestToken) {
    dynamic body;
    try {
      body = response.body.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      body = null;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    final detail = body is Map ? body['detail'] : null;
    final message = detail is String
        ? detail
        : detail is Map && detail['message'] is String
        ? detail['message'] as String
        : 'Ошибка сервера (${response.statusCode})';
    if (response.statusCode == 401 &&
        requestToken != null &&
        requestToken == _token) {
      onUnauthorized?.call();
    }
    throw ApiException(response.statusCode, message, detail);
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Object? body,
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final requestToken = _token;
    final req = http.Request(method, uri(path));
    req.headers.addAll(_headers);
    if (body != null) req.body = jsonEncode(body);
    final response = await (() async => http.Response.fromStream(
      await _http.send(req),
    ))().timeout(timeout);
    return _decode(response, requestToken);
  }

  Future<dynamic> get(String path) =>
      request(path, timeout: const Duration(seconds: 25));
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) =>
      request(path, method: 'POST', body: body);
  Future<dynamic> patch(String path, Map<String, dynamic> body) =>
      request(path, method: 'PATCH', body: body);
  Future<dynamic> put(String path, [Map<String, dynamic>? body]) =>
      request(path, method: 'PUT', body: body);
  Future<dynamic> delete(String path) => request(path, method: 'DELETE');
  Future<dynamic> upload(String path, String name, Uint8List bytes) async {
    final requestToken = _token;
    final req = http.MultipartRequest('POST', uri(path));
    if (_token != null) req.headers['Authorization'] = 'Bearer $_token';
    req.files.add(http.MultipartFile.fromBytes('file', bytes, filename: name));
    final response = await (() async => http.Response.fromStream(
      await _http.send(req),
    ))().timeout(const Duration(seconds: 120));
    return _decode(response, requestToken);
  }

  void close() => _http.close();
}
