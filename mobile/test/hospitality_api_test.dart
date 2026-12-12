import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/hospitality_api.dart';

void main() {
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
