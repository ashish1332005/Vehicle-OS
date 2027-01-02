import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import 'storage_service.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;

  ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class ApiClient {
  static Future<void> Function()? onUnauthorized;
  static bool _handlingUnauthorized = false;

  static Future<Map<String, String>> _headers({bool json = true}) async {
    final token = await StorageService.getToken();
    final headers = <String, String>{};
    if (json) headers['Content-Type'] = 'application/json';
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  static Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse('${ApiConfig.apiRoot}$path');
    if (query == null || query.isEmpty) return base;
    return base.replace(queryParameters: query);
  }

  static Map<String, dynamic> _decode(http.Response res, {String? path}) {
    Map<String, dynamic> body = <String, dynamic>{};
    if (res.body.isNotEmpty) {
      try {
        final parsed = jsonDecode(res.body);
        if (parsed is Map<String, dynamic>) {
          body = parsed;
        } else if (parsed is Map) {
          body = Map<String, dynamic>.from(parsed);
        }
      } catch (_) {
        // Non-JSON response (e.g. Render cold-start / 502 / 503 HTML page)
        if (res.statusCode >= 500) {
          throw ApiException(
            res.statusCode,
            'सर्वर अभी शुरू हो रहा है — कृपया 5 सेकंड बाद दुबारा कोशिश करें (${res.statusCode})',
          );
        }
        throw ApiException(
          res.statusCode,
          'सर्वर से सही जवाब नहीं मिला (${res.statusCode})',
        );
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return body;
    }
    if (res.statusCode == 401 && path != '/auth/login' && path != '/auth/google') {
      if (!_handlingUnauthorized && onUnauthorized != null) {
        _handlingUnauthorized = true;
        Future.microtask(() async {
          try {
            await onUnauthorized?.call();
          } finally {
            _handlingUnauthorized = false;
          }
        });
      }
    }
    throw ApiException(
      res.statusCode,
      body['error']?.toString() ?? 'Request failed (${res.statusCode})',
    );
  }

  static Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? query,
  }) async {
    final res = await http
        .get(_uri(path, query), headers: await _headers())
        .timeout(ApiConfig.timeout);
    return _decode(res, path: path);
  }

  static Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final res = await http
        .post(
          _uri(path),
          headers: await _headers(),
          body: body != null ? jsonEncode(body) : null,
        )
        .timeout(ApiConfig.timeout);
    return _decode(res, path: path);
  }

  static Future<Map<String, dynamic>> put(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final res = await http
        .put(
          _uri(path),
          headers: await _headers(),
          body: body != null ? jsonEncode(body) : null,
        )
        .timeout(ApiConfig.timeout);
    return _decode(res, path: path);
  }

  static Future<Map<String, dynamic>> patch(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final res = await http
        .patch(
          _uri(path),
          headers: await _headers(),
          body: body != null ? jsonEncode(body) : null,
        )
        .timeout(ApiConfig.timeout);
    return _decode(res, path: path);
  }

  static Future<Map<String, dynamic>> delete(String path) async {
    final res = await http
        .delete(_uri(path), headers: await _headers())
        .timeout(ApiConfig.timeout);
    return _decode(res, path: path);
  }

  static Future<Map<String, dynamic>> uploadFile({
    required File file,
    required String entityType,
    required String entityId,
    String category = 'bill',
    String? date,
    String? title,
  }) async {
    final token = await StorageService.getToken();
    final request = http.MultipartRequest('POST', _uri('/uploads'));
    if (token != null) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.fields['entityType'] = entityType;
    request.fields['entityId'] = entityId.toString();
    request.fields['category'] = category;
    if (date != null && date.isNotEmpty) request.fields['date'] = date;
    if (title != null && title.isNotEmpty) request.fields['title'] = title;
    request.files.add(await http.MultipartFile.fromPath('file', file.path));

    final streamed = await request.send().timeout(ApiConfig.timeout);
    final res = await http.Response.fromStream(streamed);
    return _decode(res);
  }

  /// Web & Mobile safe file upload using raw bytes (works on Chrome Desktop PWA + Android!)
  static Future<Map<String, dynamic>> uploadBytes({
    required Uint8List bytes,
    required String filename,
    required String entityType,
    required String entityId,
    String category = 'bill',
    String? date,
    String? title,
  }) async {
    final token = await StorageService.getToken();
    final request = http.MultipartRequest('POST', _uri('/uploads'));
    if (token != null) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.fields['entityType'] = entityType;
    request.fields['entityId'] = entityId.toString();
    request.fields['category'] = category;
    if (date != null && date.isNotEmpty) request.fields['date'] = date;
    if (title != null && title.isNotEmpty) request.fields['title'] = title;
    request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));

    final streamed = await request.send().timeout(ApiConfig.timeout);
    final res = await http.Response.fromStream(streamed);
    return _decode(res);
  }

  static Future<Map<String, dynamic>> parseBillBytes({
    required Uint8List bytes,
    required String filename,
    String mode = 'auto',
  }) async {
    final token = await StorageService.getToken();
    final request = http.MultipartRequest('POST', _uri('/uploads/parse-bill'));
    if (token != null) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.fields['mode'] = mode;
    request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));

    final streamed = await request.send().timeout(const Duration(seconds: 12));
    final res = await http.Response.fromStream(streamed);
    return _decode(res);
  }

  static Future<Map<String, dynamic>> parseBillImage({
    required File file,
    String mode = 'auto',
  }) async {
    final token = await StorageService.getToken();
    final request = http.MultipartRequest('POST', _uri('/uploads/parse-bill'));
    if (token != null) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.fields['mode'] = mode;
    request.files.add(await http.MultipartFile.fromPath('file', file.path));

    final streamed = await request.send().timeout(const Duration(seconds: 12));
    final res = await http.Response.fromStream(streamed);
    return _decode(res);
  }
}
