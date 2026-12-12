Map<String, dynamic> createOperationalShiftPayload({
  required String venueId,
  required String label,
  required DateTime startsAt,
  required DateTime endsAt,
  required String requiredHeadcount,
  required String requiredOperationalRoleId,
}) {
  if (venueId.isEmpty) {
    throw const FormatException('Select a venue before creating a shift.');
  }
  final normalized = _validatedFields(
    label: label,
    startsAt: startsAt,
    endsAt: endsAt,
    requiredHeadcount: requiredHeadcount,
    requiredOperationalRoleId: requiredOperationalRoleId,
  );
  return {'venueId': venueId, ...normalized};
}

Map<String, dynamic> updateOperationalShiftPayload({
  required String label,
  required DateTime startsAt,
  required DateTime endsAt,
  required String requiredHeadcount,
  required String requiredOperationalRoleId,
}) => {
  ..._validatedFields(
    label: label,
    startsAt: startsAt,
    endsAt: endsAt,
    requiredHeadcount: requiredHeadcount,
    requiredOperationalRoleId: requiredOperationalRoleId,
  ),
  'updateRequiredOperationalRole': true,
};

Map<String, dynamic> _validatedFields({
  required String label,
  required DateTime startsAt,
  required DateTime endsAt,
  required String requiredHeadcount,
  required String requiredOperationalRoleId,
}) {
  final cleanLabel = label.trim();
  final headcount = int.tryParse(requiredHeadcount.trim());
  if (cleanLabel.isEmpty || cleanLabel.length > 120) {
    throw const FormatException('Enter a shift label up to 120 characters.');
  }
  if (endsAt.isBefore(startsAt) || endsAt.isAtSameMomentAs(startsAt)) {
    throw const FormatException('End time must be after start time.');
  }
  if (headcount == null || headcount < 1) {
    throw const FormatException(
      'Headcount must be a whole number of at least one.',
    );
  }
  return {
    'label': cleanLabel,
    'startsAt': startsAt.toUtc().toIso8601String(),
    'endsAt': endsAt.toUtc().toIso8601String(),
    'requiredHeadcount': headcount,
    'requiredOperationalRoleId': requiredOperationalRoleId.isEmpty
        ? null
        : requiredOperationalRoleId,
  };
}
