import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';

void main() {
  testWidgets('welcome separates tenant and customer journeys', (tester) async {
    await tester.pumpWidget(const HospitalityMobileApp());

    expect(find.text('Run your venue'), findsOneWidget);
    expect(find.text('Order from a venue'), findsOneWidget);
  });

  testWidgets('tenant sign-in asks for tenant scope and staff credentials', (
    tester,
  ) async {
    await tester.pumpWidget(const HospitalityMobileApp());
    await tester.tap(find.text('Run your venue'));
    await tester.pumpAndSettle();

    expect(find.text('Tenant subdomain'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
  });
}
