import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/app_context.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/data/mobile_storage.dart';
import 'package:mobile/screens/dining_sections_screen.dart';

void main() {
  testWidgets('section creation sends venue scope and name', (tester) async {
    http.Request? createRequest;
    final client = MockClient((request) async {
      if (request.method == 'POST' &&
          request.url.path.endsWith('/dining-tables/sections')) {
        createRequest = request;
        return http.Response(jsonEncode({'id': 'section-1'}), 200);
      }
      return http.Response('[]', 200);
    });
    addTearDown(client.close);
    final api = HospitalityApi(
      client: client,
      storage: MobileStorage.inMemory(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DiningSectionsScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          venueId: 'venue-1',
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Add dining section'));
    await tester.tap(find.text('Add dining section'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Patio');
    await tester.ensureVisible(find.text('Create section'));
    await tester.tap(find.text('Create section'));
    await tester.pumpAndSettle();

    expect(createRequest, isNotNull);
    expect(jsonDecode(createRequest!.body), {
      'venueId': 'venue-1',
      'name': 'Patio',
    });
  });
}
