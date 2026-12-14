import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/hospitality_api.dart';
import '../ui/mobile_theme.dart';

class IncentiveEligibilityScreen extends StatefulWidget {
  const IncentiveEligibilityScreen({
    super.key,
    required this.session,
    required this.venueId,
    this.api,
  });

  final MobileSession session;
  final String venueId;
  final HospitalityApi? api;

  @override
  State<IncentiveEligibilityScreen> createState() =>
      _IncentiveEligibilityScreenState();
}

class _IncentiveEligibilityScreenState
    extends State<IncentiveEligibilityScreen> {
  static const _targetTypes = {
    'MenuItem': 'Menu item',
    'ReservationPackage': 'Reservation package',
    'TourismPackage': 'Tourism package',
  };

  bool _loading = true;
  bool _loadingEligibility = false;
  bool _saving = false;
  String? _error;
  String? _notice;
  String? _targetType;
  String? _targetId;
  Map<String, List<Map<String, dynamic>>> _targets = {};
  List<Map<String, dynamic>> _promotions = [];
  List<Map<String, dynamic>> _loyaltyPrograms = [];
  Set<String> _selectedPromotionIds = {};
  Set<String> _selectedLoyaltyProgramIds = {};
  bool _acceptGiftCards = false;
  bool _giftCardsAvailable = false;
  late final HospitalityApi _api;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? hospitalityApi;
    _load();
  }

  List<Map<String, dynamic>> _rows(dynamic value) {
    if (value is! List) return [];
    return value.whereType<Map>().map(_stringMap).toList();
  }

  Map<String, dynamic> _stringMap(Map value) =>
      value.map((key, value) => MapEntry(key.toString(), value));

  String _string(Map<String, dynamic> row, String key) =>
      row[key]?.toString() ?? '';

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final venueQuery = {'venueId': widget.venueId};
      final results = await Future.wait([
        _api.getRows(
          'menu-items',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: {...venueQuery, 'page': '1', 'pageSize': '100'},
        ),
        _api.getRows(
          'reservations/venues/${widget.venueId}/service-packages',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        _api.getRows(
          'tourism/packages',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        _api.getJson(
          'incentive-eligibilities/options',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: venueQuery,
        ),
      ]);
      final options = results[3];
      if (options is! Map) {
        throw const ApiFailure('The incentive options response was invalid.');
      }
      final targets = <String, List<Map<String, dynamic>>>{
        'MenuItem': results[0] as List<Map<String, dynamic>>,
        'ReservationPackage': results[1] as List<Map<String, dynamic>>,
        'TourismPackage': results[2] as List<Map<String, dynamic>>,
      };
      setState(() {
        _targets = targets;
        _promotions = _rows(options['promotions']);
        _loyaltyPrograms = _rows(options['loyaltyPrograms']);
        _giftCardsAvailable = options['giftCardsAvailable'] == true;
        _targetId = null;
        _selectedPromotionIds = {};
        _selectedLoyaltyProgramIds = {};
        _acceptGiftCards = false;
        _loading = false;
      });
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
          _error = 'Could not load incentive options: $error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadEligibility(String targetId) async {
    final targetType = _targetType;
    if (targetType == null) return;
    setState(() {
      _loadingEligibility = true;
      _error = null;
      _notice = null;
    });
    try {
      final response = await _api.getJson(
        'incentive-eligibilities',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'targetType': targetType, 'targetId': targetId},
      );
      if (response is! Map) {
        throw const ApiFailure('The eligibility response was invalid.');
      }
      setState(() {
        _selectedPromotionIds = _ids(response['promotionIds']);
        _selectedLoyaltyProgramIds = _ids(response['loyaltyProgramIds']);
        _acceptGiftCards = response['acceptGiftCards'] == true;
        _loadingEligibility = false;
      });
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loadingEligibility = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not load eligibility: $error';
          _loadingEligibility = false;
        });
      }
    }
  }

  Set<String> _ids(dynamic value) =>
      value is List ? value.map((id) => id.toString()).toSet() : {};

  Future<void> _changeTargetType(String? value) async {
    if (value == null) return;
    setState(() {
      _targetType = value;
      _targetId = null;
      _selectedPromotionIds = {};
      _selectedLoyaltyProgramIds = {};
      _acceptGiftCards = false;
      _notice = null;
    });
  }

  Future<void> _save() async {
    final targetId = _targetId;
    final targetType = _targetType;
    if (targetId == null || targetType == null) {
      setState(() => _error = 'Choose a target type and target.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      await _api.putJson(
        'incentive-eligibilities',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'targetType': targetType,
          'targetId': targetId,
          'promotionIds': _selectedPromotionIds.toList(),
          'loyaltyProgramIds': _selectedLoyaltyProgramIds.toList(),
          'acceptGiftCards': _acceptGiftCards,
        },
      );
      if (!mounted) return;
      setState(() => _notice = 'Eligibility settings saved.');
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not save eligibility: $error');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetType = _targetType;
    final targets = targetType == null
        ? <Map<String, dynamic>>[]
        : _targets[targetType] ?? [];
    final selectedId = targets.any((row) => _string(row, 'id') == _targetId)
        ? _targetId
        : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Incentive eligibility')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(MobileSpacing.lg),
                children: [
                  Text(
                    'Choose what guests can use',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: MobileSpacing.xs),
                  const Text(
                    'Set promotion, loyalty, and gift-card eligibility for one item or package.',
                  ),
                  const SizedBox(height: MobileSpacing.lg),
                  DropdownButtonFormField<String>(
                    initialValue: _targetType,
                    decoration: const InputDecoration(labelText: 'Target type'),
                    items: _targetTypes.entries
                        .map(
                          (entry) => DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                        )
                        .toList(),
                    onChanged: _changeTargetType,
                  ),
                  const SizedBox(height: MobileSpacing.fieldInset),
                  DropdownButtonFormField<String>(
                    initialValue: selectedId,
                    decoration: InputDecoration(
                      labelText: targetType == null
                          ? 'Target'
                          : _targetTypes[targetType],
                    ),
                    items: targets
                        .map(
                          (row) => DropdownMenuItem(
                            value: _string(row, 'id'),
                            child: Text(
                              row['name']?.toString() ??
                                  row['code']?.toString() ??
                                  'Unnamed target',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) async {
                      setState(() {
                        _targetId = value;
                        _selectedPromotionIds = {};
                        _selectedLoyaltyProgramIds = {};
                        _acceptGiftCards = false;
                      });
                      if (value != null) await _loadEligibility(value);
                    },
                  ),
                  if (targets.isEmpty) ...[
                    const SizedBox(height: MobileSpacing.buttonVertical),
                    const Text('No targets are available for this type.'),
                  ],
                  if (_loadingEligibility) ...[
                    const SizedBox(height: MobileSpacing.sectionTop),
                    const LinearProgressIndicator(),
                  ],
                  const SizedBox(height: MobileSpacing.lgPlus),
                  Text(
                    'Promotions',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (_promotions.isEmpty)
                    const ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('No active promotions are available.'),
                    )
                  else
                    for (final promotion in _promotions)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          promotion['name']?.toString() ??
                              promotion['code']?.toString() ??
                              'Promotion',
                        ),
                        subtitle: promotion['details'] == null
                            ? null
                            : Text(promotion['details'].toString()),
                        value: _selectedPromotionIds.contains(
                          _string(promotion, 'id'),
                        ),
                        onChanged: _loadingEligibility || _targetId == null
                            ? null
                            : (checked) => setState(() {
                                final id = _string(promotion, 'id');
                                if (checked == true) {
                                  _selectedPromotionIds.add(id);
                                } else {
                                  _selectedPromotionIds.remove(id);
                                }
                              }),
                      ),
                  const SizedBox(height: MobileSpacing.md),
                  Text(
                    'Loyalty programs',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (_loyaltyPrograms.isEmpty)
                    const ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('No active loyalty programs are available.'),
                    )
                  else
                    for (final program in _loyaltyPrograms)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(program['name']?.toString() ?? 'Program'),
                        subtitle: program['details'] == null
                            ? null
                            : Text(program['details'].toString()),
                        value: _selectedLoyaltyProgramIds.contains(
                          _string(program, 'id'),
                        ),
                        onChanged: _loadingEligibility || _targetId == null
                            ? null
                            : (checked) => setState(() {
                                final id = _string(program, 'id');
                                if (checked == true) {
                                  _selectedLoyaltyProgramIds.add(id);
                                } else {
                                  _selectedLoyaltyProgramIds.remove(id);
                                }
                              }),
                      ),
                  if (_giftCardsAvailable)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Accept gift cards'),
                      value: _acceptGiftCards,
                      onChanged: _loadingEligibility || _targetId == null
                          ? null
                          : (value) => setState(() => _acceptGiftCards = value),
                    ),
                  if (_error != null)
                    _ScreenFeedback(message: _error!, error: true),
                  if (_notice != null)
                    _ScreenFeedback(message: _notice!, error: false),
                  const SizedBox(height: MobileSpacing.sectionTop),
                  FilledButton.icon(
                    onPressed:
                        _saving ||
                            _loadingEligibility ||
                            targetType == null ||
                            _targetId == null
                        ? null
                        : _save,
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
                    label: Text(_saving ? 'Saving…' : 'Save eligibility'),
                  ),
                ],
              ),
            ),
    );
  }
}

class _ScreenFeedback extends StatelessWidget {
  const _ScreenFeedback({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: MobileSpacing.fieldInset),
      child: Text(
        message,
        style: TextStyle(color: error ? colors.error : colors.primary),
      ),
    );
  }
}
