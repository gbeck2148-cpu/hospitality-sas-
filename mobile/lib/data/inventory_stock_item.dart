class InventoryStockItem {
  const InventoryStockItem({
    required this.id,
    required this.name,
    required this.unit,
  });

  factory InventoryStockItem.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) {
      throw const FormatException(
        'Inventory response is missing an item ID or name.',
      );
    }
    return InventoryStockItem(
      id: id,
      name: name,
      unit: json['unit'] is String ? json['unit'] as String : '',
    );
  }

  final String id;
  final String name;
  final String unit;
}
