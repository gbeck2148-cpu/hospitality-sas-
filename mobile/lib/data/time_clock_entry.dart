class TimeClockEntry {
  const TimeClockEntry({
    required this.id,
    required this.staffMemberId,
    required this.clockInTime,
    required this.isGeofenceVerified,
    this.clockOutTime,
    this.breakStartTime,
    this.breakEndTime,
    this.approvedAt,
  });

  final String id;
  final String staffMemberId;
  final DateTime clockInTime;
  final DateTime? clockOutTime;
  final DateTime? breakStartTime;
  final DateTime? breakEndTime;
  final bool isGeofenceVerified;
  final DateTime? approvedAt;

  bool get isOpen => clockOutTime == null;
  bool get isOnBreak => breakStartTime != null && breakEndTime == null;
  bool get hasTakenBreak => breakStartTime != null && breakEndTime != null;

  Duration elapsedAt(DateTime now) =>
      (clockOutTime ?? now).difference(clockInTime);

  factory TimeClockEntry.fromJson(Map<String, dynamic> json) {
    final id = _stringValue(json, 'id', 'Id');
    final staffMemberId = _stringValue(json, 'staffMemberId', 'StaffMemberId');
    final clockIn = _dateValue(json, 'clockInTime', 'ClockInTime');
    if (id == null || staffMemberId == null || clockIn == null) {
      throw const FormatException('Time clock entry is missing required data.');
    }
    return TimeClockEntry(
      id: id,
      staffMemberId: staffMemberId,
      clockInTime: clockIn,
      clockOutTime: _dateValue(json, 'clockOutTime', 'ClockOutTime'),
      breakStartTime: _dateValue(json, 'breakStartTime', 'BreakStartTime'),
      breakEndTime: _dateValue(json, 'breakEndTime', 'BreakEndTime'),
      isGeofenceVerified:
          json['isGeofenceVerified'] == true ||
          json['IsGeofenceVerified'] == true,
      approvedAt: _dateValue(json, 'approvedAt', 'ApprovedAt'),
    );
  }
}

String? _stringValue(Map<String, dynamic> json, String camel, String pascal) {
  final value = json[camel] ?? json[pascal];
  if (value is String && value.trim().isNotEmpty) return value;
  return null;
}

DateTime? _dateValue(Map<String, dynamic> json, String camel, String pascal) {
  final value = json[camel] ?? json[pascal];
  if (value == null) return null;
  if (value is! String) {
    throw FormatException('Invalid time clock date in "$camel".');
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null) {
    throw FormatException('Invalid time clock date in "$camel".');
  }
  return parsed;
}
