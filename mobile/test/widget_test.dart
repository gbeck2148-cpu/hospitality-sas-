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

  testWidgets('five compact destinations fit a narrow large-text layout', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: MobileNavigationScaffold(
            body: const Center(child: Text('Screen content')),
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.calendar_month_outlined),
                label: 'Bookings',
              ),
              NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined),
                label: 'Orders',
              ),
              NavigationDestination(
                icon: Icon(Icons.account_balance_outlined),
                label: 'Finance',
              ),
              NavigationDestination(
                icon: Icon(Icons.more_horiz),
                label: 'More',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);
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

  testWidgets('medium-width layouts use a navigation rail', (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 800));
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
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('landscape expanded layouts retain a navigation rail', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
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
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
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

  test('shared light and dark themes maintain accessible text contrast', () {
    double contrast(Color foreground, Color background) {
      final luminances = [
        foreground.computeLuminance(),
        background.computeLuminance(),
      ]..sort();
      return (luminances[1] + 0.05) / (luminances[0] + 0.05);
    }

    for (final theme in [buildMobileTheme(), buildMobileDarkTheme()]) {
      final scheme = theme.colorScheme;
      expect(
        contrast(scheme.onPrimary, scheme.primary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onSurface, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onSurfaceVariant, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
    }
  });
}
