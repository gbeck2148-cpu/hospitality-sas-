class PurchaseOrderLine {
  const PurchaseOrderLine({
    required this.id,
    required this.inventoryItemId,
    required this.itemName,
    required this.quantityOrdered,
    required this.quantityReceived,
    required this.unitCost,
  });

  factory PurchaseOrderLine.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Purchase-order line is missing $key.');
      }
      return value;
    }

    double requiredNumber(String key) {
      final value = json[key];
      if (value is! num) {
        throw FormatException('Purchase-order line contains an invalid $key.');
      }
      return value.toDouble();
    }

    return PurchaseOrderLine(
      id: requiredString('id'),
      inventoryItemId: requiredString('inventoryItemId'),
      itemName: requiredString('itemName'),
      quantityOrdered: requiredNumber('quantityOrdered'),
      quantityReceived: requiredNumber('quantityReceived'),
      unitCost: requiredNumber('unitCost'),
    );
  }

  final String id;
  final String inventoryItemId;
  final String itemName;
  final double quantityOrdered;
  final double quantityReceived;
  final double unitCost;

  double get remaining =>
      (quantityOrdered - quantityReceived).clamp(0, double.infinity);
}

class PurchaseOrder {
  const PurchaseOrder({
    required this.id,
    required this.supplierId,
    required this.supplierName,
    required this.currencyCode,
    required this.status,
    required this.totalCost,
    required this.expectedDeliveryDate,
    required this.createdAt,
    this.receivedAt,
    this.notes,
    this.lines = const [],
  });

  factory PurchaseOrder.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Purchase order is missing $key.');
      }
      return value;
    }

    DateTime requiredDate(String key) {
      final value = requiredString(key);
      final date = DateTime.tryParse(value);
      if (date == null) {
        throw FormatException('Purchase order contains an invalid $key.');
      }
      return date;
    }

    final totalCost = json['totalCost'];
    if (totalCost is! num) {
      throw const FormatException(
        'Purchase order contains an invalid totalCost.',
      );
    }
    List<PurchaseOrderLine> parseLines(Object? value) {
      if (value == null) return const [];
      if (value is! List) {
        throw const FormatException('Purchase order contains invalid lines.');
      }
      return value.map((line) {
        if (line is! Map) {
          throw const FormatException(
            'Purchase order contains an invalid line.',
          );
        }
        final lineJson = <String, dynamic>{
          for (final entry in line.entries) entry.key.toString(): entry.value,
        };
        return PurchaseOrderLine.fromJson(lineJson);
      }).toList();
    }

    DateTime? optionalDate(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String) {
        throw FormatException('Purchase order contains an invalid $key.');
      }
      final date = DateTime.tryParse(value);
      if (date == null) {
        throw FormatException('Purchase order contains an invalid $key.');
      }
      return date;
    }

    return PurchaseOrder(
      id: requiredString('id'),
      supplierId: requiredString('supplierId'),
      supplierName: requiredString('supplierName'),
      currencyCode: requiredString('currencyCode'),
      status: requiredString('status'),
      totalCost: totalCost.toDouble(),
      expectedDeliveryDate: requiredDate('expectedDeliveryDate'),
      createdAt: requiredDate('createdAt'),
      receivedAt: optionalDate('receivedAt'),
      notes: json['notes'] as String?,
      lines: parseLines(json['lines']),
    );
  }

  final String id;
  final String supplierId;
  final String supplierName;
  final String currencyCode;
  final String status;
  final double totalCost;
  final DateTime expectedDeliveryDate;
  final DateTime createdAt;
  final DateTime? receivedAt;
  final String? notes;
  final List<PurchaseOrderLine> lines;

  bool canSubmit({required bool canManage}) =>
      canManage && status.toLowerCase() == 'draft';

  bool canReceive({required bool canManage}) =>
      canManage && status.toLowerCase() == 'submitted';

  bool canCancel({required bool canManage}) =>
      canManage &&
      (status.toLowerCase() == 'draft' || status.toLowerCase() == 'submitted');
}

class PurchaseOrderLineDraft {
  const PurchaseOrderLineDraft({
    required this.inventoryItemId,
    required this.quantityOrdered,
    required this.unitCost,
  });

  final String inventoryItemId;
  final double quantityOrdered;
  final double unitCost;
}

class PurchaseReceiptLineDraft {
  const PurchaseReceiptLineDraft({
    required this.purchaseOrderLineId,
    required this.quantityReceived,
    required this.quantityAccepted,
    required this.rejectionNotes,
  });

  final String purchaseOrderLineId;
  final double quantityReceived;
  final double quantityAccepted;
  final String rejectionNotes;
}

Map<String, dynamic> purchaseOrderCreatePayload({
  required String venueId,
  required String supplierId,
  required DateTime expectedDeliveryDate,
  required String notes,
  required List<PurchaseOrderLineDraft> lines,
}) {
  final deliveryDate = DateTime.utc(
    expectedDeliveryDate.year,
    expectedDeliveryDate.month,
    expectedDeliveryDate.day,
  );
  final trimmedNotes = notes.trim();
  return {
    'venueId': venueId,
    'supplierId': supplierId,
    'expectedDeliveryDate': deliveryDate.toIso8601String(),
    if (trimmedNotes.isNotEmpty) 'notes': trimmedNotes,
    'lines': [
      for (final line in lines)
        {
          'inventoryItemId': line.inventoryItemId,
          'quantityOrdered': line.quantityOrdered,
          'unitCost': line.unitCost,
        },
    ],
  };
}

Map<String, dynamic> purchaseReceiptPayload({
  required String idempotencyKey,
  required DateTime receiptDate,
  required List<PurchaseReceiptLineDraft> lines,
}) {
  if (!RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  ).hasMatch(idempotencyKey)) {
    throw ArgumentError.value(idempotencyKey, 'idempotencyKey');
  }
  final receivedLines = lines
      .where((line) => line.quantityReceived > 0)
      .toList();
  if (receivedLines.isEmpty) {
    throw ArgumentError('Receive a positive quantity for at least one line.');
  }
  final seenIds = <String>{};
  for (final line in receivedLines) {
    if (!seenIds.add(line.purchaseOrderLineId) ||
        !line.quantityReceived.isFinite ||
        !line.quantityAccepted.isFinite ||
        !_hasAtMostFourDecimalPlaces(line.quantityReceived) ||
        !_hasAtMostFourDecimalPlaces(line.quantityAccepted) ||
        line.quantityAccepted < 0 ||
        line.quantityAccepted > line.quantityReceived ||
        (line.quantityAccepted < line.quantityReceived &&
            line.rejectionNotes.trim().isEmpty)) {
      throw ArgumentError('Receipt quantities or quality notes are invalid.');
    }
  }

  return {
    'idempotencyKey': idempotencyKey,
    'receiptDate':
        '${receiptDate.year.toString().padLeft(4, '0')}-'
        '${receiptDate.month.toString().padLeft(2, '0')}-'
        '${receiptDate.day.toString().padLeft(2, '0')}',
    'closeWithShortage': false,
    'lines': [
      for (final line in receivedLines)
        {
          'purchaseOrderLineId': line.purchaseOrderLineId,
          'quantityReceived': line.quantityReceived,
          'quantityAccepted': line.quantityAccepted,
          'rejectionNotes': line.rejectionNotes.trim().isEmpty
              ? null
              : line.rejectionNotes.trim(),
        },
    ],
  };
}

bool _hasAtMostFourDecimalPlaces(double value) =>
    (value * 10000 - (value * 10000).round()).abs() < 0.000001;
