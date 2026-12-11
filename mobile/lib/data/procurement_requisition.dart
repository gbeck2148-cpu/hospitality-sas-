class ProcurementCurrency {
  const ProcurementCurrency({required this.code, required this.name});

  factory ProcurementCurrency.fromJson(Map<String, dynamic> json) {
    final code = json['code'];
    final name = json['name'];
    if (code is! String || code.isEmpty || name is! String || name.isEmpty) {
      throw const FormatException(
        'Currency response is missing its code or name.',
      );
    }
    return ProcurementCurrency(code: code, name: name);
  }

  final String code;
  final String name;
}

class ProcurementRequisitionLine {
  const ProcurementRequisitionLine({
    required this.id,
    required this.inventoryItemId,
    required this.description,
    required this.quantity,
    required this.unit,
    required this.estimatedUnitCost,
    required this.estimatedLineTotal,
    required this.budgetCode,
    required this.costCenterCode,
  });

  factory ProcurementRequisitionLine.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Requisition line is missing $key.');
      }
      return value;
    }

    String? optionalString(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('Requisition line contains invalid $key.');
      }
      return value;
    }

    double requiredNumber(String key) {
      final value = json[key];
      if (value is! num) {
        throw FormatException('Requisition line contains invalid $key.');
      }
      return value.toDouble();
    }

    final inventoryItemId = json['inventoryItemId'];
    if (inventoryItemId != null && inventoryItemId is! String) {
      throw const FormatException(
        'Requisition line contains an invalid inventoryItemId.',
      );
    }
    return ProcurementRequisitionLine(
      id: requiredString('id'),
      inventoryItemId: inventoryItemId as String?,
      description: requiredString('description'),
      quantity: requiredNumber('quantity'),
      unit: optionalString('unit'),
      estimatedUnitCost: requiredNumber('estimatedUnitCost'),
      estimatedLineTotal: requiredNumber('estimatedLineTotal'),
      budgetCode: optionalString('budgetCode'),
      costCenterCode: optionalString('costCenterCode'),
    );
  }

  final String id;
  final String? inventoryItemId;
  final String description;
  final double quantity;
  final String? unit;
  final double estimatedUnitCost;
  final double estimatedLineTotal;
  final String? budgetCode;
  final String? costCenterCode;
}

class ProcurementRequisition {
  const ProcurementRequisition({
    required this.id,
    required this.venueId,
    required this.requestedByUserId,
    required this.currencyCode,
    required this.estimatedTotal,
    required this.title,
    required this.status,
    required this.createdAt,
    this.departmentCode,
    this.costCenterCode,
    this.notes,
    this.submittedAt,
    this.lines = const [],
  });

  factory ProcurementRequisition.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Requisition is missing $key.');
      }
      return value;
    }

    String? optionalString(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('Requisition has invalid $key.');
      }
      return value;
    }

    DateTime requiredDate(String key) {
      final value = requiredString(key);
      final date = DateTime.tryParse(value);
      if (date == null) throw FormatException('Requisition has invalid $key.');
      return date;
    }

    DateTime? optionalDate(String key) {
      final value = optionalString(key);
      if (value == null) return null;
      final date = DateTime.tryParse(value);
      if (date == null) throw FormatException('Requisition has invalid $key.');
      return date;
    }

    double requiredNumber(String key) {
      final value = json[key];
      if (value is! num) throw FormatException('Requisition has invalid $key.');
      return value.toDouble();
    }

    List<ProcurementRequisitionLine> parseLines() {
      final value = json['lines'];
      if (value == null) return const [];
      if (value is! List) {
        throw const FormatException('Requisition contains invalid lines.');
      }
      return value.map((line) {
        if (line is! Map) {
          throw const FormatException('Requisition contains an invalid line.');
        }
        return ProcurementRequisitionLine.fromJson({
          for (final entry in line.entries) entry.key.toString(): entry.value,
        });
      }).toList();
    }

    return ProcurementRequisition(
      id: requiredString('id'),
      venueId: requiredString('venueId'),
      requestedByUserId: requiredString('requestedByUserId'),
      currencyCode: requiredString('currencyCode'),
      estimatedTotal: requiredNumber('estimatedTotal'),
      title: requiredString('title'),
      status: requiredString('status'),
      createdAt: requiredDate('createdAt'),
      departmentCode: optionalString('departmentCode'),
      costCenterCode: optionalString('costCenterCode'),
      notes: optionalString('notes'),
      submittedAt: optionalDate('submittedAt'),
      lines: parseLines(),
    );
  }

  final String id;
  final String venueId;
  final String requestedByUserId;
  final String currencyCode;
  final double estimatedTotal;
  final String title;
  final String status;
  final DateTime createdAt;
  final String? departmentCode;
  final String? costCenterCode;
  final String? notes;
  final DateTime? submittedAt;
  final List<ProcurementRequisitionLine> lines;

  bool canSubmit({required String? actorId}) =>
      actorId != null &&
      requestedByUserId == actorId &&
      status.toLowerCase() == 'draft';
}

class ProcurementApproval {
  const ProcurementApproval({
    required this.id,
    required this.documentId,
    required this.approvalStep,
    required this.approverRole,
    required this.title,
    required this.venueId,
    required this.currencyCode,
    required this.estimatedTotal,
    required this.requestedByUserId,
    this.departmentCode,
    this.costCenterCode,
    this.submittedAt,
  });

  factory ProcurementApproval.fromJson(Map<String, dynamic> json) {
    final requisition = json['requisition'];
    if (requisition is! Map) {
      throw const FormatException(
        'Approval response is missing its requisition.',
      );
    }
    final requisitionJson = <String, dynamic>{
      for (final entry in requisition.entries)
        entry.key.toString(): entry.value,
    };

    String requiredString(Map<String, dynamic> source, String key) {
      final value = source[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Approval response is missing $key.');
      }
      return value;
    }

    double requiredNumber(String key) {
      final value = requisitionJson[key];
      if (value is! num) {
        throw FormatException('Approval response contains invalid $key.');
      }
      return value.toDouble();
    }

    final step = json['approvalStep'];
    if (step is! num) {
      throw const FormatException(
        'Approval response contains invalid approvalStep.',
      );
    }
    final submittedAt = requisitionJson['submittedAt'];
    if (submittedAt != null && submittedAt is! String) {
      throw const FormatException(
        'Approval response contains invalid submittedAt.',
      );
    }
    final parsedSubmittedAt = submittedAt == null
        ? null
        : DateTime.tryParse(submittedAt as String);
    if (submittedAt != null && parsedSubmittedAt == null) {
      throw const FormatException(
        'Approval response contains invalid submittedAt.',
      );
    }

    String? optionalRequisitionString(String key) {
      final value = requisitionJson[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('Approval response contains invalid $key.');
      }
      return value;
    }

    return ProcurementApproval(
      id: requiredString(json, 'id'),
      documentId: requiredString(json, 'documentId'),
      approvalStep: step.toInt(),
      approverRole: requiredString(json, 'approverRole'),
      title: requiredString(requisitionJson, 'title'),
      venueId: requiredString(requisitionJson, 'venueId'),
      currencyCode: requiredString(requisitionJson, 'currencyCode'),
      estimatedTotal: requiredNumber('estimatedTotal'),
      requestedByUserId: requiredString(requisitionJson, 'requestedByUserId'),
      departmentCode: optionalRequisitionString('departmentCode'),
      costCenterCode: optionalRequisitionString('costCenterCode'),
      submittedAt: parsedSubmittedAt,
    );
  }

  final String id;
  final String documentId;
  final int approvalStep;
  final String approverRole;
  final String title;
  final String venueId;
  final String currencyCode;
  final double estimatedTotal;
  final String requestedByUserId;
  final String? departmentCode;
  final String? costCenterCode;
  final DateTime? submittedAt;
}

class ProcurementRequisitionLineDraft {
  const ProcurementRequisitionLineDraft({
    required this.inventoryItemId,
    required this.description,
    required this.quantity,
    required this.unit,
    required this.estimatedUnitCost,
    required this.budgetCode,
    required this.costCenterCode,
  });

  final String inventoryItemId;
  final String description;
  final double quantity;
  final String unit;
  final double estimatedUnitCost;
  final String budgetCode;
  final String costCenterCode;
}

Map<String, dynamic> procurementRequisitionCreatePayload({
  required String venueId,
  required String currencyCode,
  required String title,
  required String notes,
  required String departmentCode,
  required String costCenterCode,
  required List<ProcurementRequisitionLineDraft> lines,
}) {
  final normalizedTitle = title.trim();
  final normalizedNotes = notes.trim();
  final lineItemIds = <String>{};
  if (venueId.isEmpty ||
      currencyCode.trim().isEmpty ||
      normalizedTitle.isEmpty ||
      normalizedTitle.length > 160 ||
      normalizedNotes.length > 2000 ||
      lines.isEmpty ||
      lines.length > 500) {
    throw ArgumentError('Requisition header or lines are invalid.');
  }
  for (final line in lines) {
    final description = line.description.trim();
    if (line.inventoryItemId.isEmpty ||
        !lineItemIds.add(line.inventoryItemId) ||
        description.isEmpty ||
        description.length > 250 ||
        !line.quantity.isFinite ||
        !line.estimatedUnitCost.isFinite ||
        !_hasAtMostFourDecimalPlaces(line.quantity) ||
        !_hasAtMostFourDecimalPlaces(line.estimatedUnitCost) ||
        line.quantity <= 0 ||
        line.estimatedUnitCost < 0 ||
        line.budgetCode.trim().length > 80 ||
        line.costCenterCode.trim().length > 80) {
      throw ArgumentError('Requisition line values are invalid.');
    }
  }

  String? normalize(String value) => value.trim().isEmpty ? null : value.trim();

  return {
    'venueId': venueId,
    'currencyCode': currencyCode.trim().toUpperCase(),
    'title': normalizedTitle,
    'notes': normalize(notes),
    'departmentCode': normalize(departmentCode),
    'costCenterCode': normalize(costCenterCode),
    'lines': [
      for (final line in lines)
        {
          'inventoryItemId': line.inventoryItemId,
          'description': line.description.trim(),
          'quantity': line.quantity,
          'unit': normalize(line.unit),
          'estimatedUnitCost': line.estimatedUnitCost,
          'budgetCode': normalize(line.budgetCode),
          'costCenterCode': normalize(line.costCenterCode),
        },
    ],
  };
}

bool _hasAtMostFourDecimalPlaces(double value) =>
    (value * 10000 - (value * 10000).round()).abs() < 0.000001;
