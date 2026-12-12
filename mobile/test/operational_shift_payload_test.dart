import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/operational_shift_payload.dart';

void main() {
  final start = DateTime.utc(2026, 7, 10, 17);
  final end = DateTime.utc(2026, 7, 10, 23);

  test('create payload includes venue, normalized times, and role target', () {
    final payload = createOperationalShiftPayload(
      venueId: 'venue-1',
      label: '  Dinner service  ',
      startsAt: start,
      endsAt: end,
      requiredHeadcount: '4',
      requiredOperationalRoleId: 'role-1',
    );

    expect(payload, {
      'venueId': 'venue-1',
      'label': 'Dinner service',
      'startsAt': '2026-07-10T17:00:00.000Z',
      'endsAt': '2026-07-10T23:00:00.000Z',
      'requiredHeadcount': 4,
      'requiredOperationalRoleId': 'role-1',
    });
  });

  test('update payload clears role when none is selected', () {
    final payload = updateOperationalShiftPayload(
      label: 'Dinner service',
      startsAt: start,
      endsAt: end,
      requiredHeadcount: '2',
      requiredOperationalRoleId: '',
    );

    expect(payload['requiredOperationalRoleId'], isNull);
    expect(payload['updateRequiredOperationalRole'], isTrue);
    expect(payload['requiredHeadcount'], 2);
  });

  test('rejects invalid time ranges and headcounts', () {
    expect(
      () => createOperationalShiftPayload(
        venueId: 'venue-1',
        label: 'Dinner service',
        startsAt: end,
        endsAt: start,
        requiredHeadcount: '1',
        requiredOperationalRoleId: '',
      ),
      throwsFormatException,
    );
    expect(
      () => updateOperationalShiftPayload(
        label: 'Dinner service',
        startsAt: start,
        endsAt: end,
        requiredHeadcount: '1.5',
        requiredOperationalRoleId: '',
      ),
      throwsFormatException,
    );
  });
}
