import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/supplier.dart';

void main() {
  test('supplier records parse optional contact details', () {
    final supplier = Supplier.fromJson({
      'id': 'supplier-1',
      'name': 'Fresh Produce Co.',
      'contactName': 'A. Vendor',
      'email': 'vendor@example.com',
      'phone': null,
      'address': 'Market Street',
      'isActive': true,
    });

    expect(supplier.name, 'Fresh Produce Co.');
    expect(supplier.contactName, 'A. Vendor');
    expect(supplier.phone, isNull);
    expect(supplier.isActive, isTrue);
  });

  test('supplier parsing rejects incomplete API records', () {
    expect(
      () => Supplier.fromJson({'id': 'supplier-1', 'isActive': true}),
      throwsFormatException,
    );
  });

  test('create payload trims values and omits blank optional fields', () {
    expect(
      supplierCreatePayload(
        name: '  Fresh Produce Co. ',
        contactName: '  A. Vendor ',
        email: '',
        phone: '  +1 555 0100 ',
        address: '  ',
      ),
      {
        'name': 'Fresh Produce Co.',
        'contactName': 'A. Vendor',
        'phone': '+1 555 0100',
      },
    );
  });
}
