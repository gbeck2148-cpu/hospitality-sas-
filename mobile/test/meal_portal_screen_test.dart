import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/screens/meal_portal_screen.dart';

void main() {
  testWidgets('member portal validates a token and exposes OTP verification', (
    tester,
  ) async {
    http.Request? captured;
    final api = HospitalityApi(
      client: MockClient((request) async {
        captured = request;
        if (request.url.path.endsWith('/meal-portal/validate')) {
          return http.Response(
            jsonEncode({
              'entityId': '11111111-1111-4111-8111-111111111111',
              'entityName': 'Test Entity',
              'currency': 'GHS',
              'allowedMealTypes': 'BREAKFAST,LUNCH',
              'members': [
                {
                  'id': '22222222-2222-4222-8222-222222222222',
                  'firstName': 'Ada',
                  'lastName': 'Mensah',
                  'hasEmail': true,
                  'hasPhone': false,
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MealPortalMemberScreen(initialToken: 'member-token', api: api),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test Entity'), findsOneWidget);
    final memberPicker = find.byType(
      DropdownButtonFormField<Map<String, dynamic>>,
    );
    expect(
      tester
          .widget<DropdownButtonFormField<Map<String, dynamic>>>(memberPicker)
          .initialValue,
      isNull,
    );
    await tester.tap(memberPicker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ada Mensah').last);
    await tester.pumpAndSettle();
    expect(find.text('Ada Mensah'), findsOneWidget);
    expect(captured!.url.queryParameters['token'], 'member-token');
  });

  testWidgets('admin portal validates a standalone dashboard link', (
    tester,
  ) async {
    http.Request? captured;
    final api = HospitalityApi(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({
            'entityName': 'Acme Corporate',
            'adminName': 'Nana Admin',
            'hasEmail': true,
            'hasPhone': false,
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MealPortalAdminScreen(initialToken: 'admin-token', api: api),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Acme Corporate'), findsOneWidget);
    expect(find.text('Send verification code'), findsOneWidget);
    expect(captured!.url.queryParameters['token'], 'admin-token');
  });

  testWidgets('member OTP request sends real endpoint payload', (tester) async {
    final requests = <http.Request>[];
    final api = HospitalityApi(
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/meal-portal/validate')) {
          return http.Response(
            jsonEncode({
              'entityName': 'Test Entity',
              'allowedMealTypes': 'LUNCH',
              'members': [
                {
                  'id': '22222222-2222-4222-8222-222222222222',
                  'firstName': 'Ada',
                  'lastName': 'Mensah',
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/meal-portal/request-code')) {
          return http.Response(
            jsonEncode({
              'challengeId': '33333333-3333-4333-8333-333333333333',
              'channel': 'email',
              'destination': 'a***@test.example',
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MealPortalMemberScreen(initialToken: 'member-token', api: api),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byType(DropdownButtonFormField<Map<String, dynamic>>),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ada Mensah').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Email').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send verification code'));
    await tester.pumpAndSettle();

    final otpRequest = requests.firstWhere(
      (request) => request.url.path.endsWith('/meal-portal/request-code'),
    );
    expect(jsonDecode(otpRequest.body), {
      'token': 'member-token',
      'memberId': '22222222-2222-4222-8222-222222222222',
      'channel': 'email',
    });
  });
}
