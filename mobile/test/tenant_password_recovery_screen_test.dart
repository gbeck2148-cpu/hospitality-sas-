import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/data/mobile_storage.dart';
import 'package:mobile/screens/tenant_password_recovery_screen.dart';

void main() {
  testWidgets('password recovery exposes request and token reset flows', (
    tester,
  ) async {
    http.Request? resetRequest;
    final client = MockClient((request) async {
      resetRequest = request;
      return http.Response('', 200);
    });
    addTearDown(client.close);
    final api = HospitalityApi(
      client: client,
      storage: MobileStorage.inMemory(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TenantPasswordRecoveryScreen(
          tenant: 'ccp',
          initialEmail: 'staff@example.com',
          api: api,
        ),
      ),
    );

    expect(find.text('Request a reset link'), findsOneWidget);
    expect(find.text('Tenant subdomain'), findsOneWidget);
    expect(find.text('staff@example.com'), findsOneWidget);

    await tester.tap(find.text('Send instructions'));
    await tester.pumpAndSettle();
    expect(find.textContaining('If an account matches'), findsOneWidget);
    expect(resetRequest!.url.path, endsWith('/auth/forgot-password'));
    expect(jsonDecode(resetRequest!.body), {
      'email': 'staff@example.com',
      'subdomain': 'ccp',
    });

    await tester.tap(find.text('Enter reset token'));
    await tester.pumpAndSettle();
    expect(find.text('Set a new password'), findsOneWidget);

    await tester.drag(
      find
          .descendant(
            of: find.byType(TabBarView),
            matching: find.byType(ListView),
          )
          .last,
      const Offset(0, -260),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update password'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the reset token from your email.'), findsOneWidget);
    expect(find.text('Use at least 12 characters.'), findsOneWidget);
  });
}
