import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class MultiVenueCatalogScreen extends StatefulWidget {
  const MultiVenueCatalogScreen({
    super.key,
    required this.session,
    required this.venues,
    this.initialVenueId,
    this.api,
  });

  final MobileSession session;
  final List<Map<String, dynamic>> venues;
  final String? initialVenueId;
  final HospitalityApi? api;

  @override
  State<MultiVenueCatalogScreen> createState() =>
      _MultiVenueCatalogScreenState();
}

class _MultiVenueCatalogScreenState extends State<MultiVenueCatalogScreen> {
  static const _allVenuesScope = '__all_venues__';

  final _idController = TextEditingController();
  final _skuController = TextEditingController();
  final _nameController = TextEditingController();
  final _payloadController = TextEditingController();
  List<Map<String, dynamic>> _kpis = [];
  String? _itemType;
  String? _exportFormat;
  String? _exportVenueScope;
  bool _exportScopeChosen = false;
  bool _loading = true;
  bool _saving = false;
  bool _publishing = false;
  bool _exporting = false;
  String? _error;
  String? _notice;
  String? _publishSummary;
  late final HospitalityApi _api;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? hospitalityApi;
    _exportVenueScope = widget.initialVenueId;
    _exportScopeChosen = widget.initialVenueId != null;
    _loadKpis();
  }

  @override
  void dispose() {
    _idController.dispose();
    _skuController.dispose();
    _nameController.dispose();
    _payloadController.dispose();
    super.dispose();
  }

  String _venueName(Map<String, dynamic> venue) =>
      venue['name']?.toString() ?? venue['displayName']?.toString() ?? 'Venue';

  Future<void> _loadKpis() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final kpis = await _api.getRows(
        'multi-venue/catalog/kpis',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (mounted) {
        setState(() {
          _kpis = kpis;
          _loading = false;
        });
      }
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not load catalog KPIs: $error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _saveItem() async {
    if (_nameController.text.trim().isEmpty) {
      setState(() => _error = 'Enter a catalog item name.');
      return;
    }
    final itemType = _itemType;
    if (itemType == null) {
      setState(() => _error = 'Select a catalog item type.');
      return;
    }
    dynamic payload;
    try {
      payload = jsonDecode(_payloadController.text);
      if (payload is! Map) {
        setState(() => _error = 'Default payload must be a JSON object.');
        return;
      }
    } on FormatException catch (error) {
      setState(
        () => _error = 'Default payload is not valid JSON: ${error.message}',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
      _publishSummary = null;
    });
    try {
      final response = await _api.postJson(
        'multi-venue/catalog/items',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'id': _idController.text.trim().isEmpty
              ? null
              : _idController.text.trim(),
          'sku': _skuController.text.trim().isEmpty
              ? null
              : _skuController.text.trim(),
          'name': _nameController.text.trim(),
          'itemType': itemType,
          'defaultPayload': payload,
        },
      );
      if (!mounted) return;
      final id = response is Map ? response['id']?.toString() : null;
      setState(() {
        if (id != null && id.isNotEmpty) _idController.text = id;
        _notice = id == null
            ? 'Catalog item saved.'
            : 'Catalog item saved. Its ID is ready to publish.';
      });
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not save catalog item: $error');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _publishItem() async {
    final id = _idController.text.trim();
    if (id.isEmpty) {
      setState(() => _error = 'Create an item or enter its catalog item ID.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Publish to all venues?'),
        content: const Text(
          'This publishes the catalog default to every venue while preserving venue overrides.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Publish'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _publishing = true;
      _error = null;
      _notice = null;
      _publishSummary = null;
    });
    try {
      final response = await _api.postJson(
        'multi-venue/catalog/items/$id/publish',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      final states = response is List
          ? response.whereType<Map>().toList()
          : const <Map>[];
      final conflicts = states.fold<int>(
        0,
        (count, state) =>
            count +
            ((state['conflictFields'] is List)
                ? (state['conflictFields'] as List).length
                : 0),
      );
      if (mounted) {
        setState(() {
          _publishSummary =
              'Published to ${states.length} venue${states.length == 1 ? '' : 's'}'
              '${conflicts > 0 ? ' with $conflicts override conflict${conflicts == 1 ? '' : 's'} to review' : ' with no override conflicts'}.';
        });
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not publish catalog item: $error');
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  String _csvCell(Object? value) {
    final text = value is String ? value : jsonEncode(value);
    return '"${text.replaceAll('"', '""')}"';
  }

  Future<void> _exportKpis() async {
    if (_kpis.isEmpty) {
      setState(() => _error = 'There are no KPI definitions to export.');
      return;
    }
    final exportFormat = _exportFormat;
    if (exportFormat == null || !_exportScopeChosen) {
      setState(
        () => _error = 'Choose a file format and venue scope before exporting.',
      );
      return;
    }
    setState(() {
      _exporting = true;
      _error = null;
      _notice = null;
    });
    try {
      final scope = {
        'catalog': 'multi-venue',
        'venueId': _exportVenueScope == _allVenuesScope
            ? null
            : _exportVenueScope,
        'kpiCount': _kpis.length,
      };
      final query = <String, String>{
        'reportType': 'multi-venue-catalog-kpis',
        'exportFormat': exportFormat,
        ...?(_exportVenueScope == null || _exportVenueScope == _allVenuesScope
            ? null
            : {'venueId': _exportVenueScope!}),
      };
      await _api.postJson(
        'multi-venue/catalog/report-export-audit',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: query,
        body: scope,
      );
      final String contents;
      final String mimeType;
      if (exportFormat == 'csv') {
        const fields = ['kpiKey', 'name', 'formula', 'unit', 'definition'];
        contents = [
          fields.map(_csvCell).join(','),
          ..._kpis.map(
            (row) => fields.map((field) => _csvCell(row[field])).join(','),
          ),
        ].join('\r\n');
        mimeType = 'text/csv';
      } else {
        contents = const JsonEncoder.withIndent(
          '  ',
        ).convert({'scope': scope, 'definitions': _kpis});
        mimeType = 'application/json';
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(contents)),
              name: 'multi-venue-catalog-kpis.$exportFormat',
              mimeType: mimeType,
            ),
          ],
          subject: 'Multi-venue catalog KPI export',
        ),
      );
      if (mounted) {
        setState(
          () => _notice = 'Export shared and recorded in the audit log.',
        );
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not export catalog KPIs: $error');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Multi-venue catalog'),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Catalog item'),
            Tab(text: 'Publish'),
            Tab(text: 'Export'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              children: [
                _buildItemForm(),
                _buildPublishForm(),
                _buildExportForm(),
              ],
            ),
    ),
  );

  Widget _feedback() {
    if (_error == null && _notice == null) return const SizedBox.shrink();
    final isError = _error != null;
    return Padding(
      padding: const EdgeInsets.only(top: MobileSpacing.fieldInset),
      child: Text(
        _error ?? _notice!,
        style: TextStyle(
          color: isError
              ? Theme.of(context).colorScheme.error
              : Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _buildItemForm() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.lg),
    children: [
      Text(
        'Create or update a shared item',
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: MobileSpacing.xs),
      const Text(
        'This API does not expose a catalog-item directory. Save a new item here, or enter an existing item ID to update it.',
      ),
      const SizedBox(height: MobileSpacing.lg),
      TextField(
        controller: _idController,
        decoration: const InputDecoration(
          labelText: 'Catalog item ID (optional)',
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      TextField(
        controller: _nameController,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Name'),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      TextField(
        controller: _skuController,
        decoration: const InputDecoration(labelText: 'SKU (optional)'),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      DropdownButtonFormField<String>(
        key: const ValueKey('multi-venue-item-type'),
        initialValue: _itemType,
        decoration: const InputDecoration(labelText: 'Catalog type'),
        items: const ['Inventory', 'Recipe', 'Menu', 'Supplier', 'PriceList']
            .map((type) => DropdownMenuItem(value: type, child: Text(type)))
            .toList(),
        onChanged: (value) => setState(() => _itemType = value),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      TextField(
        controller: _payloadController,
        minLines: 5,
        maxLines: 10,
        keyboardType: TextInputType.multiline,
        decoration: const InputDecoration(
          labelText: 'Default payload (JSON object)',
          alignLabelWithHint: true,
        ),
      ),
      _feedback(),
      const SizedBox(height: MobileSpacing.sectionTop),
      FilledButton.icon(
        onPressed: _saving ? null : _saveItem,
        icon: _saving
            ? const SizedBox(
                width: MobileSpacing.sectionTop,
                height: MobileSpacing.sectionTop,
                child: CircularProgressIndicator(
                  strokeWidth: MobileLayout.progressStrokeWidth,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.save_outlined),
        label: Text(_saving ? 'Saving…' : 'Save catalog item'),
      ),
    ],
  );

  Widget _buildPublishForm() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.lg),
    children: [
      Text(
        'Publish to venues',
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: MobileSpacing.xs),
      const Text(
        'Publishing applies the shared default to all venues and reports fields that conflict with local overrides.',
      ),
      const SizedBox(height: MobileSpacing.lg),
      TextField(
        controller: _idController,
        decoration: const InputDecoration(labelText: 'Catalog item ID'),
      ),
      _feedback(),
      if (_publishSummary != null) ...[
        const SizedBox(height: MobileSpacing.sm),
        Text(_publishSummary!),
      ],
      const SizedBox(height: MobileSpacing.sectionTop),
      FilledButton.icon(
        onPressed: _publishing ? null : _publishItem,
        icon: _publishing
            ? const SizedBox(
                width: MobileSpacing.sectionTop,
                height: MobileSpacing.sectionTop,
                child: CircularProgressIndicator(
                  strokeWidth: MobileLayout.progressStrokeWidth,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.publish_outlined),
        label: Text(_publishing ? 'Publishing…' : 'Publish catalog item'),
      ),
    ],
  );

  Widget _buildExportForm() => ListView(
    padding: const EdgeInsets.all(MobileSpacing.lg),
    children: [
      Text(
        'Export KPI definitions',
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: MobileSpacing.xs),
      Text(
        '${_kpis.length} KPI definition${_kpis.length == 1 ? '' : 's'} are available to export. The file is shared from your device and the requested scope is recorded in the audit log.',
      ),
      const SizedBox(height: MobileSpacing.lg),
      DropdownButtonFormField<String?>(
        key: const ValueKey('multi-venue-export-scope'),
        initialValue: _exportScopeChosen ? _exportVenueScope : null,
        decoration: const InputDecoration(labelText: 'Venue scope'),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('Choose venue scope'),
          ),
          const DropdownMenuItem<String?>(
            value: _allVenuesScope,
            child: Text('All venues'),
          ),
          ...widget.venues.map(
            (venue) => DropdownMenuItem<String?>(
              value:
                  venue['id']?.toString() ?? venue['venueId']?.toString() ?? '',
              child: Text(_venueName(venue)),
            ),
          ),
        ],
        onChanged: (value) => setState(() {
          _exportVenueScope = value;
          _exportScopeChosen = value != null;
        }),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      DropdownButtonFormField<String>(
        initialValue: _exportFormat,
        decoration: const InputDecoration(labelText: 'File format'),
        items: const [
          DropdownMenuItem(value: 'json', child: Text('JSON')),
          DropdownMenuItem(value: 'csv', child: Text('CSV')),
        ],
        onChanged: (value) => setState(() => _exportFormat = value),
      ),
      _feedback(),
      const SizedBox(height: MobileSpacing.sectionTop),
      FilledButton.icon(
        onPressed: _exporting || _kpis.isEmpty ? null : _exportKpis,
        icon: _exporting
            ? const SizedBox(
                width: MobileSpacing.sectionTop,
                height: MobileSpacing.sectionTop,
                child: CircularProgressIndicator(
                  strokeWidth: MobileLayout.progressStrokeWidth,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.ios_share_outlined),
        label: Text(_exporting ? 'Preparing export…' : 'Export and share'),
      ),
      const SizedBox(height: MobileSpacing.lg),
      Text('KPI definitions', style: Theme.of(context).textTheme.titleMedium),
      if (_kpis.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: MobileSpacing.md),
          child: Text('No KPI definitions are available.'),
        )
      else
        for (final kpi in _kpis)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              kpi['name']?.toString() ?? kpi['kpiKey']?.toString() ?? 'KPI',
            ),
            subtitle: Text(
              [
                if (kpi['formula'] != null) kpi['formula'].toString(),
                if (kpi['unit'] != null) 'Unit: ${kpi['unit']}',
              ].join(' · '),
            ),
          ),
    ],
  );
}
