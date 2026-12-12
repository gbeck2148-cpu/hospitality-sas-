class ProcurementApprovalRule {
  const ProcurementApprovalRule({
    required this.id,
    required this.currencyCode,
    required this.minimumAmount,
    required this.priority,
    required this.approvalStep,
    required this.approverRole,
    required this.isActive,
    required this.createdAt,
    this.venueId,
    this.departmentCode,
    this.maximumAmount,
  });

  factory ProcurementApprovalRule.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Approval rule is missing $key.');
      }
      return value;
    }

    double requiredNumber(String key) {
      final value = json[key];
      if (value is! num) {
        throw FormatException('Approval rule has invalid $key.');
      }
      return value.toDouble();
    }

    int requiredInteger(String key) {
      final value = json[key];
      if (value is! num || value % 1 != 0) {
        throw FormatException('Approval rule has invalid $key.');
      }
      return value.toInt();
    }

    String? optionalString(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('Approval rule has invalid $key.');
      }
      return value;
    }

    final maximumAmount = json['maximumAmount'];
    if (maximumAmount != null && maximumAmount is! num) {
      throw const FormatException(
        'Approval rule contains an invalid maximumAmount.',
      );
    }
    final active = json['isActive'];
    if (active is! bool) {
      throw const FormatException('Approval rule contains invalid isActive.');
    }
    final createdAtValue = requiredString('createdAt');
    final createdAt = DateTime.tryParse(createdAtValue);
    if (createdAt == null) {
      throw const FormatException('Approval rule contains invalid createdAt.');
    }
    return ProcurementApprovalRule(
      id: requiredString('id'),
      venueId: optionalString('venueId'),
      departmentCode: optionalString('departmentCode'),
      currencyCode: requiredString('currencyCode'),
      minimumAmount: requiredNumber('minimumAmount'),
      maximumAmount: (maximumAmount as num?)?.toDouble(),
      priority: requiredInteger('priority'),
      approvalStep: requiredInteger('approvalStep'),
      approverRole: requiredString('approverRole'),
      isActive: active,
      createdAt: createdAt,
    );
  }

  final String id;
  final String? venueId;
  final String? departmentCode;
  final String currencyCode;
  final double minimumAmount;
  final double? maximumAmount;
  final int priority;
  final int approvalStep;
  final String approverRole;
  final bool isActive;
  final DateTime createdAt;
}

class ProcurementDelegation {
  const ProcurementDelegation({
    required this.id,
    required this.delegatorUserId,
    required this.delegateUserId,
    required this.validFrom,
    required this.createdByUserId,
    required this.createdAt,
    this.validTo,
  });

  factory ProcurementDelegation.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Approval delegation is missing $key.');
      }
      return value;
    }

    DateTime requiredDate(String key) {
      final value = requiredString(key);
      final date = DateTime.tryParse(value);
      if (date == null) {
        throw FormatException('Approval delegation contains invalid $key.');
      }
      return date;
    }

    DateTime? optionalDate(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('Approval delegation contains invalid $key.');
      }
      final date = DateTime.tryParse(value);
      if (date == null) {
        throw FormatException('Approval delegation contains invalid $key.');
      }
      return date;
    }

    return ProcurementDelegation(
      id: requiredString('id'),
      delegatorUserId: requiredString('delegatorUserId'),
      delegateUserId: requiredString('delegateUserId'),
      validFrom: requiredDate('validFrom'),
      validTo: optionalDate('validTo'),
      createdByUserId: requiredString('createdByUserId'),
      createdAt: requiredDate('createdAt'),
    );
  }

  final String id;
  final String delegatorUserId;
  final String delegateUserId;
  final DateTime validFrom;
  final DateTime? validTo;
  final String createdByUserId;
  final DateTime createdAt;

  bool get canEnd =>
      validTo == null || validTo!.isAfter(DateTime.now().toUtc());
}

class ProcurementTenantUser {
  const ProcurementTenantUser({
    required this.id,
    required this.email,
    required this.role,
    required this.isActive,
  });

  factory ProcurementTenantUser.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final email = json['email'];
    final role = json['role'];
    final isActive = json['isActive'];
    if (id is! String ||
        id.isEmpty ||
        email is! String ||
        email.isEmpty ||
        role is! String ||
        role.isEmpty ||
        isActive is! bool) {
      throw const FormatException('Tenant user response is invalid.');
    }
    return ProcurementTenantUser(
      id: id,
      email: email,
      role: role,
      isActive: isActive,
    );
  }

  final String id;
  final String email;
  final String role;
  final bool isActive;
}

Map<String, dynamic> approvalRuleCreatePayload({
  required String? venueId,
  required String departmentCode,
  required String currencyCode,
  required double minimumAmount,
  required double? maximumAmount,
  required int priority,
  required int approvalStep,
  required String approverRole,
}) {
  final normalizedCurrency = currencyCode.trim().toUpperCase();
  final normalizedRole = approverRole.trim();
  if (venueId != null && venueId.isEmpty ||
      normalizedCurrency.length != 3 ||
      !minimumAmount.isFinite ||
      minimumAmount < 0 ||
      maximumAmount != null &&
          (!maximumAmount.isFinite || maximumAmount <= minimumAmount) ||
      priority < 0 ||
      approvalStep <= 0 ||
      normalizedRole.isEmpty ||
      normalizedRole.length > 80) {
    throw ArgumentError('Approval rule values are invalid.');
  }
  final department = departmentCode.trim();
  return {
    'venueId': venueId,
    'departmentCode': department.isEmpty ? null : department,
    'currencyCode': normalizedCurrency,
    'minimumAmount': minimumAmount,
    'maximumAmount': maximumAmount,
    'priority': priority,
    'approvalStep': approvalStep,
    'approverRole': normalizedRole,
  };
}

Map<String, dynamic> approvalDelegationCreatePayload({
  required String delegatorUserId,
  required String delegateUserId,
  required DateTime validFrom,
  required DateTime? validTo,
}) {
  if (delegatorUserId.isEmpty ||
      delegateUserId.isEmpty ||
      delegatorUserId == delegateUserId ||
      validTo != null && !validTo.isAfter(validFrom)) {
    throw ArgumentError('Delegation identities or dates are invalid.');
  }
  return {
    'delegatorUserId': delegatorUserId,
    'delegateUserId': delegateUserId,
    'validFrom': validFrom.toUtc().toIso8601String(),
    'validTo': validTo?.toUtc().toIso8601String(),
  };
}
