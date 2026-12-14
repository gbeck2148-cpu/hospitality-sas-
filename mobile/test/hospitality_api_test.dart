import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/data/mobile_storage.dart';

void main() {
  test('the default API base is the Railway production API', () {
    expect(
      HospitalityApi.defaultBaseUrl,
      'https://intimr.up.railway.app/api/v1',
    );
  });

  test('backend health check uses the root health endpoint', () async {
    http.Request? captured;
    final api = HospitalityApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'status': 'ok', 'database': 'reachable'}),
          200,
        );
      }),
    );

    await api.checkHealth();

    expect(captured!.method, 'GET');
    expect(captured!.url.host, 'intimr.up.railway.app');
    expect(captured!.url.path, '/health');
    expect(captured!.headers['Accept'], 'application/json');
    expect(captured!.headers.containsKey('Authorization'), isFalse);
  });

  test('backend health check fails when the database is unavailable', () async {
    final api = HospitalityApi(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'status': 'unhealthy', 'database': 'unreachable'}),
          503,
          reasonPhrase: 'Service Unavailable',
        ),
      ),
    );

    await expectLater(
      api.checkHealth(),
      throwsA(
        isA<ApiFailure>()
            .having((error) => error.statusCode, 'statusCode', 503)
            .having((error) => error.message, 'message', 'Service Unavailable'),
      ),
    );
  });

  test(
    'customer requests resolve tenant through the query parameter',
    () async {
      http.Request? captured;
      final api = HospitalityApi(
        client: MockClient((request) async {
          captured = request;
          return http.Response('{}', 200);
        }),
      );

      await api.postJson(
        'storefront/orders',
        principal: ApiPrincipal.customer,
        tenant: 'harbor-house',
        body: const {},
        authenticated: false,
      );

      expect(captured!.url.queryParameters['tenant'], 'harbor-house');
      expect(captured!.headers.containsKey('X-Tenant-ID'), isFalse);
    },
  );

  test(
    'tenant requests include tenant header without customer query',
    () async {
      http.Request? captured;
      final api = HospitalityApi(
        client: MockClient((request) async {
          captured = request;
          return http.Response('{}', 200);
        }),
      );

      await api.postJson(
        'orders',
        principal: ApiPrincipal.tenant,
        tenant: 'harbor-house',
        body: const {},
        authenticated: false,
      );

      expect(captured!.headers['X-Tenant-ID'], 'harbor-house');
      expect(captured!.url.queryParameters.containsKey('tenant'), isFalse);
    },
  );

  test('rider requests use their token without tenant scope', () async {
    http.Request? captured;
    final api = HospitalityApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{}', 200);
      }),
      storage: MobileStorage.inMemory(),
    );
    await api.saveTokens(ApiPrincipal.rider, '', {'token': 'rider-token'});

    await api.getJson(
      'riders/dashboard',
      principal: ApiPrincipal.rider,
      tenant: '',
    );

    expect(captured!.headers['Authorization'], 'Bearer rider-token');
    expect(captured!.headers.containsKey('X-Tenant-ID'), isFalse);
    expect(captured!.url.queryParameters.containsKey('tenant'), isFalse);
  });

  test('rider sessions are not refreshed through storefront auth', () async {
    final requestUris = <Uri>[];
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(
      client: MockClient((request) async {
        requestUris.add(request.url);
        return http.Response('Unauthorized', 401);
      }),
      storage: storage,
    );
    await api.saveTokens(ApiPrincipal.rider, '', {
      'token': 'rider-token',
      'refreshToken': 'rider-refresh-token',
    });

    await expectLater(
      api.getJson(
        'riders/dashboard',
        principal: ApiPrincipal.rider,
        tenant: '',
      ),
      throwsA(isA<ApiFailure>()),
    );

    expect(requestUris, hasLength(1));
    expect(requestUris.single.path, isNot(contains('refresh')));
    expect(await api.accessToken(ApiPrincipal.rider, ''), isNull);
  });

  test('public portal requests can send scoped session headers', () async {
    http.Request? captured;
    final api = HospitalityApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{}', 200);
      }),
    );

    await api.getJson(
      'meal-portal/preferences',
      principal: ApiPrincipal.tenant,
      tenant: '',
      authenticated: false,
      query: const {'token': 'link-token'},
      extraHeaders: const {'X-Meal-Portal-Token': 'session-token'},
    );

    expect(captured!.headers['X-Meal-Portal-Token'], 'session-token');
    expect(captured!.headers.containsKey('X-Tenant-ID'), isFalse);
    expect(captured!.headers.containsKey('Authorization'), isFalse);
  });

  test('PUT requests can send collection payloads', () async {
    http.Request? captured;
    final api = HospitalityApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response('', 204);
      }),
    );

    await api.putJsonList(
      'user-access/role-permissions/FrontDesk',
      principal: ApiPrincipal.tenant,
      tenant: 'harbor-house',
      body: const [
        {
          'controller': 'Orders',
          'action': 'List',
          'httpMethod': 'GET',
          'allowed': true,
        },
      ],
      authenticated: false,
    );

    expect(captured!.method, 'PUT');
    expect(captured!.headers['X-Tenant-ID'], 'harbor-house');
    expect(jsonDecode(captured!.body), [
      {
        'controller': 'Orders',
        'action': 'List',
        'httpMethod': 'GET',
        'allowed': true,
      },
    ]);
  });

  test('PATCH requests preserve the tenant scope and JSON body', () async {
    http.Request? captured;
    final api = HospitalityApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response('', 204);
      }),
    );

    await api.patchJson(
      'finance/accounts/11111111-1111-4111-8111-111111111111/active',
      principal: ApiPrincipal.tenant,
      tenant: 'harbor-house',
      body: const {'isActive': false},
      authenticated: false,
    );

    expect(captured!.method, 'PATCH');
    expect(captured!.headers['X-Tenant-ID'], 'harbor-house');
    expect(jsonDecode(captured!.body), {'isActive': false});
  });

  test('404 and 403 responses become actionable API failures', () async {
    final api = HospitalityApi(
      client: MockClient((request) async {
        return request.url.path.contains('missing')
            ? http.Response('', 404)
            : http.Response('', 403);
      }),
    );

    await expectLater(
      api.getJson(
        'missing',
        principal: ApiPrincipal.tenant,
        tenant: 'harbor-house',
        authenticated: false,
      ),
      throwsA(
        isA<ApiFailure>().having(
          (failure) => failure.message,
          'message',
          'This feature is not available for the selected tenant or current plan.',
        ),
      ),
    );
    await expectLater(
      api.getJson(
        'forbidden',
        principal: ApiPrincipal.tenant,
        tenant: 'harbor-house',
        authenticated: false,
      ),
      throwsA(
        isA<ApiFailure>().having(
          (failure) => failure.message,
          'message',
          'You do not have permission to use this feature.',
        ),
      ),
    );
  });

  test('binary downloads preserve tenant scope and raw bytes', () async {
    http.Request? captured;
    final api = HospitalityApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response.bytes(
          Uint8List.fromList([37, 80, 68, 70]),
          200,
          headers: {'content-type': 'application/pdf'},
        );
      }),
    );

    final bytes = await api.getBytes(
      'payroll/payslips/123/pdf',
      principal: ApiPrincipal.tenant,
      tenant: 'harbor-house',
      authenticated: false,
    );

    expect(captured!.method, 'GET');
    expect(captured!.headers['X-Tenant-ID'], 'harbor-house');
    expect(bytes, Uint8List.fromList([37, 80, 68, 70]));
  });

  test(
    'multipart uploads preserve tenant scope and the file content type',
    () async {
      final client = _CapturingClient();
      final api = HospitalityApi(client: client);

      await api.postMultipart(
        'auth/me/photo',
        principal: ApiPrincipal.tenant,
        tenant: 'harbor-house',
        bytes: Uint8List.fromList([1, 2, 3]),
        filename: 'profile.png',
        contentType: 'image/png',
        authenticated: false,
      );

      final request = client.capturedRequest as http.MultipartRequest;
      expect(request.method, 'POST');
      expect(request.headers['X-Tenant-ID'], 'harbor-house');
      expect(request.files.single.field, 'file');
      expect(request.files.single.filename, 'profile.png');
      expect(request.files.single.contentType.toString(), 'image/png');
    },
  );
}

class _CapturingClient extends http.BaseClient {
  late http.BaseRequest capturedRequest;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    capturedRequest = request;
    return http.StreamedResponse(
      Stream.value(
        utf8.encode('{"profilePhotoUrl":"https://example.test/photo.png"}'),
      ),
      200,
    );
  }
}
