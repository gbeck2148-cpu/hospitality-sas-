import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/app_context.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/data/mobile_storage.dart';
import 'package:mobile/screens/multi_venue_catalog_screen.dart';

void main() {
  testWidgets('catalog item create submits structured payload', (tester) async {
    http.Request? createRequest;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/multi-venue/catalog/kpis')) {
        return http.Response('[]', 200);
      }
      if (request.method == 'POST' &&
          request.url.path.endsWith('/multi-venue/catalog/items')) {
        createRequest = request;
        return http.Response(jsonEncode({'id': 'catalog-1'}), 200);
      }
      return http.Response('{}', 200);
    });
    addTearDown(client.close);
    final api = HospitalityApi(
      client: client,
      storage: MobileStorage.inMemory(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MultiVenueCatalogScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          venues: const [],
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Multi-venue catalog'), findsOneWidget);
    expect(find.text('Create or update a shared item'), findsOneWidget);
    final itemType = tester.widget<DropdownButtonFormField<String>>(
      find.byKey(const ValueKey('multi-venue-item-type')),
    );
    expect(itemType.initialValue, isNull);
    await tester.enterText(find.byType(TextField).at(1), 'Shared soup');
    await tester.enterText(find.byType(TextField).at(3), '{}');
    await tester.ensureVisible(
      find.byKey(const ValueKey('multi-venue-item-type')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('multi-venue-item-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Menu').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save catalog item'));
    await tester.tap(find.text('Save catalog item'));
    await tester.pumpAndSettle();

    expect(createRequest, isNotNull);
    expect(jsonDecode(createRequest!.body), {
      'id': null,
      'sku': null,
      'name': 'Shared soup',
      'itemType': 'Menu',
      'defaultPayload': {},
    });
    expect(
      find.text('Catalog item saved. Its ID is ready to publish.'),
      findsOneWidget,
    );
  });
}
