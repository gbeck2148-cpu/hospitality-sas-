import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/data/mobile_storage.dart';
import 'package:mobile/screens/delivery_rider_screen.dart';

const _tenantId = '11111111-1111-4111-8111-111111111111';
const _deliveryId = '22222222-2222-4222-8222-222222222222';
const _notificationId = '33333333-3333-4333-8333-333333333333';

void main() {
  testWidgets('registering requires a tenant and submits its id', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final storage = MobileStorage.inMemory();
    Map<String, dynamic>? registration;
    final api = HospitalityApi(
      storage: storage,
      client: MockClient((request) async {
        if (request.url.path.endsWith('/riders/tenants')) {
          return http.Response(
            jsonEncode([
              {
                'id': _tenantId,
                'name': 'Harbor House',
                'subdomain': 'harbor-house',
                'venues': ['The Quay'],
              },
            ]),
            200,
          );
        }
        if (request.url.path.endsWith('/riders/register')) {
          registration = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'id': 'rider-id', 'token': 'rider-token'}),
            200,
          );
        }
        if (request.url.path.endsWith('/riders/dashboard')) {
          return http.Response(
            jsonEncode({
              'trips': 0,
              'ordersLoading': 0,
              'ordersFulfilled': 0,
              'ordersPending': 0,
              'tenantLinks': [],
              'deliveries': [],
              'notifications': [],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(MaterialApp(home: DeliveryRiderScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();

    expect(find.text('Harbor House'), findsOneWidget);
    final submit = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Submit application'),
    );
    expect(submit.onPressed, isNull);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('rider-tenant-$_tenantId')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Harbor House'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('rider-first-name')),
      'Ari',
    );
    await tester.enterText(
      find.byKey(const ValueKey('rider-last-name')),
      'Mensah',
    );
    await tester.enterText(
      find.byKey(const ValueKey('rider-phone')),
      '+233201234567',
    );
    await tester.enterText(
      find.byKey(const ValueKey('rider-email')),
      'ari@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('rider-password')),
      'long-password',
    );
    tester.testTextInput.hide();
    final submitButton = find.widgetWithText(
      FilledButton,
      'Submit application',
    );
    await tester.scrollUntilVisible(
      submitButton,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(registration, isNotNull);
    expect(registration!['tenantIds'], [_tenantId]);
    expect(registration!['firstName'], 'Ari');
    expect(await api.accessToken(ApiPrincipal.rider, ''), 'rider-token');
    expect(find.textContaining('Application submitted'), findsOneWidget);
  });

  testWidgets(
    'rider can claim, update status and location, read notifications, and sign out',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final storage = MobileStorage.inMemory();
      final requests = <http.Request>[];
      var deliveryStatus = 'Pending';
      var notificationRead = false;
      Map<String, dynamic>? locationBody;
      final api = HospitalityApi(
        storage: storage,
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/riders/tenants')) {
            return http.Response('[]', 200);
          }
          if (request.url.path.endsWith('/riders/login')) {
            return http.Response(
              jsonEncode({'id': 'rider-id', 'token': 'rider-token'}),
              200,
            );
          }
          if (request.url.path.endsWith('/riders/dashboard')) {
            return http.Response(
              jsonEncode({
                'trips': 1,
                'ordersLoading': deliveryStatus == 'InTransit' ? 1 : 0,
                'ordersFulfilled': 0,
                'ordersPending': 1,
                'tenantLinks': [
                  {
                    'id': 'link-id',
                    'tenantId': _tenantId,
                    'tenantName': 'Harbor House',
                    'status': 'Approved',
                    'requestedAt': '2026-01-05T10:00:00Z',
                    'reviewedAt': null,
                  },
                ],
                'deliveries': [
                  {
                    'id': _deliveryId,
                    'tenantId': _tenantId,
                    'tenantName': 'Harbor House',
                    'orderNumber': 42,
                    'status': deliveryStatus,
                    'deliveryAddress': '12 Market Street',
                    'deliveryLatitude': 5.6,
                    'deliveryLongitude': -0.2,
                    'riderLatitude': null,
                    'riderLongitude': null,
                    'riderLocationUpdatedAt': null,
                    'createdAt': '2026-01-05T10:00:00Z',
                  },
                ],
                'notifications': [
                  {
                    'id': _notificationId,
                    'title': 'Application approved',
                    'body': 'You can now claim deliveries.',
                    'isRead': notificationRead,
                    'createdAt': '2026-01-05T10:00:00Z',
                  },
                ],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/claim')) {
            deliveryStatus = 'Assigned';
            return http.Response('', 200);
          }
          if (request.url.path.endsWith('/status')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            deliveryStatus = body['status'] as String;
            return http.Response('', 200);
          }
          if (request.url.path.endsWith('/location')) {
            locationBody = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response('', 200);
          }
          if (request.url.path.endsWith('/read')) {
            notificationRead = true;
            return http.Response('', 200);
          }
          return http.Response('{}', 404);
        }),
      );

      await tester.pumpWidget(MaterialApp(home: DeliveryRiderScreen(api: api)));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('rider-email')),
        'rider@example.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('rider-password')),
        'secret-password',
      );
      tester.testTextInput.hide();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();

      expect(find.text('Order #42'), findsOneWidget);
      expect(await api.accessToken(ApiPrincipal.rider, ''), 'rider-token');
      await tester.scrollUntilVisible(
        find.text('Claim delivery'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Claim delivery'));
      await tester.pumpAndSettle();
      expect(find.text('Picked up / In transit'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Picked up / In transit'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Picked up / In transit'));
      await tester.pumpAndSettle();
      expect(find.text('Update location'), findsOneWidget);

      final coordinateFields = find.byType(TextFormField);
      await tester.enterText(coordinateFields.at(0), '5.6037');
      await tester.enterText(coordinateFields.at(1), '-0.1870');
      tester.testTextInput.hide();
      await tester.scrollUntilVisible(
        find.text('Update location'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Update location'));
      await tester.pumpAndSettle();
      expect(locationBody, {
        'tenantId': _tenantId,
        'latitude': 5.6037,
        'longitude': -0.187,
      });

      await tester.scrollUntilVisible(
        find.text('Mark read'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Mark read'));
      await tester.pumpAndSettle();
      expect(find.text('Mark read'), findsNothing);
      expect(
        requests.any((request) => request.url.path.endsWith('/read')),
        isTrue,
      );

      final protectedRequests = requests.where(
        (request) =>
            request.url.path.endsWith('/riders/dashboard') ||
            request.url.path.contains('/riders/deliveries/'),
      );
      expect(protectedRequests, isNotEmpty);
      for (final request in protectedRequests) {
        expect(request.headers['authorization'], 'Bearer rider-token');
        expect(request.headers.containsKey('x-tenant-id'), isFalse);
      }
      final claimRequest = requests.firstWhere(
        (request) => request.url.path.endsWith('/claim'),
      );
      expect(jsonDecode(claimRequest.body), {'tenantId': _tenantId});

      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(await api.accessToken(ApiPrincipal.rider, ''), isNull);
      expect(find.text('Manage your delivery trips'), findsOneWidget);
    },
  );
}
