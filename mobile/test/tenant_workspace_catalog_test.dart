import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';

void main() {
  test('mobile catalog exposes each major tenant web workspace', () {
    final titles = tenantModules.map((module) => module.title).toSet();

    expect(
      titles,
      containsAll([
        'Venues',
        'Staff',
        'User access',
        'Shifts',
        'Shift assignments',
        'Shift swaps',
        'Time clock',
        'Time off',
        'Inventory',
        'Inventory categories',
        'Catalog imports',
        'Suppliers',
        'Purchase orders',
        'Requisitions',
        'Procurement policies',
        'Menu',
        'Kitchen',
        'Orders',
        'Reservations',
        'Waitlist',
        'Dining sections',
        'Deliveries',
        'Customers',
        'Communications',
        'Loyalty',
        'Gift cards',
        'Promotions',
        'Incentive eligibility',
        'Multi-venue catalog',
        'Meal plans',
        'Meal schedules',
        'Meal types',
        'Contract invoices',
        'Payments',
        'Meal booking',
        'Storefront signups',
        'Storefront operations',
        'Storefront setup',
        'Transactions',
        'Payroll',
        'Finance',
        'Tax rates',
        'Reports',
        'Audit logs',
        'Integrations',
        'Subscription',
        'Security',
        'Notifications',
        'User profile',
      ]),
    );
    expect(titles.length, tenantModules.length);
  });
}
