import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/time_off_request.dart';

void main() {
  final pendingRequest = TimeOffRequest.fromJson({
    'id': 'request-1',
    'staffMemberId': 'staff-1',
    'startsAt': '2026-08-03T00:00:00Z',
    'endsAt': '2026-08-06T00:00:00Z',
    'status': 'Pending',
  });

  test('request payload includes the selected final date', () {
    final payload = timeOffRequestPayload(
      staffMemberId: 'staff-1',
      startsOn: DateTime(2026, 8, 3),
      endsOnInclusive: DateTime(2026, 8, 5),
      reason: '  Family event  ',
    );

    expect(payload, {
      'staffMemberId': 'staff-1',
      'startsAt': '2026-08-03T00:00:00.000Z',
      'endsAt': '2026-08-06T00:00:00.000Z',
      'reason': 'Family event',
    });
    expect(pendingRequest.inclusiveEndDate, DateTime.utc(2026, 8, 5));
  });

  test('requester and manager actions follow backend permissions', () {
    expect(
      pendingRequest.canBeReviewed(isManager: true, hasReviewerProfile: true),
      isTrue,
    );
    expect(
      pendingRequest.canBeReviewed(isManager: true, hasReviewerProfile: false),
      isFalse,
    );
    expect(
      pendingRequest.canBeReviewed(isManager: false, hasReviewerProfile: true),
      isFalse,
    );
    expect(
      pendingRequest.canBeCancelled(
        isManager: false,
        currentStaffMemberId: 'staff-1',
      ),
      isTrue,
    );
    expect(
      pendingRequest.canBeCancelled(
        isManager: false,
        currentStaffMemberId: 'staff-2',
      ),
      isFalse,
    );
    expect(
      pendingRequest.canBeCancelled(
        isManager: true,
        currentStaffMemberId: null,
      ),
      isTrue,
    );
  });

  test('requesters cannot cancel reviewed requests; managers can', () {
    final approved = TimeOffRequest.fromJson({
      'id': 'request-2',
      'staffMemberId': 'staff-1',
      'startsAt': '2026-08-03T00:00:00Z',
      'endsAt': '2026-08-06T00:00:00Z',
      'status': 'Approved',
    });
    final cancelled = TimeOffRequest.fromJson({
      'id': 'request-3',
      'staffMemberId': 'staff-1',
      'startsAt': '2026-08-03T00:00:00Z',
      'endsAt': '2026-08-06T00:00:00Z',
      'status': 'Cancelled',
    });

    expect(
      approved.canBeCancelled(
        isManager: false,
        currentStaffMemberId: 'staff-1',
      ),
      isFalse,
    );
    expect(
      approved.canBeCancelled(isManager: true, currentStaffMemberId: null),
      isTrue,
    );
    expect(
      cancelled.canBeCancelled(isManager: true, currentStaffMemberId: null),
      isFalse,
    );
  });
}
