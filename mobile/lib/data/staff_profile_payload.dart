class StaffProfileInput {
  const StaffProfileInput({
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.employmentType,
    required this.positionTitle,
    required this.hireDate,
    required this.operationalRoleIds,
  });

  final String firstName;
  final String lastName;
  final String email;
  final String employmentType;
  final String positionTitle;
  final DateTime? hireDate;
  final Set<String> operationalRoleIds;

  Map<String, dynamic> createJson(String venueId) => {
    'venueId': venueId,
    ..._profileJson,
  };

  Map<String, dynamic> updateJson() => _profileJson;

  Map<String, dynamic> get _profileJson => {
    'firstName': firstName.trim(),
    'lastName': lastName.trim(),
    'email': email.trim(),
    'employmentType': employmentType,
    'positionTitle': positionTitle.trim(),
    'operationalRoleIds': operationalRoleIds.toList(),
    if (hireDate != null) 'hireDate': _dateOnly(hireDate!),
  };

  String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
