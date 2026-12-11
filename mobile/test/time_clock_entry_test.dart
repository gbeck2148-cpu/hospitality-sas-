import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/time_clock_entry.dart';

void main() {
  test('parses API entries and derives open, break, and duration state', () {
    final entry = TimeClockEntry.fromJson({
      'id': 'entry-1',
      'staffMemberId': 'staff-1',
      'clockInTime': '2026-12-11T08:00:00Z',
      'breakStartTime': '2026-12-11T12:00:00Z',
      'isGeofenceVerified': true,
    });

    expect(entry.isOpen, isTrue);
    expect(entry.isOnBreak, isTrue);
    expect(entry.hasTakenBreak, isFalse);
    expect(entry.isGeofenceVerified, isTrue);
    expect(
      entry.elapsedAt(DateTime.parse('2026-12-11T13:00:00Z')),
      const Duration(hours: 5),
    );
  });

  test('rejects entries that do not contain required clock data', () {
    expect(
      () => TimeClockEntry.fromJson({'id': 'entry-1'}),
      throwsFormatException,
    );
  });
}
