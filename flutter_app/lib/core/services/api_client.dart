import 'dart:convert';
import 'dart:io';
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

  static Map<String, dynamic> _decode(http.Response res) {
    final body = res.body.isNotEmpty
        ? (jsonDecode(res.body) as Map<String, dynamic>)
        : <String, dynamic>{};
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return body;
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
    return _decode(res);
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
    return _decode(res);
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
    return _decode(res);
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
    return _decode(res);
  }

  static Future<Map<String, dynamic>> delete(String path) async {
    final res = await http
        .delete(_uri(path), headers: await _headers())
        .timeout(ApiConfig.timeout);
    return _decode(res);
  }

  static Future<Map<String, dynamic>> uploadFile({
    required File file,
    required String entityType,
    required String entityId,
    String category = 'bill',
  }) async {
    final token = await StorageService.getToken();
    final request = http.MultipartRequest('POST', _uri('/uploads'));
    if (token != null) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.fields['entityType'] = entityType;
    request.fields['entityId'] = entityId.toString();
    request.fields['category'] = category;
    request.files.add(await http.MultipartFile.fromPath('file', file.path));

    final streamed = await request.send().timeout(ApiConfig.timeout);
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
