import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/ui/mobile_navigation_scaffold.dart';
import 'package:mobile/ui/mobile_theme.dart';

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

  testWidgets('compact layouts use bottom navigation and keep selection', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var selectedIndex = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: MobileNavigationScaffold(
          body: const Center(child: Text('Screen content')),
          selectedIndex: selectedIndex,
          onDestinationSelected: (index) => selectedIndex = index,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.work_outline),
              label: 'Work',
            ),
          ],
        ),
      ),
    );

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    await tester.tap(find.text('Work'));
    expect(selectedIndex, 1);
  });

  testWidgets('expanded layouts use a navigation rail', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: MobileNavigationScaffold(
          body: const Center(child: Text('Screen content')),
          selectedIndex: 0,
          onDestinationSelected: (_) {},
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.work_outline),
              label: 'Work',
            ),
          ],
        ),
      ),
    );

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dialogs and bottom sheets inherit the shared overlay theme', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMobileTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: const Text('Confirm action'),
                      content: const Text('This is a focused decision.'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ),
                  child: const Text('Open dialog'),
                ),
                TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => const SizedBox(
                      height: 160,
                      child: Center(child: Text('Sheet content')),
                    ),
                  ),
                  child: const Text('Open sheet'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(AlertDialog))).dialogTheme.shape,
      isA<RoundedRectangleBorder>(),
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open sheet'));
    await tester.pumpAndSettle();
    expect(find.text('Sheet content'), findsOneWidget);
    expect(
      Theme.of(
        tester.element(find.byType(BottomSheet)),
      ).bottomSheetTheme.showDragHandle,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
