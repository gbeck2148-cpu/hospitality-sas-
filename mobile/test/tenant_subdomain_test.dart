import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/data/mobile_storage.dart';

void main() {
  test('saved tenant casing is preserved in login requests', () async {
    http.Request? captured;
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{}', 200);
      }),
      storage: storage,
    );

    await api.saveTenant(ApiPrincipal.tenant, 'CCP');
    final tenant = await api.savedTenant(ApiPrincipal.tenant);
    await api.postJson(
      'auth/login',
      principal: ApiPrincipal.tenant,
      tenant: tenant!,
      authenticated: false,
      body: {'subdomain': tenant},
    );

    expect(captured!.headers['X-Tenant-ID'], 'CCP');
    expect(captured!.body, '{"subdomain":"CCP"}');
  });
}
