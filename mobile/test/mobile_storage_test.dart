import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/mobile_storage.dart';

void main() {
  test('in-memory storage supports read, write, and delete', () async {
    final storage = MobileStorage.inMemory();

    await storage.write(key: 'access_tenant_demo', value: 'token');
    expect(await storage.read(key: 'access_tenant_demo'), 'token');

    await storage.delete(key: 'access_tenant_demo');
    expect(await storage.read(key: 'access_tenant_demo'), isNull);
  });
}
