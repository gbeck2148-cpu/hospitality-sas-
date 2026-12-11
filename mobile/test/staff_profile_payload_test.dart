import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/staff_profile_payload.dart';

void main() {
  test('create payload includes venue and only selected profile data', () {
    final payload = StaffProfileInput(
      firstName: '  Sam ',
      lastName: ' Rivera ',
      email: ' sam@example.com ',
      employmentType: 'PartTime',
      positionTitle: '  Server ',
      hireDate: DateTime(2026, 12, 10),
      operationalRoleIds: {'role-a', 'role-b'},
    ).createJson('venue-1');

    expect(payload, {
      'venueId': 'venue-1',
      'firstName': 'Sam',
      'lastName': 'Rivera',
      'email': 'sam@example.com',
      'employmentType': 'PartTime',
      'positionTitle': 'Server',
      'operationalRoleIds': containsAll(['role-a', 'role-b']),
      'hireDate': '2026-12-10',
    });
  });

  test('update payload omits venue and an unset hire date', () {
    final payload = StaffProfileInput(
      firstName: 'Sam',
      lastName: 'Rivera',
      email: 'sam@example.com',
      employmentType: 'FullTime',
      positionTitle: '',
      hireDate: null,
      operationalRoleIds: {},
    ).updateJson();

    expect(payload, {
      'firstName': 'Sam',
      'lastName': 'Rivera',
      'email': 'sam@example.com',
      'employmentType': 'FullTime',
      'positionTitle': '',
      'operationalRoleIds': isEmpty,
    });
    expect(payload.containsKey('venueId'), isFalse);
    expect(payload.containsKey('hireDate'), isFalse);
  });
}
