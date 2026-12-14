import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/app_context.dart';
import 'package:mobile/data/hospitality_api.dart';
import 'package:mobile/data/mobile_storage.dart';
import 'package:mobile/screens/meal_contract_operations_screen.dart';

void main() {
  testWidgets('loads tenant meal-contract data and honors the initial tab', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(jsonEncode([]), 200);
    });
    addTearDown(client.close);
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(client: client, storage: storage);
    await api.saveTokens(ApiPrincipal.tenant, 'tenant-one', {'token': 'test'});

    await tester.pumpWidget(
      MaterialApp(
        home: MealContractOperationsScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          initialTab: 'Kitchen',
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kitchen daily summary'), findsOneWidget);
    expect(
      requests.map((request) => request.url.path.split('/').last).toSet(),
      {'entities', 'plans', 'schedules', 'meal-types'},
    );
  });

  testWidgets('unknown initial tabs safely fall back to contract plans', (
    tester,
  ) async {
    final client = MockClient((_) async => http.Response(jsonEncode([]), 200));
    addTearDown(client.close);
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(client: client, storage: storage);
    await api.saveTokens(ApiPrincipal.tenant, 'tenant-one', {'token': 'test'});

    await tester.pumpWidget(
      MaterialApp(
        home: MealContractOperationsScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          initialTab: 'not-a-tab',
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Contract meal plans'), findsOneWidget);
  });

  testWidgets(
    'existing schedules remain editable when their type is inactive',
    (tester) async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/schedules')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'schedule-one',
                'name': 'Breakfast service',
                'validFrom': '2025-01-01',
                'validTo': '2025-12-31',
                'mealType': 'BREAKFAST',
                'status': 'DRAFT',
              },
            ]),
            200,
          );
        }
        return http.Response(jsonEncode([]), 200);
      });
      addTearDown(client.close);
      final storage = MobileStorage.inMemory();
      final api = HospitalityApi(client: client, storage: storage);
      await api.saveTokens(ApiPrincipal.tenant, 'tenant-one', {
        'token': 'test',
      });

      await tester.pumpWidget(
        MaterialApp(
          home: MealContractOperationsScreen(
            session: const MobileSession(
              principal: ApiPrincipal.tenant,
              tenant: 'tenant-one',
              email: 'manager@example.com',
            ),
            initialTab: 'Schedules',
            api: api,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Update schedule'), findsOneWidget);
      expect(find.text('BREAKFAST · inactive'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('new schedule asks for dates instead of assuming a 30-day term', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/meal-types')) {
        return http.Response(
          jsonEncode([
            {
              'code': 'LUNCH',
              'displayName': 'Lunch',
              'isActive': true,
              'sortOrder': 1,
            },
          ]),
          200,
        );
      }
      return http.Response(jsonEncode([]), 200);
    });
    addTearDown(client.close);
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(client: client, storage: storage);
    await api.saveTokens(ApiPrincipal.tenant, 'tenant-one', {'token': 'test'});

    await tester.pumpWidget(
      MaterialApp(
        home: MealContractOperationsScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          initialTab: 'Schedules',
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('New schedule'));
    await tester.pumpAndSettle();

    for (final key in ['validFrom', 'validTo']) {
      expect(
        tester
            .widget<TextFormField>(find.byKey(ValueKey('meal-field-$key')))
            .controller!
            .text,
        isEmpty,
      );
    }
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('plan form validates fields and uses typed options', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'POST' && request.url.path.endsWith('/plans')) {
        return http.Response(jsonEncode({'id': 'plan-one'}), 200);
      }
      return http.Response(jsonEncode([]), 200);
    });
    addTearDown(client.close);
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(client: client, storage: storage);
    await api.saveTokens(ApiPrincipal.tenant, 'tenant-one', {'token': 'test'});

    await tester.pumpWidget(
      MaterialApp(
        home: MealContractOperationsScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          initialTab: 'Plans',
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('New plan'));
    await tester.pumpAndSettle();
    expect(find.text('Entity type (CORPORATE, FAMILY, OTHER)'), findsNothing);
    expect(find.byKey(const ValueKey('meal-field-entityType')), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('meal-field-currency')),
          )
          .controller!
          .text,
      isEmpty,
    );
    expect(
      tester
          .widget<FilterChip>(
            find.byKey(const ValueKey('meal-option-activeDays-MONDAY')),
          )
          .selected,
      isFalse,
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Plan name is required.'), findsOneWidget);
    expect(
      requests.any(
        (request) =>
            request.method == 'POST' && request.url.path.endsWith('/plans'),
      ),
      isFalse,
    );

    await tester.enterText(
      find.byKey(const ValueKey('meal-field-name')),
      'Family weekday meals',
    );
    await tester.tap(find.byKey(const ValueKey('meal-field-entityType')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Family'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('meal-field-billingMode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Postpaid · invoice later'));
    await tester.pumpAndSettle();

    final currency = find.byKey(const ValueKey('meal-field-currency'));
    await tester.ensureVisible(currency);
    await tester.enterText(currency, 'GHS');
    final cutoff = find.byKey(const ValueKey('meal-field-cutoffHoursBefore'));
    await tester.ensureVisible(cutoff);
    await tester.enterText(cutoff, '24');
    final saturday = find.byKey(
      const ValueKey('meal-option-activeDays-SATURDAY'),
    );
    await tester.ensureVisible(saturday);
    await tester.pumpAndSettle();
    await tester.tap(saturday);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a credit limit for postpaid plans.'),
      findsOneWidget,
    );
    final creditLimit = find.byKey(const ValueKey('meal-field-creditLimit'));
    await tester.ensureVisible(creditLimit);
    await tester.enterText(creditLimit, '100');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final createRequest = requests.singleWhere(
      (request) =>
          request.method == 'POST' && request.url.path.endsWith('/plans'),
    );
    final body = jsonDecode(createRequest.body) as Map<String, dynamic>;
    expect(body['name'], 'Family weekday meals');
    expect(body['entityType'], 'FAMILY');
    expect(body['billingMode'], 'POSTPAID');
    expect(body['creditLimit'], 100);
    expect(body['currency'], 'GHS');
    expect(body['cutoffHoursBefore'], 24);
    expect(body['activeDays'], 'SATURDAY');
  });

  testWidgets('meal-type actions fit a compact phone layout', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/meal-types')) {
        return http.Response(
          jsonEncode([
            {
              'code': 'LUNCH',
              'displayName': 'Lunch',
              'isActive': true,
              'sortOrder': 1,
            },
          ]),
          200,
        );
      }
      return http.Response(jsonEncode([]), 200);
    });
    addTearDown(client.close);
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(client: client, storage: storage);
    await api.saveTokens(ApiPrincipal.tenant, 'tenant-one', {'token': 'test'});

    await tester.pumpWidget(
      MaterialApp(
        home: MealContractOperationsScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          initialTab: 'Meal types',
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Lunch'), findsOneWidget);
    await tester.tap(find.text('New meal type'));
    await tester.pumpAndSettle();

    expect(find.text('Create meal type'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('meal-field-displayName')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('top-up uses a configured mobile-money partner', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/entities')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'entity-one',
              'name': 'Staff meals',
              'billingMode': 'Prepaid',
              'currency': 'GHS',
            },
          ]),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-options')) {
        return http.Response(
          jsonEncode({
            'provider': 'Hubtel',
            'partners': [
              {'code': 'mtn-gh', 'accountType': 'momo', 'name': 'MTN MoMo'},
            ],
            'supportsHostedCardCheckout': false,
          }),
          200,
        );
      }
      if (request.method == 'POST' && request.url.path.endsWith('/top-ups')) {
        return http.Response(
          jsonEncode({'id': 'top-up-one', 'status': 'PENDING'}),
          200,
        );
      }
      return http.Response(jsonEncode([]), 200);
    });
    addTearDown(client.close);
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(client: client, storage: storage);
    await api.saveTokens(ApiPrincipal.tenant, 'tenant-one', {'token': 'test'});

    await tester.pumpWidget(
      MaterialApp(
        home: MealContractOperationsScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          initialTab: 'Billing',
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _selectEntity(tester);
    await tester.tap(find.text('Top up'));
    await tester.pumpAndSettle();
    expect(find.text('Collection partner code'), findsNothing);
    await tester.enterText(_topUpField('amount'), '125.50');
    await tester.enterText(_topUpField('account-number'), '0241234567');
    await tester.tap(find.text('Start top-up'));
    await tester.pumpAndSettle();

    final topUpRequest = requests.singleWhere(
      (request) =>
          request.method == 'POST' &&
          request.url.path.endsWith('/entities/entity-one/top-ups'),
    );
    final body = jsonDecode(topUpRequest.body) as Map<String, dynamic>;
    final details = body['collectionDetails'] as Map<String, dynamic>;
    expect(details['partnerCode'], 'mtn-gh');
    expect(details['accountNumber'], '0241234567');
    expect(details['channel'], 'mobile_money');
    expect(body['amount'], 125.5);
  });

  testWidgets('Paystack card top-up uses hosted checkout without card data', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/entities')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'entity-one',
              'name': 'Staff meals',
              'billingMode': 'Prepaid',
              'currency': 'GHS',
            },
          ]),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-options')) {
        return http.Response(
          jsonEncode({
            'provider': 'Paystack',
            'partners': [
              {'code': 'mtn-gh', 'accountType': 'momo', 'name': 'MTN MoMo'},
            ],
            'supportsHostedCardCheckout': true,
          }),
          200,
        );
      }
      if (request.method == 'POST' && request.url.path.endsWith('/top-ups')) {
        return http.Response(
          jsonEncode({'id': 'top-up-one', 'status': 'PENDING'}),
          200,
        );
      }
      return http.Response(jsonEncode([]), 200);
    });
    addTearDown(client.close);
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(client: client, storage: storage);
    await api.saveTokens(ApiPrincipal.tenant, 'tenant-one', {'token': 'test'});

    await tester.pumpWidget(
      MaterialApp(
        home: MealContractOperationsScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          initialTab: 'Billing',
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _selectEntity(tester);
    await tester.tap(find.text('Top up'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField &&
            widget.decoration.labelText == 'Payment method',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Card · secure checkout').last);
    await tester.pumpAndSettle();
    expect(find.text('Card · secure checkout'), findsOneWidget);
    expect(find.text('Card number'), findsNothing);
    await tester.enterText(_topUpField('amount'), '40');
    await tester.enterText(_topUpField('email'), 'member@example.com');
    await tester.tap(find.text('Start top-up'));
    await tester.pumpAndSettle();

    final topUpRequest = requests.singleWhere(
      (request) =>
          request.method == 'POST' &&
          request.url.path.endsWith('/entities/entity-one/top-ups'),
    );
    final body = jsonDecode(topUpRequest.body) as Map<String, dynamic>;
    final details = body['collectionDetails'] as Map<String, dynamic>;
    expect(details['partnerCode'], '');
    expect(details['accountNumber'], '');
    expect(details['channel'], 'card');
    expect(details['email'], 'member@example.com');
    expect(details.containsKey('cvv'), isTrue);
    expect(details['cvv'], isNull);
  });

  testWidgets('Eganow card top-up sends the configured card details', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/entities')) {
        return http.Response(
          jsonEncode([
            {
              'id': 'entity-one',
              'name': 'Staff meals',
              'billingMode': 'Prepaid',
              'currency': 'GHS',
            },
          ]),
          200,
        );
      }
      if (request.url.path.endsWith('/payment-options')) {
        return http.Response(
          jsonEncode({
            'provider': 'Eganow',
            'partners': [
              {'code': 'visa', 'accountType': 'card', 'name': 'Visa'},
            ],
            'supportsHostedCardCheckout': false,
          }),
          200,
        );
      }
      if (request.method == 'POST' && request.url.path.endsWith('/top-ups')) {
        return http.Response(
          jsonEncode({'id': 'top-up-one', 'status': 'PENDING'}),
          200,
        );
      }
      return http.Response(jsonEncode([]), 200);
    });
    addTearDown(client.close);
    final storage = MobileStorage.inMemory();
    final api = HospitalityApi(client: client, storage: storage);
    await api.saveTokens(ApiPrincipal.tenant, 'tenant-one', {'token': 'test'});

    await tester.pumpWidget(
      MaterialApp(
        home: MealContractOperationsScreen(
          session: const MobileSession(
            principal: ApiPrincipal.tenant,
            tenant: 'tenant-one',
            email: 'manager@example.com',
          ),
          initialTab: 'Billing',
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _selectEntity(tester);
    await tester.tap(find.text('Top up'));
    await tester.pumpAndSettle();
    expect(find.text('Expiry year (YY)'), findsOneWidget);
    expect(find.text('Cardholder name'), findsOneWidget);
    await tester.enterText(_topUpField('amount'), '40');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      '4111 1111 1111 1111',
    );
    await tester.enterText(find.byType(TextFormField).at(2), '12');
    await tester.enterText(find.byType(TextFormField).at(3), '30');
    await tester.enterText(find.byType(TextFormField).at(4), '123');
    await tester.enterText(find.byType(TextFormField).at(5), 'A User');
    await tester.tap(find.text('Start top-up'));
    await tester.pumpAndSettle();

    final topUpRequest = requests.singleWhere(
      (request) =>
          request.method == 'POST' &&
          request.url.path.endsWith('/entities/entity-one/top-ups'),
    );
    final body = jsonDecode(topUpRequest.body) as Map<String, dynamic>;
    final details = body['collectionDetails'] as Map<String, dynamic>;
    expect(details['partnerCode'], 'visa');
    expect(details['accountNumber'], '4111111111111111');
    expect(details['accountName'], 'A User');
    expect(details['expiryDateMonth'], 12);
    expect(details['expiryDateYear'], 30);
    expect(details['cvv'], '123');
    expect(details['channel'], 'card');
  });
}

Future<void> _selectEntity(WidgetTester tester) async {
  await tester.tap(find.byType(DropdownButtonFormField<String>).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Staff meals').last);
  await tester.pumpAndSettle();
}

Finder _topUpField(String name) => find.byKey(ValueKey('top-up-$name'));
