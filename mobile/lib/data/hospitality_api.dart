import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'mobile_storage.dart';

enum ApiPrincipal { tenant, customer, rider }

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class HospitalityApi {
  HospitalityApi({http.Client? client, MobileStorage? storage})
    : _client = client ?? http.Client(),
      _storage = storage ?? MobileStorage();

  final http.Client _client;
  final MobileStorage _storage;
  final Map<String, Future<bool>> _refreshing = {};

  static const _apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://intimr.up.railway.app/api/v1',
  );

  static String get defaultBaseUrl {
    final configured = _apiBaseUrl.trim();
    final uri = Uri.tryParse(configured);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const ApiFailure(
        'API_BASE_URL must be an absolute HTTP or HTTPS URL without credentials or query values.',
      );
    }
    return configured.replaceFirst(RegExp(r'/+$'), '');
  }

  String get _root => defaultBaseUrl;

  Uri get _healthUri {
    final apiUri = Uri.parse(_root);
    final rootPath = apiUri.path.replaceFirst(
      RegExp(r'/api/v1/?$', caseSensitive: false),
      '',
    );
    return apiUri.replace(
      path: '${rootPath.isEmpty ? '' : rootPath}/health',
      query: null,
      fragment: null,
    );
  }

  Future<void> checkHealth({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final response = await _client
        .get(_healthUri, headers: const {'Accept': 'application/json'})
        .timeout(timeout);
    final payload = _decode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiFailure(
        _errorMessage(payload, response.reasonPhrase, response.statusCode),
        statusCode: response.statusCode,
      );
    }
    if (payload is! Map ||
        payload['status'] != 'ok' ||
        payload['database'] != 'reachable') {
      throw const ApiFailure(
        'The backend health check returned an unexpected response.',
      );
    }
  }

  String _tokenKey(ApiPrincipal principal, String tenant) =>
      'access_${principal.name}_${tenant.toLowerCase()}';

  String _refreshKey(ApiPrincipal principal, String tenant) =>
      'refresh_${principal.name}_${tenant.toLowerCase()}';

  Future<String?> accessToken(ApiPrincipal principal, String tenant) =>
      _storage.read(key: _tokenKey(principal, tenant));

  Future<String?> savedTenant(ApiPrincipal principal) =>
      _storage.read(key: 'last_${principal.name}_tenant');

  Future<void> saveTenant(ApiPrincipal principal, String tenant) => _storage
      .write(key: 'last_${principal.name}_tenant', value: tenant.trim());

  Future<void> clearSavedTenant(ApiPrincipal principal) =>
      _storage.delete(key: 'last_${principal.name}_tenant');

  Future<void> saveTokens(
    ApiPrincipal principal,
    String tenant,
    Map<String, dynamic> response,
  ) async {
    final token = response['token'];
    if (token is! String || token.isEmpty) {
      throw const ApiFailure(
        'The sign-in response did not include an access token.',
      );
    }
    await _storage.write(key: _tokenKey(principal, tenant), value: token);
    final refreshToken = response['refreshToken'];
    if (refreshToken is String && refreshToken.isNotEmpty) {
      await _storage.write(
        key: _refreshKey(principal, tenant),
        value: refreshToken,
      );
    }
  }

  Future<void> clearTokens(ApiPrincipal principal, String tenant) async {
    await _storage.delete(key: _tokenKey(principal, tenant));
    await _storage.delete(key: _refreshKey(principal, tenant));
  }

  Future<dynamic> getJson(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    Map<String, String> query = const {},
    Map<String, String> extraHeaders = const {},
    bool authenticated = true,
  }) => _request(
    path,
    principal: principal,
    tenant: tenant,
    query: query,
    extraHeaders: extraHeaders,
    authenticated: authenticated,
  );

  Future<Uint8List> getBytes(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    Map<String, String> query = const {},
    bool authenticated = true,
  }) => _bytesRequest(
    path,
    principal: principal,
    tenant: tenant,
    query: query,
    authenticated: authenticated,
  );

  Future<dynamic> postJson(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    Map<String, String> query = const {},
    Map<String, String> extraHeaders = const {},
    required Map<String, dynamic> body,
    bool authenticated = true,
  }) => _request(
    path,
    method: 'POST',
    principal: principal,
    tenant: tenant,
    query: query,
    body: body,
    extraHeaders: extraHeaders,
    authenticated: authenticated,
  );

  Future<dynamic> postMultipart(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    required Uint8List bytes,
    required String filename,
    required String contentType,
    Map<String, String> query = const {},
    bool authenticated = true,
  }) => _multipartRequest(
    path,
    principal: principal,
    tenant: tenant,
    bytes: bytes,
    filename: filename,
    contentType: contentType,
    query: query,
    authenticated: authenticated,
  );

  Future<dynamic> postJsonList(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    required List<Map<String, dynamic>> body,
    Map<String, String> query = const {},
    Map<String, String> extraHeaders = const {},
    bool authenticated = true,
  }) => _request(
    path,
    method: 'POST',
    principal: principal,
    tenant: tenant,
    query: query,
    body: body,
    extraHeaders: extraHeaders,
    authenticated: authenticated,
  );

  Future<dynamic> putJson(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    required Map<String, dynamic> body,
    Map<String, String> query = const {},
    Map<String, String> extraHeaders = const {},
    bool authenticated = true,
  }) => _request(
    path,
    method: 'PUT',
    principal: principal,
    tenant: tenant,
    query: query,
    body: body,
    extraHeaders: extraHeaders,
    authenticated: authenticated,
  );

  Future<dynamic> patchJson(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    required Map<String, dynamic> body,
    bool authenticated = true,
    Map<String, String> extraHeaders = const {},
  }) => _request(
    path,
    method: 'PATCH',
    principal: principal,
    tenant: tenant,
    body: body,
    extraHeaders: extraHeaders,
    authenticated: authenticated,
  );

  Future<dynamic> putJsonList(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    required List<Map<String, dynamic>> body,
    bool authenticated = true,
    Map<String, String> extraHeaders = const {},
  }) => _request(
    path,
    method: 'PUT',
    principal: principal,
    tenant: tenant,
    body: body,
    extraHeaders: extraHeaders,
    authenticated: authenticated,
  );

  Future<dynamic> deleteJson(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    Map<String, String> query = const {},
    Map<String, String> extraHeaders = const {},
  }) => _request(
    path,
    method: 'DELETE',
    principal: principal,
    tenant: tenant,
    query: query,
    extraHeaders: extraHeaders,
  );

  Future<List<Map<String, dynamic>>> getRows(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    Map<String, String> query = const {},
    Map<String, String> extraHeaders = const {},
  }) async {
    final payload = await getJson(
      path,
      principal: principal,
      tenant: tenant,
      query: query,
      extraHeaders: extraHeaders,
    );
    if (payload is List) {
      return payload.whereType<Map>().map(_stringMap).toList();
    }
    if (payload is Map && payload['items'] is List) {
      return (payload['items'] as List)
          .whereType<Map>()
          .map(_stringMap)
          .toList();
    }
    if (payload is Map && payload.isNotEmpty) return [_stringMap(payload)];
    return [];
  }

  Future<dynamic> _request(
    String path, {
    String method = 'GET',
    required ApiPrincipal principal,
    required String tenant,
    Map<String, String> query = const {},
    Map<String, String> extraHeaders = const {},
    Object? body,
    bool authenticated = true,
    bool retry = true,
  }) async {
    final uri = _uri(path, principal, tenant, query);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (principal == ApiPrincipal.tenant && tenant.isNotEmpty)
        'X-Tenant-ID': tenant,
    }..addAll(extraHeaders);
    if (authenticated) {
      final token = await accessToken(principal, tenant);
      if (token != null) headers['Authorization'] = 'Bearer $token';
    }

    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    final streamed = await _client.send(request);
    final response = await http.Response.fromStream(streamed);

    if (response.statusCode == 401 && authenticated && retry) {
      final refreshed = await _refresh(principal, tenant);
      if (refreshed) {
        return _request(
          path,
          method: method,
          principal: principal,
          tenant: tenant,
          query: query,
          extraHeaders: extraHeaders,
          body: body,
          authenticated: authenticated,
          retry: false,
        );
      }
      await clearTokens(principal, tenant);
      throw const ApiFailure(
        'Your session expired. Sign in again.',
        statusCode: 401,
      );
    }

    final payload = _decode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiFailure(
        _errorMessage(payload, response.reasonPhrase, response.statusCode),
        statusCode: response.statusCode,
      );
    }
    return payload;
  }

  Future<Uint8List> _bytesRequest(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    Map<String, String> query = const {},
    bool retry = true,
    bool authenticated = true,
  }) async {
    final uri = _uri(path, principal, tenant, query);
    final headers = <String, String>{
      'Accept': '*/*',
      if (principal == ApiPrincipal.tenant && tenant.isNotEmpty)
        'X-Tenant-ID': tenant,
    };
    if (authenticated) {
      final token = await accessToken(principal, tenant);
      if (token != null) headers['Authorization'] = 'Bearer $token';
    }

    final response = await _client.get(uri, headers: headers);
    if (response.statusCode == 401 && authenticated && retry) {
      final refreshed = await _refresh(principal, tenant);
      if (refreshed) {
        return _bytesRequest(
          path,
          principal: principal,
          tenant: tenant,
          query: query,
          retry: false,
          authenticated: authenticated,
        );
      }
      await clearTokens(principal, tenant);
      throw const ApiFailure(
        'Your session expired. Sign in again.',
        statusCode: 401,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'The file could not be downloaded.';
      try {
        final payload = _decode(
          utf8.decode(response.bodyBytes, allowMalformed: true),
        );
        message = _errorMessage(
          payload,
          response.reasonPhrase,
          response.statusCode,
        );
      } catch (_) {}
      throw ApiFailure(message, statusCode: response.statusCode);
    }
    return response.bodyBytes;
  }

  Future<dynamic> _multipartRequest(
    String path, {
    required ApiPrincipal principal,
    required String tenant,
    required Uint8List bytes,
    required String filename,
    required String contentType,
    Map<String, String> query = const {},
    bool authenticated = true,
    bool retry = true,
  }) async {
    final request =
        http.MultipartRequest('POST', _uri(path, principal, tenant, query))
          ..headers['Accept'] = 'application/json'
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: filename,
              contentType: MediaType.parse(contentType),
            ),
          );
    if (principal == ApiPrincipal.tenant && tenant.isNotEmpty) {
      request.headers['X-Tenant-ID'] = tenant;
    }
    if (authenticated) {
      final token = await accessToken(principal, tenant);
      if (token != null) request.headers['Authorization'] = 'Bearer $token';
    }

    final streamed = await _client.send(request);
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401 && authenticated && retry) {
      final refreshed = await _refresh(principal, tenant);
      if (refreshed) {
        return _multipartRequest(
          path,
          principal: principal,
          tenant: tenant,
          bytes: bytes,
          filename: filename,
          contentType: contentType,
          query: query,
          authenticated: authenticated,
          retry: false,
        );
      }
      await clearTokens(principal, tenant);
      throw const ApiFailure(
        'Your session expired. Sign in again.',
        statusCode: 401,
      );
    }

    final payload = _decode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiFailure(
        _errorMessage(payload, response.reasonPhrase, response.statusCode),
        statusCode: response.statusCode,
      );
    }
    return payload;
  }

  Uri _uri(
    String path,
    ApiPrincipal principal,
    String tenant,
    Map<String, String> query,
  ) {
    final parsed = Uri.parse('$_root/${path.replaceFirst(RegExp(r'^/+'), '')}');
    final parameters = <String, String>{...parsed.queryParameters, ...query};
    if (principal == ApiPrincipal.customer && tenant.isNotEmpty) {
      parameters['tenant'] = tenant;
    }
    return parsed.replace(
      queryParameters: parameters.isEmpty ? null : parameters,
    );
  }

  Future<bool> _refresh(ApiPrincipal principal, String tenant) async {
    final key = _tokenKey(principal, tenant);
    final inFlight = _refreshing[key];
    if (inFlight != null) return inFlight;
    final future = _performRefresh(principal, tenant);
    _refreshing[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_refreshing[key], future)) _refreshing.remove(key);
    }
  }

  Future<bool> _performRefresh(ApiPrincipal principal, String tenant) async {
    if (principal == ApiPrincipal.rider) return false;
    final refreshToken = await _storage.read(
      key: _refreshKey(principal, tenant),
    );
    if (refreshToken == null || refreshToken.isEmpty) return false;
    final path = principal == ApiPrincipal.tenant
        ? 'auth/refresh'
        : 'storefront/auth/refresh';
    final response = await _client.post(
      _uri(path, principal, tenant, const {}),
      headers: const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'refreshToken': refreshToken}),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) return false;
    final payload = _decode(response.body);
    if (payload is! Map<String, dynamic> || payload['token'] is! String) {
      throw const ApiFailure(
        'The refresh endpoint returned an invalid response.',
      );
    }
    await saveTokens(principal, tenant, payload);
    return true;
  }

  dynamic _decode(String body) {
    if (body.trim().isEmpty) return null;
    try {
      return jsonDecode(body);
    } on FormatException {
      return body;
    }
  }

  String _errorMessage(dynamic payload, String? reason, int statusCode) {
    if (payload is Map) {
      for (final key in ['error', 'message', 'title']) {
        final value = payload[key];
        if (value is String && value.trim().isNotEmpty) return value;
      }
    }
    if (payload is String && payload.trim().isNotEmpty) return payload;
    if (statusCode == 404) {
      return 'This feature is not available for the selected tenant or current plan.';
    }
    if (statusCode == 403) {
      return 'You do not have permission to use this feature.';
    }
    if (statusCode == 409) {
      return 'The request conflicts with the current record or workflow state.';
    }
    return reason?.isNotEmpty == true
        ? reason!
        : 'Request failed (HTTP $statusCode).';
  }

  Map<String, dynamic> _stringMap(Map value) =>
      value.map((key, value) => MapEntry(key.toString(), value));
}
