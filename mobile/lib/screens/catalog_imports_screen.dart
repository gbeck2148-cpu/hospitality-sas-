import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/catalog_csv.dart';
import '../data/hospitality_api.dart';

class CatalogImportsScreen extends StatefulWidget {
  const CatalogImportsScreen({
    super.key,
    required this.session,
    required this.venueId,
  });

  final MobileSession session;
  final String? venueId;

  @override
  State<CatalogImportsScreen> createState() => _CatalogImportsScreenState();
}

class _CatalogImportsScreenState extends State<CatalogImportsScreen> {
  final _csv = TextEditingController();
  _CatalogImportType _type = _catalogImportTypes.first;
  Map<String, dynamic>? _preview;
  String? _message;
  bool _isError = false;
  bool _busy = false;

  @override
  void dispose() {
    _csv.dispose();
    super.dispose();
  }

  Future<void> _createPreview() async {
    if (_type.requiresVenue && widget.venueId == null) {
      _setMessage(
        'Select a venue before importing this catalog type.',
        error: true,
      );
      return;
    }
    if (_csv.text.length > 10 * 1024 * 1024) {
      _setMessage('The pasted CSV exceeds the 10 MB limit.', error: true);
      return;
    }

    setState(() {
      _busy = true;
      _preview = null;
      _message = null;
    });
    try {
      final rows = parseCatalogCsv(_csv.text);
      if (rows.length > 500) {
        throw const FormatException('Imports are limited to 500 rows.');
      }
      final response = await hospitalityApi.postJson(
        'catalog-imports/preview',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'importType': _type.value,
          'fileName': 'mobile-import.csv',
          'venueId': _type.requiresVenue ? widget.venueId : null,
          'rows': rows,
        },
      );
      if (response is! Map) {
        throw const ApiFailure('The import preview response was invalid.');
      }
      final preview = Map<String, dynamic>.from(response);
      if (preview['batchId'] is! String || preview['rows'] is! List) {
        throw const ApiFailure('The import preview response was incomplete.');
      }
      if (!mounted) return;
      final errorCount = _intValue(preview['errorRows']) ?? 0;
      setState(() {
        _preview = preview;
        _message = errorCount == 0
            ? 'Preview validated. Review the rows before applying.'
            : '$errorCount row(s) need attention before they can be applied.';
        _isError = errorCount > 0;
      });
    } catch (error) {
      if (mounted) _setMessage(error.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyImport() async {
    final preview = _preview;
    if (preview == null || (_intValue(preview['errorRows']) ?? 1) > 0) return;
    final totalRows = _intValue(preview['totalRows']) ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apply catalog import?'),
        content: Text('Apply $totalRows ${_type.label.toLowerCase()} rows?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apply import'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await hospitalityApi.postJson(
        'catalog-imports/${preview['batchId']}/apply',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      if (!mounted) return;
      setState(() {
        _preview = null;
        _csv.clear();
        _message = '$totalRows row(s) applied successfully.';
        _isError = false;
      });
    } catch (error) {
      if (mounted) _setMessage(error.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setMessage(String message, {required bool error}) {
    setState(() {
      _message = message;
      _isError = error;
    });
  }

  void _resetPreview() {
    setState(() {
      _preview = null;
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Catalog imports')),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'Paste CSV data, validate it with the tenant API, then apply only after reviewing the preview.',
          style: TextStyle(color: Color(0xFF58657A), height: 1.45),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<_CatalogImportType>(
          initialValue: _type,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Import type'),
          items: [
            for (final type in _catalogImportTypes)
              DropdownMenuItem(value: type, child: Text(type.label)),
          ],
          onChanged: _busy
              ? null
              : (value) {
                  if (value == null) return;
                  setState(() => _type = value);
                  _resetPreview();
                },
        ),
        if (_type.requiresVenue) ...[
          const SizedBox(height: 10),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Selected venue'),
            child: Text(widget.venueId ?? 'No venue selected'),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _csv,
          minLines: 8,
          maxLines: 14,
          onChanged: (_) => _resetPreview(),
          decoration: InputDecoration(
            labelText: 'CSV content',
            hintText: _type.headers.join(','),
            helperText: 'Up to 500 data rows and 10 MB.',
            alignLabelWithHint: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy ? null : _createPreview,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.fact_check_outlined),
          label: Text(_busy ? 'Validating…' : 'Validate and preview'),
        ),
        if (_message != null) ...[
          const SizedBox(height: 12),
          _ImportMessage(message: _message!, isError: _isError),
        ],
        if (_preview != null) ...[
          const SizedBox(height: 18),
          _previewSummary(_preview!),
          const SizedBox(height: 8),
          for (final row in (_preview!['rows'] as List))
            if (row is Map) _previewRow(Map<String, dynamic>.from(row)),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy || (_intValue(_preview!['errorRows']) ?? 1) > 0
                ? null
                : _applyImport,
            icon: const Icon(Icons.publish_outlined),
            label: Text(_busy ? 'Applying…' : 'Confirm and apply'),
          ),
        ],
      ],
    ),
  );

  Widget _previewSummary(Map<String, dynamic> preview) {
    final valid = _intValue(preview['validRows']) ?? 0;
    final errors = _intValue(preview['errorRows']) ?? 0;
    final total = _intValue(preview['totalRows']) ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _stringValue(preview['fileName']) ?? 'Import preview',
              style: const TextStyle(
                color: enamel,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text('$valid valid · $errors need review · $total total'),
          ],
        ),
      ),
    );
  }

  Widget _previewRow(Map<String, dynamic> row) {
    final rowNumber = row['rowNumber'] ?? '?';
    final action = _stringValue(row['action']) ?? 'review';
    final values = row['values'] is Map
        ? Map<String, dynamic>.from(row['values'] as Map)
        : const <String, dynamic>{};
    final errors = row['errors'] is List
        ? (row['errors'] as List).map((error) => error.toString()).toList()
        : const <String>[];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Row $rowNumber · $action',
              style: const TextStyle(
                color: enamel,
                fontWeight: FontWeight.w700,
              ),
            ),
            for (final field in values.entries)
              Text(
                '${field.key}: ${field.value ?? '—'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF58657A), fontSize: 12),
              ),
            for (final error in errors)
              Text(
                error,
                style: const TextStyle(color: Color(0xFFB42318), fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}

class _CatalogImportType {
  const _CatalogImportType(
    this.value,
    this.label,
    this.headers, {
    this.requiresVenue = false,
  });

  final String value;
  final String label;
  final List<String> headers;
  final bool requiresVenue;
}

const _catalogImportTypes = [
  _CatalogImportType('inventory_items', 'Inventory items', [
    'sku',
    'name',
    'unit',
    'current_quantity',
    'reorder_threshold',
    'unit_cost',
    'category',
  ], requiresVenue: true),
  _CatalogImportType('inventory_categories', 'Inventory categories', [
    'name',
  ], requiresVenue: true),
  _CatalogImportType('menu_categories', 'Meal / menu categories', [
    'name',
    'display_order',
  ], requiresVenue: true),
  _CatalogImportType('menu_items', 'Storefront products / menu items', [
    'sku',
    'name',
    'description',
    'category',
    'price',
    'image_url',
  ], requiresVenue: true),
  _CatalogImportType('contract_meal_plans', 'Corporate meal plans', [
    'name',
    'description',
    'entity_type',
    'billing_mode',
    'credit_limit',
    'currency',
    'allowance_amount',
    'allowance_period',
    'allow_excess_copay',
    'cutoff_hours_before',
    'meal_times_per_week',
    'meal_times_per_month',
    'active_days',
    'is_active',
  ]),
  _CatalogImportType('meal_plan_schedules', 'Meal plan schedules', [
    'name',
    'valid_from',
    'valid_to',
    'active_days',
    'meal_type',
    'shift_pattern',
    'menu_item_name',
    'menu_item_price',
    'menu_item_description',
  ]),
];

class _ImportMessage extends StatelessWidget {
  const _ImportMessage({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: isError ? const Color(0xFFFFF1F0) : const Color(0xFFE6F4F1),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Text(
      message,
      style: TextStyle(
        color: isError ? const Color(0xFFB42318) : const Color(0xFF17685F),
      ),
    ),
  );
}

int? _intValue(dynamic value) => value is num ? value.toInt() : null;

String? _stringValue(dynamic value) =>
    value is String && value.trim().isNotEmpty ? value : null;
