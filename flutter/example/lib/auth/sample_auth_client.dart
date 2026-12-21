import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../config.dart';

class AuthException implements Exception {
  AuthException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Workspace {
  Workspace(this.tenantId, this.name);
  final String tenantId;
  final String name;
}

/// Result of a login step: either a finished session, or a request for a TOTP code.
class LoginResult {
  LoginResult({this.mfaToken, this.workspaces = const []});
  final String? mfaToken;
  final List<Workspace> workspaces;
  bool get mfaRequired => mfaToken != null;
}

class SampleAuthClient {
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  final String _deviceId = 'example-${Random.secure().nextInt(1 << 32)}';
  String? _platformToken;
  String? _tenantToken;

  Future<LoginResult> login(String identifier, String password) async {
    final json = await _request(
      'POST',
      '${ExampleConfig.authBaseUrl}/api/auth/login',
      body: {'identifier': identifier, 'password': password},
      native: true,
    );
    return _result(json);
  }

  Future<LoginResult> verifyTotp(String code, String mfaToken) async {
    final json = await _request(
      'POST',
      '${ExampleConfig.authBaseUrl}/api/auth/login/verify-totp',
      body: {'mfaToken': mfaToken, 'code': code},
      native: true,
    );
    return _result(json);
  }

  /// Exchanges the platform session for a workspace token; returns the token to pass to
  /// `CallClient.setAuthToken`.
  Future<String> enterWorkspace(Workspace workspace) async {
    final json = await _request(
      'POST',
      '${ExampleConfig.authBaseUrl}/api/auth/tenant-session',
      body: {'tenantId': workspace.tenantId},
      token: _platformToken,
    );
    final token = _str(json is Map ? json['accessToken'] : null);
    if (token == null || token.isEmpty) {
      throw AuthException('tenant-session returned no accessToken');
    }
    return _tenantToken = token;
  }

  void signOut() {
    _platformToken = null;
    _tenantToken = null;
  }

  String? get tenantToken => _tenantToken;

  LoginResult _result(Object? json) {
    if (json is! Map) throw AuthException('Unexpected login response');
    if (json['mfaRequired'] == true) {
      return LoginResult(mfaToken: _str(json['mfaToken']));
    }
    final token = _str(json['accessToken']);
    if (token == null || token.isEmpty) {
      throw AuthException('Login succeeded but returned no accessToken');
    }
    _platformToken = token;
    final memberships = json['tenantMemberships'];
    final workspaces = <Workspace>[];
    if (memberships is List) {
      for (final m in memberships.whereType<Map>()) {
        final id = _str(m['tenantId']) ?? '';
        if (id.isEmpty) continue;
        workspaces.add(
          Workspace(id, _str(m['tenantName']) ?? _str(m['name']) ?? id),
        );
      }
    }
    return LoginResult(workspaces: workspaces);
  }

  Future<Object?> _request(
    String method,
    String url, {
    Map<String, Object?>? body,
    String? token,
    bool native = false,
  }) async {
    final Uri uri;
    try {
      uri = Uri.parse(url);
    } on FormatException {
      throw AuthException('Invalid URL in .env.json');
    }
    if (uri.scheme != 'https') {
      throw AuthException('Only https URLs are allowed');
    }
    try {
      final req = await _http.openUrl(method, uri);
      req.headers.set('Accept', 'application/json');
      req.headers.set('X-Device-Id', _deviceId);
      if (native) req.headers.set('X-Client-Transport', 'native');
      if (token != null && token.isNotEmpty) {
        req.headers.set('Authorization', 'Bearer $token');
      }
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await res.transform(utf8.decoder).join();
      final type = res.headers.contentType?.mimeType ?? '';
      if (text.isNotEmpty && type != 'application/json') {
        throw AuthException('HTTP ${res.statusCode}, not JSON (wrong host?)');
      }
      final Object? json = text.isEmpty ? null : jsonDecode(text);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final err = json is Map ? json['error'] : null;
        final code = err is Map
            ? (_str(err['subCode']) ?? _str(err['code']) ?? 'UNKNOWN')
            : 'UNKNOWN';
        throw AuthException('HTTP ${res.statusCode} - $code');
      }
      return json;
    } on AuthException {
      rethrow;
    } on SocketException catch (e) {
      throw AuthException('Network error: ${e.message}');
    } on HandshakeException {
      throw AuthException('TLS handshake failed');
    } on FormatException {
      throw AuthException('Response was not valid JSON');
    } on Exception catch (e) {
      throw AuthException('Request failed: ${e.runtimeType}');
    }
  }

  static String? _str(Object? v) => v is String ? v : (v is num ? '$v' : null);
}
