class Supplier {
  const Supplier({
    required this.id,
    required this.name,
    required this.isActive,
    this.contactName,
    this.email,
    this.phone,
    this.address,
  });

  factory Supplier.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.trim().isEmpty) {
        throw FormatException('Supplier response is missing $key.');
      }
      return value;
    }

    String? optionalString(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('Supplier response contains an invalid $key.');
      }
      return value;
    }

    final isActive = json['isActive'];
    if (isActive is! bool) {
      throw const FormatException(
        'Supplier response is missing a valid isActive value.',
      );
    }

    return Supplier(
      id: requiredString('id'),
      name: requiredString('name'),
      isActive: isActive,
      contactName: optionalString('contactName'),
      email: optionalString('email'),
      phone: optionalString('phone'),
      address: optionalString('address'),
    );
  }

  final String id;
  final String name;
  final String? contactName;
  final String? email;
  final String? phone;
  final String? address;
  final bool isActive;
}

Map<String, dynamic> supplierCreatePayload({
  required String name,
  required String contactName,
  required String email,
  required String phone,
  required String address,
}) {
  final optionalFields = <String, String>{};

  void addOptionalField(String key, String value) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) optionalFields[key] = trimmed;
  }

  addOptionalField('contactName', contactName);
  addOptionalField('email', email);
  addOptionalField('phone', phone);
  addOptionalField('address', address);

  return {'name': name.trim(), ...optionalFields};
}
