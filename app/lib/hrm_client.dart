import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class HrmException implements Exception {
  HrmException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => statusCode == null
      ? 'HrmException: $message'
      : 'HrmException($statusCode): $message';
}

class HrmClient {
  HrmClient({
    required this.baseUri,
    required this.username,
    required this.password,
  });

  final Uri baseUri;
  final String username;
  final String password;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20);
  final Map<String, String> _cookies = {};
  bool _authenticated = false;

  Future<void> login() async {
    _cookies.clear();
    final response = await _sendRaw(
      'POST',
      '/user/login',
      form: {'UserName': username, 'Password': password},
      allowAnonymous: true,
    );
    await response.drain<void>();
    _rememberCookies(response);
    _authenticated = _cookies.containsKey('.AspNetCore.Cookies');
    if (!_authenticated) {
      throw HrmException(
        'Could not sign in to HRM. Check HRM_USERNAME and HRM_PASSWORD.',
        statusCode: response.statusCode,
      );
    }
  }

  Future<dynamic> getJson(String path, {Map<String, String>? query}) {
    return _requestJson('GET', path, query: query);
  }

  Future<dynamic> postJson(
    String path, {
    Map<String, String>? form,
    Map<String, String>? query,
  }) {
    return _requestJson('POST', path, form: form, query: query);
  }

  Future<List<int>> getBytes(String path) async {
    await _ensureLogin();
    var response = await _sendRaw('GET', path);
    if (_isLoginRedirect(response)) {
      await response.drain<void>();
      await login();
      response = await _sendRaw('GET', path);
    }
    _rememberCookies(response);
    final body = await _readBytes(response);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HrmException(
        'Asset request failed',
        statusCode: response.statusCode,
      );
    }
    return body;
  }

  Future<dynamic> _requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, String>? form,
  }) async {
    await _ensureLogin();
    var response = await _sendRaw(method, path, query: query, form: form);
    if (_isLoginRedirect(response)) {
      await response.drain<void>();
      await login();
      response = await _sendRaw(method, path, query: query, form: form);
    }
    _rememberCookies(response);
    final text = utf8.decode(await _readBytes(response));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HrmException(text, statusCode: response.statusCode);
    }
    return _decodeWrapped(text);
  }

  Future<void> _ensureLogin() async {
    if (!_authenticated) {
      await login();
    }
  }

  Future<HttpClientResponse> _sendRaw(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, String>? form,
    bool allowAnonymous = false,
  }) async {
    final uri = _buildUri(path, query);
    final request = await _http.openUrl(method, uri);
    request.followRedirects = false;
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/json, text/html;q=0.8',
    );
    request.headers.set(HttpHeaders.userAgentHeader, 'iCampus-Dart/1.0');
    if (!allowAnonymous && _cookies.isNotEmpty) {
      request.headers.set(
        HttpHeaders.cookieHeader,
        _cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
      );
    }
    if (form != null) {
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'utf-8',
      );
      request.write(_encodeForm(form));
    }
    return request.close();
  }

  Uri _buildUri(String path, Map<String, String>? query) {
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    final uri = baseUri.resolve(cleanPath);
    if (query == null || query.isEmpty) return uri;
    final filteredQuery = Map<String, String>.from(query)
      ..removeWhere((_, value) => value.isEmpty);
    return uri.replace(
      queryParameters: {...uri.queryParameters, ...filteredQuery},
    );
  }

  String _encodeForm(Map<String, String> form) {
    return form.entries
        .map(
          (entry) =>
              '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
        )
        .join('&');
  }

  bool _isLoginRedirect(HttpClientResponse response) {
    if (response.statusCode != HttpStatus.found &&
        response.statusCode != HttpStatus.movedTemporarily &&
        response.statusCode != HttpStatus.seeOther) {
      return false;
    }
    final location = response.headers.value(HttpHeaders.locationHeader) ?? '';
    return location.contains('/user/login');
  }

  void _rememberCookies(HttpClientResponse response) {
    for (final cookie in response.cookies) {
      _cookies[cookie.name] = cookie.value;
    }
  }

  Future<List<int>> _readBytes(HttpClientResponse response) async {
    final builder = BytesBuilder();
    await for (final chunk in response) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  dynamic _decodeWrapped(String text) {
    final decoded = jsonDecode(text);
    if (decoded is! Map || !decoded.containsKey('Response')) {
      return decoded;
    }
    if (decoded['HasError'] == true) {
      throw HrmException(
        decoded['Message']?.toString() ?? 'HRM returned an error.',
      );
    }
    final response = decoded['Response'];
    if (response == null) return null;
    if (response is! String) return response;
    final trimmed = response.trim();
    if (trimmed.isEmpty) return null;
    try {
      return jsonDecode(trimmed);
    } on FormatException {
      return response;
    }
  }
}
