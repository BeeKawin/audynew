import 'dart:convert';

import 'package:http/http.dart' as http;

import '../features/social_chat/chat_service.dart';
import 'auth_service.dart';

class WebAdminRequestException implements Exception {
  const WebAdminRequestException(this.status);

  final int status;
}

class WebAdminService {
  WebAdminService({String? baseUrl, http.Client? client})
    : _baseUrl = baseUrl ?? ApiConfig.baseUrl,
      _client = client;

  final String _baseUrl;
  final http.Client? _client;

  Future<String> unlock(String password) =>
      _request('unlock', {'password': password}, 'grant');

  Future<String> signIn(String grant, AppMode mode) => _request('sign-in', {
    'grant': grant,
    'mode': switch (mode) {
      AppMode.child => 'student',
      AppMode.caretaker => 'caretaker',
      AppMode.unknown => throw ArgumentError.value(mode),
    },
  }, 'refresh_token');

  Future<String> _request(
    String path,
    Map<String, String> body,
    String responseKey,
  ) async {
    final post = _client?.post ?? http.post;
    final response = await post(
      Uri.parse('$_baseUrl/api/web-admin/$path'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw WebAdminRequestException(response.statusCode);
    }
    final data = jsonDecode(response.body);
    final token = data is Map ? data[responseKey] : null;
    if (token is! String || token.isEmpty) {
      throw const FormatException('Missing demo access response');
    }
    return token;
  }
}
