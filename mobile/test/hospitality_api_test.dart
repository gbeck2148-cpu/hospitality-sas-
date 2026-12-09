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
}
