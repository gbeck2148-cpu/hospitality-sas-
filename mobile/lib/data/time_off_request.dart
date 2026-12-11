class TimeOffRequest {
  const TimeOffRequest({
    required this.id,
    required this.staffMemberId,
    required this.startsAt,
    required this.endsAt,
    required this.status,
    this.reason,
    this.reviewerNotes,
  });

  factory TimeOffRequest.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Time-off response is missing $key.');
      }
      return value;
    }

    DateTime requiredDate(String key) {
      final value = requiredString(key);
      final date = DateTime.tryParse(value);
      if (date == null) {
        throw FormatException('Time-off response contains an invalid $key.');
      }
      return date;
    }

    return TimeOffRequest(
      id: requiredString('id'),
      staffMemberId: requiredString('staffMemberId'),
      startsAt: requiredDate('startsAt'),
      endsAt: requiredDate('endsAt'),
      status: requiredString('status'),
      reason: json['reason'] as String?,
      reviewerNotes: json['reviewerNotes'] as String?,
    );
  }

  final String id;
  final String staffMemberId;
  final DateTime startsAt;
  final DateTime endsAt;
  final String status;
  final String? reason;
  final String? reviewerNotes;

  String get normalizedStatus => status.toLowerCase();

  DateTime get inclusiveEndDate {
    final end = endsAt.toUtc();
    return DateTime.utc(end.year, end.month, end.day - 1);
  }

  bool canBeReviewed({
    required bool isManager,
    required bool hasReviewerProfile,
  }) => isManager && hasReviewerProfile && normalizedStatus == 'pending';

  bool canBeCancelled({
    required bool isManager,
    required String? currentStaffMemberId,
  }) {
    if (normalizedStatus == 'cancelled') return false;
    if (isManager) return true;
    return currentStaffMemberId == staffMemberId &&
        normalizedStatus == 'pending';
  }
}

Map<String, dynamic> timeOffRequestPayload({
  required String staffMemberId,
  required DateTime startsOn,
  required DateTime endsOnInclusive,
  required String? reason,
}) {
  final start = DateTime.utc(startsOn.year, startsOn.month, startsOn.day);
  final end = DateTime.utc(
    endsOnInclusive.year,
    endsOnInclusive.month,
    endsOnInclusive.day + 1,
  );
  final trimmedReason = reason?.trim();

  return {
    'staffMemberId': staffMemberId,
    'startsAt': start.toIso8601String(),
    'endsAt': end.toIso8601String(),
    'reason': trimmedReason == null || trimmedReason.isEmpty
        ? null
        : trimmedReason,
  };
}
