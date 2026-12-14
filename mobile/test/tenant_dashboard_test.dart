import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/data/mobile_storage.dart';
import 'package:mobile/app_context.dart';

void main() {
  testWidgets('dashboard summary counts use the selected venue scope', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode({'items': [], 'page': 1, 'pageSize': 1, 'totalCount': 0}),
        200,
      );
    });
    addTearDown(client.close);
    final api = HospitalityApi(
      client: client,
      storage: MobileStorage.inMemory(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TenantOverviewTab(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'harbor-house',
            email: 'manager@example.com',
          ),
          venueId: '11111111-1111-4111-8111-111111111111',
          venueName: 'Harbor House',
          venueError: null,
          onRefresh: () async {},
          onOpenModule: (_) {},
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      requests.map((request) => request.url.path.split('/').last).toSet(),
      {'orders', 'reservations', 'staff-members', 'low-stock'},
    );
    for (final request in requests) {
      expect(
        request.url.queryParameters['venueId'],
        '11111111-1111-4111-8111-111111111111',
      );
    }
    expect(
      find.text('Harbor House · dashboard counts are scoped to this venue'),
      findsOneWidget,
    );
  });
}
