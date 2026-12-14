import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/app_context.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/data/mobile_storage.dart';
import 'package:mobile/screens/incentive_eligibility_screen.dart';

void main() {
  testWidgets('eligibility save includes a selected target', (tester) async {
    http.Request? saveRequest;
    final client = MockClient((request) async {
      if (request.method == 'PUT') {
        saveRequest = request;
        return http.Response('{}', 200);
      }
      if (request.url.path.endsWith('/menu-items')) {
        return http.Response(
          jsonEncode({
            'items': [
              {'id': 'menu-1', 'name': 'Soup'},
            ],
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/service-packages')) {
        return http.Response('[]', 200);
      }
      if (request.url.path.endsWith('/tourism/packages')) {
        return http.Response('[]', 200);
      }
      if (request.url.path.endsWith('/incentive-eligibilities/options')) {
        return http.Response(
          jsonEncode({
            'promotions': [
              {'id': 'promo-1', 'name': 'Lunch offer'},
            ],
            'loyaltyPrograms': [],
            'giftCardsAvailable': true,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/incentive-eligibilities')) {
        return http.Response(
          jsonEncode({
            'targetType': 'MenuItem',
            'targetId': 'menu-1',
            'promotionIds': [],
            'loyaltyProgramIds': [],
            'acceptGiftCards': false,
          }),
          200,
        );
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
        home: IncentiveEligibilityScreen(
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

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Menu item').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Soup').last);
    await tester.pumpAndSettle();
    expect(find.text('Soup'), findsOneWidget);
    await tester.tap(find.text('Save eligibility'));
    await tester.pumpAndSettle();

    expect(saveRequest, isNotNull);
    expect(jsonDecode(saveRequest!.body), {
      'targetType': 'MenuItem',
      'targetId': 'menu-1',
      'promotionIds': [],
      'loyaltyProgramIds': [],
      'acceptGiftCards': false,
    });
  });
}
