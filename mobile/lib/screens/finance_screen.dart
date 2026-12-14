import 'dart:convert';

import 'package:flutter/material.dart';

import '../app_context.dart';
import '../data/finance_journal_payload.dart';
import '../data/finance_period_payload.dart';
import '../data/hospitality_api.dart';
import '../data/idempotency_key.dart';
import '../ui/mobile_theme.dart';
import '../ui/mobile_summary_row.dart';

class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key, required this.session});

  final MobileSession session;

  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen> {
  static final RegExp _fxRateRegExp = RegExp(
    r'^(?:0*[1-9]\d*|0*)(?:\.\d{1,8})?$',
  );
  List<Map<String, dynamic>> _venues = [];
  List<Map<String, dynamic>> _accounts = [];
  List<Map<String, dynamic>> _journals = [];
  List<Map<String, dynamic>> _periods = [];
  List<Map<String, dynamic>> _currencies = [];
  List<Map<String, dynamic>> _exchangeRates = [];
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _arInvoices = [];
  List<Map<String, dynamic>> _apInvoices = [];
  List<Map<String, dynamic>> _bankAccounts = [];
  List<Map<String, dynamic>> _bankReconciliations = [];
  List<Map<String, dynamic>> _planningBudgets = [];
  List<Map<String, dynamic>> _planningScenarios = [];
  List<Map<String, dynamic>> _planningForecasts = [];
  List<Map<String, dynamic>> _auditPlans = [];
  List<Map<String, dynamic>> _auditFindings = [];
  List<Map<String, dynamic>> _auditEvidence = [];
  Map<String, dynamic>? _ledgerHealth;
  Map<String, dynamic>? _planningVariance;
  Map<String, dynamic>? _planningLabor;
  String? _selectedVenueId;
  String? _baseCurrencyCode;
  String _section = 'ledger';
  String _statusFilter = 'All';
  String _search = '';
  String _journalDate = _today();
  String _periodStart = '';
  String _periodEnd = '';
  String _description = '';
  String? _settingsBaseCurrency;
  String? _settingsAccountingBasis;
  int? _settingsFiscalMonth;
  int? _settingsFiscalDay;
  String? _settingsGainAccountId;
  String? _settingsLossAccountId;
  String? _settingsPoMode;
  String? _settingsPaymentMode;
  String _fxSourceCurrency = '';
  String _fxRate = '';
  String _fxEffectiveDate = _today();
  String _fxRateSource = '';
  String _trialFrom = '${DateTime.now().year}-01-01';
  String _trialTo = _today();
  Map<String, dynamic>? _trialBalance;
  String? _readinessPeriodId;
  Map<String, dynamic>? _readinessAssessment;
  bool _readinessLoading = false;
  String? _readinessError;
  String _planningSection = 'budgets';
  String _budgetName = '';
  int _budgetFiscalYear = DateTime.now().year;
  bool _budgetIncludeProvisional = false;
  String _budgetProvisionalReason = '';
  String? _selectedBudgetId;
  String? _budgetLineAccountId;
  String _budgetLinePeriod = '';
  String _budgetLineAmount = '';
  String _budgetDecisionComment = '';
  String _forecastName = '';
  String? _forecastMeasure;
  String? _forecastAccountId;
  String _forecastDataFrom = '';
  String _forecastDataTo = '';
  int? _forecastWindow;
  int? _forecastHorizon;
  final String _forecastMethod = 'MovingAverage';
  final bool _forecastIncludeProvisional = false;
  final String _forecastProvisionalReason = '';
  String _scenarioName = '';
  double? _scenarioRevenue;
  double? _scenarioOccupancy;
  String _workflowSection = 'ar';
  String? _workflowPartyId;
  String _invoiceNumber = '';
  String _invoiceSubtotal = '';
  String _invoiceTax = '';
  String _invoiceDate = _today();
  String _invoiceDueDate = '';
  String _invoiceMemo = '';
  String? _invoiceReceivableOrPayableAccountId;
  String? _invoiceOperationAccountId;
  String? _invoiceTaxAccountId;
  String _invoiceCurrency = '';
  String _auditPlanTitle = '';
  String _auditPlanScope = '';
  String _auditPlanPeriodStart = '';
  String _auditPlanPeriodEnd = '';
  String _auditPlanDueDate = '';
  String _auditFindingTitle = '';
  String? _auditFindingPlanId;
  String _auditFindingDescription = '';
  String? _auditFindingSeverity;
  String? _auditFindingOwnerId;
  String _auditEvidenceTitle = '';
  String _auditEvidenceReference = '';
  String _auditEvidenceDescription = '';
  String? _auditEvidencePlanId;
  String? _auditEvidenceFindingId;
  String _accountCode = '';
  String _accountName = '';
  String? _accountType;
  String? _normalBalance;
  String? _parentAccountId;
  String? _currentUserId;
  String? _currentUserRole;
  String? _reopeningPeriodId;
  String _reopenReason = '';
  List<_JournalLineEditor> _lines = [];
  List<Map<String, dynamic>> _proposals = [];
  final Map<String, String> _proposalIdempotencyKeys = {};
  final Map<String, Map<String, dynamic>> _periodChecklists = {};
  final Set<String> _periodChecklistLoading = {};
  final Map<String, String> _periodChecklistErrors = {};
  int _nextLineId = 0;
  int _page = 1;
  int _totalPages = 0;
  bool _loading = true;
  bool _proposalsLoading = false;
  bool _saving = false;
  String? _error;
  String? _proposalError;
  String? _notice;

  List<Map<String, dynamic>> get _activeAccounts => _accounts.where((account) {
    final venueId = _string(account, 'venueId');
    return account['isActive'] == true &&
        (venueId == null || venueId.isEmpty || venueId == _selectedVenueId);
  }).toList();

  List<Map<String, dynamic>> get _visibleAccounts => _accounts.where((account) {
    final venueId = _string(account, 'venueId');
    return venueId == null || venueId.isEmpty || venueId == _selectedVenueId;
  }).toList();

  List<Map<String, dynamic>> get _visibleJournals {
    final query = _search.trim().toLowerCase();
    return _journals.where((journal) {
      final status = _string(journal, 'status') ?? '';
      if (_statusFilter != 'All' && status != _statusFilter) return false;
      if (query.isEmpty) return true;
      return [
        _string(journal, 'journalDate'),
        _string(journal, 'description'),
        _string(journal, 'sourceType'),
        _string(journal, 'currencyCode'),
      ].whereType<String>().any((value) => value.toLowerCase().contains(query));
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _auditPlanPeriodStart = _today();
    _auditPlanPeriodEnd = _today();
    _lines = [_newLine(), _newLine()];
    _load();
  }

  _JournalLineEditor _newLine() => _JournalLineEditor(id: _nextLineId++);

  Future<void> _load({int? requestedPage}) async {
    if (!mounted) return;
    final page = requestedPage ?? _page;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = <String, String>{'page': '$page', 'pageSize': '50'};
      final venueId = _selectedVenueId;
      if (venueId != null) query['venueId'] = venueId;
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'venues',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/accounts',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getJson(
          'finance/settings',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getJson(
          'finance/journals',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: query,
        ),
        hospitalityApi.getRows(
          'finance/periods',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/currencies',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/exchange-rates',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      final settingsResponse = responses[2];
      final journalsResponse = responses[3];
      if (settingsResponse is! Map || journalsResponse is! Map) {
        throw const FormatException('Finance returned an invalid response.');
      }
      final journalPage = Map<String, dynamic>.from(journalsResponse);
      final rawItems = journalPage['items'];
      if (rawItems is! List) {
        throw const FormatException(
          'The journal list response did not contain items.',
        );
      }
      final rawVenues = responses[0];
      final rawAccounts = responses[1];
      final rawPeriods = responses[4];
      final rawCurrencies = responses[5];
      final rawExchangeRates = responses[6];
      if (rawVenues is! List<Map<String, dynamic>> ||
          rawAccounts is! List<Map<String, dynamic>> ||
          rawPeriods is! List<Map<String, dynamic>> ||
          rawCurrencies is! List<Map<String, dynamic>> ||
          rawExchangeRates is! List<Map<String, dynamic>>) {
        throw const FormatException('Finance reference data is invalid.');
      }
      final parsedJournals = rawItems
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final settings = Map<String, dynamic>.from(settingsResponse);
      if (!mounted) return;
      setState(() {
        _venues = rawVenues;
        _accounts = rawAccounts;
        _journals = parsedJournals;
        _periods = rawPeriods;
        _currencies = rawCurrencies;
        _exchangeRates = rawExchangeRates;
        _baseCurrencyCode = _string(settings, 'baseCurrencyCode');
        _settingsBaseCurrency = _string(settings, 'baseCurrencyCode');
        _settingsAccountingBasis = _string(settings, 'accountingBasis');
        _settingsFiscalMonth = _integer(settings, 'fiscalYearStartMonth');
        _settingsFiscalDay = _integer(settings, 'fiscalYearStartDay');
        _settingsGainAccountId = _string(settings, 'realizedFxGainAccountId');
        _settingsLossAccountId = _string(settings, 'realizedFxLossAccountId');
        _settingsPoMode = _string(settings, 'purchaseOrderReceiveFinanceMode');
        _settingsPaymentMode = _string(settings, 'verifiedPaymentPostingMode');
        _page = _integer(journalPage, 'page') ?? page;
        _totalPages = _integer(journalPage, 'totalPages') ?? 0;
        if (_selectedVenueId != null &&
            !_venues.any((venue) => _string(venue, 'id') == _selectedVenueId)) {
          _selectedVenueId = null;
        }
        _loading = false;
      });
      await _loadWorkflowReferences();
      await _loadPlanningReferences();
      await _loadAuditReferences();
      await _loadProposals();
      if (_section == 'readiness') {
        await _loadReadiness();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadWorkflowReferences() async {
    try {
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'customers?page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'suppliers?activeOnly=true&page=1&pageSize=100',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/ar/invoices',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/ap/invoices',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/bank-accounts',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/bank-reconciliations',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _customers = responses[0] as List<Map<String, dynamic>>;
        _suppliers = responses[1] as List<Map<String, dynamic>>;
        _arInvoices = responses[2] as List<Map<String, dynamic>>;
        _apInvoices = responses[3] as List<Map<String, dynamic>>;
        _bankAccounts = responses[4] as List<Map<String, dynamic>>;
        _bankReconciliations = responses[5] as List<Map<String, dynamic>>;
      });
    } catch (_) {
      // Workflow data is optional for the core Finance tabs.
    }
  }

  Future<void> _loadPlanningReferences() async {
    try {
      final query = <String, String>{
        if (_selectedVenueId case final String venueId) 'venueId': venueId,
      };
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getRows(
          'finance/planning/budgets',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: query,
        ),
        hospitalityApi.getRows(
          'finance/planning/scenarios',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: query,
        ),
        hospitalityApi.getRows(
          'finance/planning/forecasts',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          query: query,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _planningBudgets = responses[0] as List<Map<String, dynamic>>;
        _planningScenarios = responses[1] as List<Map<String, dynamic>>;
        _planningForecasts = responses[2] as List<Map<String, dynamic>>;
        if (_selectedBudgetId == null ||
            !_planningBudgets.any(
              (budget) => _string(budget, 'id') == _selectedBudgetId,
            )) {
          _selectedBudgetId = null;
        }
      });
      if (_selectedBudgetId != null) {
        await _loadPlanningVariance();
      }
    } catch (_) {
      // Planning remains available only for the successfully loaded references.
    }
  }

  Future<void> _loadPlanningVariance() async {
    final budgetId = _selectedBudgetId;
    if (budgetId == null) return;
    try {
      final response = await hospitalityApi.getJson(
        'finance/planning/budgets/$budgetId/variance',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (!mounted || response is! Map) return;
      setState(() {
        _planningVariance = Map<String, dynamic>.from(response);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _planningVariance = null);
    }
  }

  Future<void> _loadAuditReferences() async {
    try {
      final responses = await Future.wait<dynamic>([
        hospitalityApi
            .getJson(
              'finance/ledger-health/latest',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
            )
            .catchError((_) => null),
        hospitalityApi.getRows(
          'finance/audit-plans',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/audit-findings',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'finance/audit-evidence',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        if (responses[0] is Map) {
          _ledgerHealth = Map<String, dynamic>.from(responses[0] as Map);
        }
        _auditPlans = responses[1] as List<Map<String, dynamic>>;
        _auditFindings = responses[2] as List<Map<String, dynamic>>;
        _auditEvidence = responses[3] as List<Map<String, dynamic>>;
      });
    } catch (_) {
      // Audit data is optional until the workspace is opened.
    }
  }

  Future<void> _loadProposals() async {
    if (!mounted) return;
    setState(() {
      _proposalsLoading = true;
      _proposalError = null;
    });
    try {
      final responses = await Future.wait<dynamic>([
        hospitalityApi.getJson(
          'auth/me',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
        hospitalityApi.getRows(
          'automations/proposals',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        ),
      ]);
      if (responses[0] is! Map || responses[1] is! List<Map<String, dynamic>>) {
        throw const FormatException('Proposal data is invalid.');
      }
      final identity = Map<String, dynamic>.from(responses[0] as Map);
      final currentUserId = _string(identity, 'id');
      if (currentUserId == null || currentUserId.isEmpty) {
        throw const FormatException('The current user ID is unavailable.');
      }
      if (!mounted) return;
      setState(() {
        _currentUserId = currentUserId;
        _currentUserRole = _string(identity, 'role');
        _proposals = responses[1] as List<Map<String, dynamic>>;
        _proposalsLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _proposalError = error.toString();
        _proposalsLoading = false;
      });
    }
  }

  Future<void> _createPeriod() async {
    if (_saving) return;
    final start = DateTime.tryParse(_periodStart);
    final end = DateTime.tryParse(_periodEnd);
    if (start == null || end == null) {
      setState(() => _error = 'Choose both accounting period dates.');
      return;
    }
    if (end.isBefore(start)) {
      setState(() => _error = 'Period end must be on or after period start.');
      return;
    }

    await _runAction(() async {
      final response = await hospitalityApi.postJson(
        'finance/periods',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'periodStart': _periodStart,
          'periodEnd': _periodEnd,
          'venueId': null,
        },
      );
      if (response is! Map || response['id'] is! String) {
        throw const FormatException(
          'The accounting period response did not include its ID.',
        );
      }
      return response;
    }, 'Accounting period created.');

    if (mounted && _error == null) {
      setState(() {
        _periodStart = '';
        _periodEnd = '';
      });
    }
  }

  Future<void> _selectPeriodDate({required bool start}) async {
    final value = start ? _periodStart : _periodEnd;
    final current = DateTime.tryParse(value) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (selected == null) return;
    setState(() {
      if (start) {
        _periodStart = _dateOnly(selected);
      } else {
        _periodEnd = _dateOnly(selected);
      }
    });
  }

  Future<Map<String, dynamic>> _fetchPeriodChecklist(String periodId) async {
    final response = await hospitalityApi.getJson(
      'finance/periods/$periodId/close-checklist',
      principal: ApiPrincipal.tenant,
      tenant: widget.session.tenant,
    );
    if (response is! Map) {
      throw const FormatException('The close checklist response is invalid.');
    }
    return Map<String, dynamic>.from(response);
  }

  Future<void> _loadPeriodChecklist(
    String periodId, {
    bool refresh = false,
  }) async {
    if (!mounted ||
        _periodChecklistLoading.contains(periodId) ||
        (!refresh &&
            _periodChecklists.containsKey(periodId) &&
            !_periodChecklistErrors.containsKey(periodId))) {
      return;
    }
    setState(() {
      _periodChecklistLoading.add(periodId);
      _periodChecklistErrors.remove(periodId);
    });
    try {
      final checklist = await _fetchPeriodChecklist(periodId);
      if (!mounted) return;
      setState(() {
        _periodChecklists[periodId] = checklist;
        _periodChecklistLoading.remove(periodId);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _periodChecklistErrors[periodId] = error.toString();
        _periodChecklistLoading.remove(periodId);
      });
    }
  }

  Future<void> _createDraft() async {
    if (_saving) return;
    try {
      final payload = createFinanceJournalDraftPayload(
        idempotencyKey: newIdempotencyKey(),
        journalDate: DateTime.parse(_journalDate),
        venueId: _selectedVenueId,
        description: _description,
        lines: _lines
            .map(
              (line) => FinanceJournalLineInput(
                accountId: line.accountId,
                debit: line.debit,
                credit: line.credit,
                memo: line.memo,
              ),
            )
            .toList(),
      );
      setState(() {
        _saving = true;
        _error = null;
      });
      final result = await hospitalityApi.postJson(
        'finance/journals',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: payload,
      );
      if (result is! Map || result['id'] is! String) {
        throw const FormatException(
          'The journal draft response did not include its ID.',
        );
      }
      if (!mounted) return;
      setState(() {
        _notice = 'Draft saved. You can now submit it for approval.';
        _description = '';
        _journalDate = _today();
        _lines = [_newLine(), _newLine()];
      });
      await _load(requestedPage: 1);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<Map<String, dynamic>> _proposalsForTarget({
    required String proposalType,
    required String targetType,
    required String targetId,
  }) {
    return _proposals.where((proposal) {
      final proposalTargetId = _string(proposal, 'targetId');
      return _string(proposal, 'proposalType') == proposalType &&
          _string(proposal, 'targetType') == targetType &&
          proposalTargetId?.toLowerCase() == targetId.toLowerCase();
    }).toList();
  }

  List<Map<String, dynamic>> _proposalsForJournal(
    Map<String, dynamic> journal,
  ) {
    final journalId = _string(journal, 'id');
    if (journalId == null) return [];
    return _proposalsForTarget(
      proposalType: 'ManualJournal',
      targetType: 'JournalEntry',
      targetId: journalId,
    );
  }

  bool _proposalExpired(Map<String, dynamic> proposal) {
    final expiresAt = DateTime.tryParse(_string(proposal, 'expiresAt') ?? '');
    return expiresAt != null && !expiresAt.isAfter(DateTime.now().toUtc());
  }

  bool _proposalIsOpen(Map<String, dynamic> proposal) {
    final status = _string(proposal, 'status');
    return (status == 'PendingApproval' || status == 'Approved') &&
        !_proposalExpired(proposal);
  }

  bool _journalHasOpenProposal(Map<String, dynamic> journal) =>
      _proposalsForJournal(journal).any(_proposalIsOpen);

  List<Map<String, dynamic>> _periodProposals(
    Map<String, dynamic> period,
    String proposalType,
  ) {
    final periodId = _string(period, 'id');
    if (periodId == null) return [];
    return _proposalsForTarget(
      proposalType: proposalType,
      targetType: 'AccountingPeriod',
      targetId: periodId,
    );
  }

  bool _periodHasOpenProposal(
    Map<String, dynamic> period,
    String proposalType,
  ) => _periodProposals(period, proposalType).any(_proposalIsOpen);

  Future<void> _createPeriodProposal(
    Map<String, dynamic> period, {
    required String proposalType,
    String? reopenReason,
  }) async {
    final periodId = _string(period, 'id');
    final status = _string(period, 'status');
    if (periodId == null ||
        _saving ||
        _currentUserId == null ||
        _periodHasOpenProposal(period, proposalType)) {
      return;
    }
    if (proposalType == 'PeriodClose' &&
        status != 'Open' &&
        status != 'SoftClosed') {
      setState(
        () => _error = 'Only an open period can be submitted for close.',
      );
      return;
    }
    if (proposalType == 'PeriodReopen' &&
        status != 'Closed' &&
        status != 'Locked') {
      setState(
        () => _error = 'Only a closed or locked period can be reopened.',
      );
      return;
    }
    if (proposalType == 'PeriodReopen' && _currentUserRole != 'Owner') {
      return;
    }

    await _runAction(
      () async {
        Map<String, dynamic>? checklist;
        if (proposalType == 'PeriodClose') {
          checklist = await _fetchPeriodChecklist(periodId);
          if (mounted) {
            setState(() => _periodChecklists[periodId] = checklist!);
          }
          if (checklist['canClose'] != true) {
            throw const FormatException(
              'Resolve the accounting period close checklist blockers before requesting approval.',
            );
          }
        }

        final idempotencyKeyName = 'period-$proposalType-$periodId';
        final payload = createFinancePeriodProposalPayload(
          idempotencyKey: _proposalIdempotencyKeys.putIfAbsent(
            idempotencyKeyName,
            newIdempotencyKey,
          ),
          periodId: periodId,
          proposalType: proposalType,
          periodStart: _string(period, 'periodStart') ?? '',
          periodEnd: _string(period, 'periodEnd') ?? '',
          currentStatus: _string(period, 'status') ?? '',
          reopenReason: reopenReason,
          closeChecklist: checklist,
        );
        final response = await hospitalityApi.postJson(
          'automations/proposals',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: payload,
        );
        if (response is! Map || response['id'] is! String) {
          throw const FormatException(
            'The approval proposal response did not include its ID.',
          );
        }
        _proposalIdempotencyKeys.remove(idempotencyKeyName);
        return response;
      },
      proposalType == 'PeriodClose'
          ? 'Close proposal submitted. Approval and execution require separate users.'
          : 'Reopen proposal submitted. A different user must approve it; an eligible owner must execute it.',
    );

    if (mounted && _error == null && proposalType == 'PeriodReopen') {
      setState(() {
        _reopeningPeriodId = null;
        _reopenReason = '';
      });
    }
  }

  String _reopenReasonFromProposal(Map<String, dynamic> proposal) {
    final rawChange = _string(proposal, 'proposedChangeJson');
    if (rawChange == null) {
      throw const FormatException('The proposal does not include its change.');
    }
    final change = jsonDecode(rawChange);
    if (change is! Map || change['reason'] is! String) {
      throw const FormatException(
        'The proposal does not include a valid reopening reason.',
      );
    }
    final reason = (change['reason'] as String).trim();
    if (reason.isEmpty || reason.length > 500) {
      throw const FormatException('The reopening reason is invalid.');
    }
    return reason;
  }

  Future<void> _executePeriodProposal(
    Map<String, dynamic> period,
    Map<String, dynamic> proposal,
  ) async {
    final periodId = _string(period, 'id');
    final proposalId = _string(proposal, 'id');
    final proposalType = _string(proposal, 'proposalType');
    if (periodId == null ||
        proposalId == null ||
        (proposalType != 'PeriodClose' && proposalType != 'PeriodReopen') ||
        _saving ||
        _string(proposal, 'status') != 'Approved' ||
        _proposalExpired(proposal) ||
        _string(proposal, 'targetType') != 'AccountingPeriod' ||
        _string(proposal, 'targetId')?.toLowerCase() !=
            periodId.toLowerCase() ||
        _string(proposal, 'preparedByUserId') == _currentUserId ||
        (proposalType == 'PeriodReopen' && _currentUserRole != 'Owner')) {
      return;
    }

    await _runAction(
      () async {
        if (proposalType == 'PeriodClose') {
          final checklist = await _fetchPeriodChecklist(periodId);
          if (mounted) {
            setState(() => _periodChecklists[periodId] = checklist);
          }
          if (checklist['canClose'] != true) {
            throw const FormatException(
              'Resolve the accounting period close checklist blockers before closing.',
            );
          }
        }
        await hospitalityApi.postJson(
          'automations/approval-gate/validate',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {
            'proposalId': proposalId,
            'actionType': proposalType,
            'venueId': _string(period, 'venueId'),
            'amount': null,
            'currencyCode': null,
          },
        );
        if (proposalType == 'PeriodClose') {
          return hospitalityApi.postJson(
            'finance/periods/$periodId/close',
            principal: ApiPrincipal.tenant,
            tenant: widget.session.tenant,
            query: {'proposalId': proposalId},
            body: const {},
          );
        }
        return hospitalityApi.postJson(
          'finance/periods/$periodId/reopen',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {
            'proposalId': proposalId,
            'reason': _reopenReasonFromProposal(proposal),
          },
        );
      },
      proposalType == 'PeriodClose'
          ? 'Accounting period closed.'
          : 'Accounting period reopened.',
    );
  }

  Future<void> _createManualJournalProposal(
    Map<String, dynamic> journal,
  ) async {
    final journalId = _string(journal, 'id');
    if (journalId == null ||
        _saving ||
        _proposalsLoading ||
        _currentUserId == null ||
        _journalHasOpenProposal(journal)) {
      return;
    }
    await _runAction(
      () async {
        final response = await hospitalityApi.getJson(
          'finance/journals/$journalId',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
        );
        if (response is! Map) {
          throw const FormatException('The journal details are invalid.');
        }
        final details = Map<String, dynamic>.from(response);
        if (_string(details, 'status') != 'Draft') {
          throw const FormatException('Only a draft journal can be proposed.');
        }
        final rawLines = details['lines'];
        if (rawLines is! List || rawLines.isEmpty) {
          throw const FormatException('The draft journal has no line items.');
        }
        final amount = _journalDebitTotal(rawLines);
        final journalDateText = _string(details, 'journalDate') ?? '';
        final journalDate = DateTime.tryParse(
          journalDateText.length >= 10
              ? journalDateText.substring(0, 10)
              : journalDateText,
        );
        if (journalDate == null) {
          throw const FormatException('The draft journal date is invalid.');
        }
        final payload = createManualJournalProposalPayload(
          idempotencyKey: _proposalIdempotencyKeys.putIfAbsent(
            journalId,
            newIdempotencyKey,
          ),
          journalId: journalId,
          venueId: _string(details, 'venueId'),
          journalDate: journalDate,
          description: _string(details, 'description') ?? '',
          amount: amount,
          currencyCode:
              _string(details, 'currencyCode') ?? _baseCurrencyCode ?? '',
        );
        final created = await hospitalityApi.postJson(
          'automations/proposals',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: payload,
        );
        if (created is! Map || created['id'] is! String) {
          throw const FormatException(
            'The proposal response did not include its ID.',
          );
        }
        _proposalIdempotencyKeys.remove(journalId);
        return created;
      },
      'Proposal submitted. A different manager must approve it before posting.',
    );
  }

  Future<void> _decideProposal(
    Map<String, dynamic> proposal, {
    required bool approve,
  }) async {
    final id = _string(proposal, 'id');
    if (id == null ||
        _saving ||
        _string(proposal, 'status') != 'PendingApproval' ||
        _proposalExpired(proposal) ||
        _string(proposal, 'preparedByUserId') == _currentUserId) {
      return;
    }
    final controller = TextEditingController();
    final comment = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            approve ? 'Approve manual journal' : 'Reject manual journal',
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 500,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: approve ? 'Approval comment' : 'Rejection reason',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => setDialogState(() {}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: controller.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, controller.text.trim()),
              child: Text(approve ? 'Approve' : 'Reject'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (comment == null || !mounted) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'automations/proposals/$id/${approve ? 'approve' : 'reject'}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'comment': comment},
      ),
      approve ? 'Proposal approved.' : 'Proposal rejected.',
    );
  }

  Future<void> _postApprovedJournal(
    Map<String, dynamic> journal,
    Map<String, dynamic> proposal,
  ) async {
    final journalId = _string(journal, 'id');
    final proposalId = _string(proposal, 'id');
    if (journalId == null ||
        proposalId == null ||
        _saving ||
        _string(proposal, 'status') != 'Approved' ||
        _proposalExpired(proposal) ||
        _string(proposal, 'preparedByUserId') == _currentUserId) {
      return;
    }
    await _runAction(() async {
      final response = await hospitalityApi.getJson(
        'finance/journals/$journalId',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      );
      if (response is! Map) {
        throw const FormatException('The journal details are invalid.');
      }
      final details = Map<String, dynamic>.from(response);
      if (_string(details, 'status') != 'Draft') {
        throw const FormatException('Only a draft journal can be posted.');
      }
      if (_string(proposal, 'targetId')?.toLowerCase() !=
          journalId.toLowerCase()) {
        throw const FormatException(
          'The approval does not target this journal.',
        );
      }
      final rawLines = details['lines'];
      if (rawLines is! List || rawLines.isEmpty) {
        throw const FormatException('The draft journal has no line items.');
      }
      final amount = _journalDebitTotal(rawLines);
      final venueId = _string(details, 'venueId');
      final currencyCode =
          _string(details, 'currencyCode') ?? _baseCurrencyCode;
      await hospitalityApi.postJson(
        'automations/approval-gate/validate',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'proposalId': proposalId,
          'actionType': 'ManualJournal',
          'venueId': venueId,
          'amount': amount,
          'currencyCode': currencyCode,
        },
      );
      return hospitalityApi.postJson(
        'finance/journals/$journalId/post',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {'proposalId': proposalId},
        body: const {},
      );
    }, 'Journal posted using the approved proposal.');
  }

  double _journalDebitTotal(List<dynamic> rawLines) {
    var totalUnits = BigInt.zero;
    for (final rawLine in rawLines) {
      if (rawLine is! Map) {
        throw const FormatException('A journal line is invalid.');
      }
      final rawAmount = rawLine['debit'];
      final amount = rawAmount is num
          ? rawAmount.toString()
          : rawAmount?.toString() ?? '';
      if (!RegExp(r'^\d+(?:\.\d{1,4})?$').hasMatch(amount)) {
        throw const FormatException('A journal debit amount is invalid.');
      }
      final parts = amount.split('.');
      final fraction = parts.length == 1 ? '0000' : parts[1].padRight(4, '0');
      totalUnits +=
          BigInt.parse(parts.first) * BigInt.from(10000) +
          BigInt.parse(fraction);
    }
    if (totalUnits <= BigInt.zero) {
      throw const FormatException('The journal debit total must be positive.');
    }
    final whole = totalUnits ~/ BigInt.from(10000);
    final fraction = (totalUnits % BigInt.from(10000)).toString().padLeft(
      4,
      '0',
    );
    return double.parse('$whole.$fraction');
  }

  Future<void> _createAccount() async {
    if (_saving) return;
    final accountType = _accountType;
    final normalBalance = _normalBalance;
    if (_accountCode.trim().isEmpty ||
        _accountName.trim().isEmpty ||
        accountType == null ||
        normalBalance == null) {
      setState(
        () => _error =
            'Enter an account code and name, then choose its type and normal balance.',
      );
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'finance/accounts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _selectedVenueId,
          'code': _accountCode.trim(),
          'name': _accountName.trim(),
          'accountType': accountType,
          'normalBalance': normalBalance,
          'parentId': _parentAccountId,
        },
      ),
      'Chart-of-account entry created.',
    );
    if (mounted && _error == null) {
      setState(() {
        _accountCode = '';
        _accountName = '';
        _parentAccountId = null;
      });
    }
  }

  Future<void> _setAccountActive(
    Map<String, dynamic> account, {
    required bool isActive,
  }) async {
    final id = _string(account, 'id');
    if (id == null || _saving) return;
    await _runAction(
      () => hospitalityApi.patchJson(
        'finance/accounts/$id/active',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'isActive': isActive},
      ),
      isActive ? 'Account activated.' : 'Account deactivated.',
    );
  }

  Future<void> _lockPeriod(Map<String, dynamic> period) async {
    final id = _string(period, 'id');
    if (id == null || _saving || _currentUserRole != 'Owner') return;
    await _runAction(
      () => hospitalityApi.postJson(
        'finance/periods/$id/lock',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      ),
      'Accounting period locked.',
    );
  }

  Future<void> _saveFinanceSettings() async {
    if (_saving || _currentUserRole != 'Owner') return;
    final baseCurrency = _settingsBaseCurrency;
    final accountingBasis = _settingsAccountingBasis;
    final fiscalMonth = _settingsFiscalMonth;
    final fiscalDay = _settingsFiscalDay;
    final poMode = _settingsPoMode;
    final paymentMode = _settingsPaymentMode;
    if (baseCurrency == null ||
        accountingBasis == null ||
        fiscalMonth == null ||
        fiscalDay == null ||
        poMode == null ||
        paymentMode == null ||
        fiscalMonth < 1 ||
        fiscalMonth > 12 ||
        fiscalDay < 1 ||
        fiscalDay > DateTime.utc(2000, fiscalMonth + 1, 0).day) {
      setState(
        () => _error =
            'Choose a base currency, accounting basis, valid fiscal year start date, and finance behaviors.',
      );
      return;
    }
    await _runAction(
      () => hospitalityApi.putJson(
        'finance/settings',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'baseCurrencyCode': baseCurrency,
          'accountingBasis': accountingBasis,
          'fiscalYearStartMonth': fiscalMonth,
          'fiscalYearStartDay': fiscalDay,
          'realizedFxGainAccountId': _settingsGainAccountId,
          'realizedFxLossAccountId': _settingsLossAccountId,
          'purchaseOrderReceiveFinanceMode': poMode,
          'verifiedPaymentPostingMode': paymentMode,
        },
      ),
      'Finance settings saved.',
    );
  }

  Future<void> _selectFxEffectiveDate() async {
    final current = DateTime.tryParse(_fxEffectiveDate) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (selected != null) {
      setState(() => _fxEffectiveDate = _dateOnly(selected));
    }
  }

  Future<void> _selectTrialDate({required bool from}) async {
    final value = from ? _trialFrom : _trialTo;
    final current = DateTime.tryParse(value) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (selected == null) return;
    setState(() {
      if (from) {
        _trialFrom = _dateOnly(selected);
      } else {
        _trialTo = _dateOnly(selected);
      }
      _trialBalance = null;
    });
  }

  Future<void> _runTrialBalance() async {
    if (_saving) return;
    final from = DateTime.tryParse(_trialFrom);
    final to = DateTime.tryParse(_trialTo);
    if (from == null || to == null) {
      setState(() => _error = 'Choose both trial-balance dates.');
      return;
    }
    if (to.isBefore(from)) {
      setState(
        () => _error = 'The end date must be on or after the start date.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _trialBalance = null;
    });
    try {
      final query = <String, String>{
        'from': _trialFrom,
        'to': _trialTo,
        if (_selectedVenueId case final String venueId) 'venueId': venueId,
      };
      final response = await hospitalityApi.getJson(
        'finance/reports/trial-balance',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: query,
      );
      if (response is! Map) {
        throw const FormatException('The trial-balance response is invalid.');
      }
      if (!mounted) return;
      setState(() {
        _trialBalance = Map<String, dynamic>.from(response);
        _notice = 'Trial balance refreshed.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<Map<String, dynamic>> get _readinessPeriods => _periods.where((period) {
    final venueId = _string(period, 'venueId');
    return venueId == null || venueId.isEmpty || venueId == _selectedVenueId;
  }).toList();

  Future<void> _loadReadiness({bool evaluate = false}) async {
    final periodId = _readinessPeriodId;
    if (periodId == null || periodId.isEmpty) {
      setState(() {
        _readinessAssessment = null;
        _readinessError = null;
      });
      return;
    }
    setState(() {
      _readinessLoading = true;
      _readinessError = null;
      if (!evaluate) _readinessAssessment = null;
    });
    try {
      final query = <String, String>{
        if (_selectedVenueId case final String venueId) 'venueId': venueId,
      };
      final response = evaluate
          ? await hospitalityApi.postJson(
              'finance/periods/$periodId/readiness/evaluate',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
              query: query,
              body: const {},
            )
          : await hospitalityApi.getJson(
              'finance/periods/$periodId/readiness',
              principal: ApiPrincipal.tenant,
              tenant: widget.session.tenant,
              query: query,
            );
      if (!mounted) return;
      if (response is Map) {
        setState(() {
          _readinessAssessment = Map<String, dynamic>.from(response);
          _readinessLoading = false;
          if (evaluate) {
            final status = _string(
              _readinessAssessment!,
              'status',
            )?.toLowerCase();
            _notice = 'Readiness evaluated: ${status ?? 'unknown'}.';
          }
        });
      } else {
        setState(() {
          _readinessAssessment = null;
          _readinessLoading = false;
        });
      }
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _readinessAssessment = null;
        _readinessLoading = false;
        _readinessError = error.statusCode == 404
            ? 'No readiness assessment yet. Evaluate this period.'
            : error.toString();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _readinessAssessment = null;
        _readinessLoading = false;
        _readinessError = error.toString();
      });
    }
  }

  Future<void> _createExchangeRate() async {
    if (_saving) return;
    final rate = double.tryParse(_fxRate);
    if (_fxSourceCurrency.isEmpty ||
        rate == null ||
        !_fxRateRegExp.hasMatch(_fxRate.trim()) ||
        rate <= 0 ||
        _fxRateSource.trim().isEmpty ||
        _fxEffectiveDate.isEmpty ||
        _baseCurrencyCode == null ||
        _fxSourceCurrency == _baseCurrencyCode) {
      setState(
        () => _error =
            'Choose a source currency, positive rate, effective date, and rate source.',
      );
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'finance/exchange-rates',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'sourceCurrencyCode': _fxSourceCurrency,
          'targetCurrencyCode': _baseCurrencyCode,
          'rate': rate,
          'effectiveFrom': _fxEffectiveDate,
          'rateSource': _fxRateSource.trim(),
        },
      ),
      'Exchange rate submitted for review.',
    );
    if (mounted && _error == null) {
      setState(() {
        _fxSourceCurrency = '';
        _fxRate = '';
        _fxEffectiveDate = _today();
        _fxRateSource = '';
      });
    }
  }

  Future<void> _reviewExchangeRate(
    Map<String, dynamic> rate, {
    required bool approve,
  }) async {
    final id = _string(rate, 'id');
    if (id == null || _saving || _string(rate, 'status') != 'Draft') return;
    final controller = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            approve ? 'Approve exchange rate' : 'Reject exchange rate',
          ),
          content: TextField(
            controller: controller,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Review note',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => setDialogState(() {}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: Text(approve ? 'Approve' : 'Reject'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (note == null || !mounted) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'finance/exchange-rates/$id/${approve ? 'approve' : 'reject'}',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'note': note.isEmpty ? null : note},
      ),
      approve ? 'Exchange rate approved.' : 'Exchange rate rejected.',
    );
  }

  Future<void> _selectWorkflowInvoiceDate() async {
    final current = DateTime.tryParse(_invoiceDate) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (selected != null) setState(() => _invoiceDate = _dateOnly(selected));
  }

  Future<void> _selectWorkflowDueDate() async {
    final current = DateTime.tryParse(_invoiceDueDate) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (selected != null) setState(() => _invoiceDueDate = _dateOnly(selected));
  }

  Future<void> _createWorkflowInvoice() async {
    if (_saving) return;
    final subtotal = double.tryParse(_invoiceSubtotal);
    final tax = double.tryParse(_invoiceTax.isEmpty ? '0' : _invoiceTax) ?? 0;
    if (_workflowPartyId == null ||
        _invoiceNumber.trim().isEmpty ||
        subtotal == null ||
        subtotal < 0 ||
        tax < 0 ||
        _invoiceOperationAccountId == null ||
        _invoiceCurrency.isEmpty) {
      setState(
        () => _error =
            'Choose the party, invoice number, valid totals, currency, and required accounts.',
      );
      return;
    }
    final isAr = _workflowSection == 'ar';
    final body = isAr
        ? <String, dynamic>{
            'idempotencyKey': newIdempotencyKey(),
            'customerId': _workflowPartyId,
            'venueId': _selectedVenueId,
            'invoiceNumber': _invoiceNumber.trim(),
            'currencyCode': _invoiceCurrency,
            'invoiceDate': _invoiceDate,
            'subtotal': subtotal,
            'tax': tax,
            'receivableAccountId': _invoiceReceivableOrPayableAccountId,
            'revenueAccountId': _invoiceOperationAccountId,
            'taxAccountId': _invoiceTaxAccountId,
            'dueDate': _invoiceDueDate.isEmpty ? null : _invoiceDueDate,
            'memo': _invoiceMemo.trim().isEmpty ? null : _invoiceMemo.trim(),
          }
        : <String, dynamic>{
            'idempotencyKey': newIdempotencyKey(),
            'supplierId': _workflowPartyId,
            'venueId': _selectedVenueId,
            'invoiceNumber': _invoiceNumber.trim(),
            'currencyCode': _invoiceCurrency,
            'invoiceDate': _invoiceDate,
            'subtotal': subtotal,
            'tax': tax,
            'payableAccountId': _invoiceReceivableOrPayableAccountId,
            'expenseAccountId': _invoiceOperationAccountId,
            'taxAccountId': _invoiceTaxAccountId,
            'dueDate': _invoiceDueDate.isEmpty ? null : _invoiceDueDate,
            'memo': _invoiceMemo.trim().isEmpty ? null : _invoiceMemo.trim(),
            'purchaseOrderId': null,
          };
    await _runAction(
      () => hospitalityApi.postJson(
        isAr ? 'finance/ar/invoices' : 'finance/ap/invoices',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: body,
      ),
      isAr ? 'AR invoice created.' : 'AP invoice created.',
    );
  }

  Future<void> _settleWorkflowInvoice(
    Map<String, dynamic> invoice, {
    required bool isAr,
  }) async {
    final id = _string(invoice, 'id');
    if (id == null || _saving) return;
    final amountController = TextEditingController(
      text: '${_number(invoice['balance']) ?? 0}',
    );
    final date = _today();
    final bankAccounts = _bankAccounts
        .where((account) => account['isActive'] == true)
        .toList();
    final bankId = await showDialog<String>(
      context: context,
      builder: (context) => _WorkflowSettlementDialog(
        bankAccounts: bankAccounts,
        amountController: amountController,
        transactionDate: date,
        currencyCode: _string(invoice, 'currencyCode') ?? _baseCurrencyCode,
      ),
    );
    amountController.dispose();
    if (bankId == null || !mounted) return;
    await _runAction(
      () => hospitalityApi.postJson(
        isAr
            ? 'finance/ar/invoices/$id/receipts'
            : 'finance/ap/invoices/$id/payments',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': newIdempotencyKey(),
          'bankAccountId': bankId,
          'invoiceAmount': _number(invoice['balance']) ?? 0,
          'amount': _number(amountController.text) ?? 0,
          'transactionDate': date,
          'paymentMethod': null,
          'reference': null,
        },
      ),
      isAr ? 'Customer receipt posted.' : 'Supplier payment posted.',
    );
  }

  String _bankAccountName = '';
  String? _bankGlAccountId;
  String _bankAccountNumber = '';
  String _bankOpeningBalance = '';
  String _bankReconciliationAccountId = '';
  String _bankStatementFrom = '';
  String _bankStatementTo = '';
  String _bankOpeningStatementBalance = '';
  String _bankClosingStatementBalance = '';

  Future<void> _createBankAccount() async {
    if (_saving) return;
    final opening = double.tryParse(_bankOpeningBalance);
    if (_bankAccountName.trim().isEmpty ||
        _bankGlAccountId == null ||
        _baseCurrencyCode == null ||
        opening == null) {
      setState(
        () => _error =
            'Choose a GL account and enter a valid bank account name and opening balance.',
      );
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'finance/bank-accounts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _selectedVenueId,
          'glAccountId': _bankGlAccountId,
          'name': _bankAccountName.trim(),
          'accountNumberMask': _bankAccountNumber.trim().isEmpty
              ? null
              : _bankAccountNumber.trim(),
          'currencyCode': _baseCurrencyCode,
          'openingBalance': opening,
        },
      ),
      'Bank account created.',
    );
  }

  Future<void> _selectBankDate({required bool from}) async {
    final value = from ? _bankStatementFrom : _bankStatementTo;
    final current = DateTime.tryParse(value) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (selected == null) return;
    setState(() {
      if (from) {
        _bankStatementFrom = _dateOnly(selected);
      } else {
        _bankStatementTo = _dateOnly(selected);
      }
    });
  }

  Future<void> _createPlanningBudget() async {
    if (_saving) return;
    if (_budgetName.trim().isEmpty) {
      setState(() => _error = 'Enter a budget name.');
      return;
    }
    await _runAction(() async {
      final response = await hospitalityApi.postJson(
        'finance/planning/budgets',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _selectedVenueId,
          'fiscalYear': _budgetFiscalYear,
          'name': _budgetName.trim(),
          'basedOnVersionId': null,
          'driversJson': '{}',
          'baselineFrom': null,
          'baselineTo': null,
          'includeProvisional': _budgetIncludeProvisional,
          'provisionalAcknowledgement': _budgetProvisionalReason.trim().isEmpty
              ? null
              : _budgetProvisionalReason.trim(),
        },
      );
      if (response is Map && response['id'] is String) {
        _selectedBudgetId = response['id'] as String;
      }
      await _loadPlanningReferences();
    }, 'Draft budget created with its period trust snapshot.');
  }

  Future<void> _savePlanningBudgetLine() async {
    final budgetId = _selectedBudgetId;
    if (_saving || budgetId == null) return;
    final amount = double.tryParse(_budgetLineAmount);
    if (_budgetLineAccountId == null ||
        _budgetLinePeriod.isEmpty ||
        amount == null) {
      setState(
        () => _error = 'Choose a period and account, and enter a valid amount.',
      );
      return;
    }
    await _runAction(() async {
      await hospitalityApi.putJson(
        'finance/planning/budgets/$budgetId/lines',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'periodStart': '$_budgetLinePeriod-01',
          'accountId': _budgetLineAccountId,
          'departmentId': null,
          'amount': amount,
          'driverType': 'Manual',
          'driverInputs': const <String, dynamic>{},
          'commentary': null,
        },
      );
      await _loadPlanningReferences();
    }, 'Budget line saved.');
  }

  Future<void> _changePlanningBudgetStatus(bool approve) async {
    final budgetId = _selectedBudgetId;
    if (_saving || budgetId == null) return;
    if (!approve && _budgetDecisionComment.trim().isEmpty) {
      setState(() => _error = 'Enter a comment for the budget decision.');
      return;
    }
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/planning/budgets/$budgetId/decision',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {'approve': approve, 'comment': _budgetDecisionComment.trim()},
      );
      await _loadPlanningReferences();
    }, approve ? 'Budget approved.' : 'Budget returned to Draft.');
  }

  Future<void> _submitPlanningBudget() async {
    final budgetId = _selectedBudgetId;
    if (_saving || budgetId == null) return;
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/planning/budgets/$budgetId/submit',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'comment': _budgetDecisionComment.trim().isEmpty
              ? null
              : _budgetDecisionComment.trim(),
        },
      );
      await _loadPlanningReferences();
    }, 'Budget sent for approval.');
  }

  Future<void> _lockPlanningBudget() async {
    final budgetId = _selectedBudgetId;
    if (_saving || budgetId == null || _currentUserRole != 'Owner') return;
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/planning/budgets/$budgetId/lock',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      await _loadPlanningReferences();
    }, 'Budget locked.');
  }

  Future<void> _createPlanningForecast() async {
    if (_saving) return;
    if (_forecastName.trim().isEmpty ||
        _forecastMeasure == null ||
        _forecastDataFrom.isEmpty ||
        _forecastDataTo.isEmpty ||
        _forecastWindow == null ||
        _forecastWindow! <= 0 ||
        _forecastHorizon == null ||
        _forecastHorizon! <= 0 ||
        (_forecastMeasure == 'Account' && _forecastAccountId == null)) {
      setState(
        () => _error =
            'Enter a forecast name, measure, valid data range, positive window and horizon, and account when required.',
      );
      return;
    }
    final measure = _forecastMeasure!;
    final window = _forecastWindow!;
    final horizon = _forecastHorizon!;
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/planning/forecasts',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'venueId': _selectedVenueId,
          'accountId': measure == 'Account' ? _forecastAccountId : null,
          'name': _forecastName.trim(),
          'measure': measure,
          'dataFrom': '$_forecastDataFrom-01',
          'dataTo': '$_forecastDataTo-01',
          'windowSize': window,
          'horizon': horizon,
          'includeProvisional': _forecastIncludeProvisional,
          'provisionalAcknowledgement':
              _forecastProvisionalReason.trim().isEmpty
              ? null
              : _forecastProvisionalReason.trim(),
          'method': _forecastMethod,
        },
      );
      await _loadPlanningReferences();
    }, 'Forecast created with its readiness snapshot.');
  }

  Future<void> _createPlanningScenario() async {
    final budgetId = _selectedBudgetId;
    if (_saving || budgetId == null) return;
    final revenueChange = _scenarioRevenue;
    final occupancyChange = _scenarioOccupancy;
    if (_scenarioName.trim().isEmpty ||
        revenueChange == null ||
        occupancyChange == null) {
      setState(
        () => _error = 'Enter a scenario name and both percentage changes.',
      );
      return;
    }
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/planning/scenarios',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'budgetVersionId': budgetId,
          'name': _scenarioName.trim(),
          'revenuePriceChangePercent': revenueChange,
          'occupancyChangePercent': occupancyChange,
          'wageCostChangePercent': 0,
          'supplierCostChangePercent': 0,
          'wageAccountIds': <String>[],
          'supplierAccountIds': <String>[],
        },
      );
      await _loadPlanningReferences();
    }, 'Scenario saved against the approved budget.');
  }

  Future<void> _loadPlanningLabor() async {
    if (_saving) return;
    await _runAction(() async {
      final response = await hospitalityApi.getJson(
        'finance/planning/labor',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        query: {
          'from': _trialFrom,
          'to': _trialTo,
          if (_selectedVenueId case final String venueId) 'venueId': venueId,
        },
      );
      if (response is Map) {
        setState(() {
          _planningLabor = Map<String, dynamic>.from(response);
        });
      }
    }, 'Labor analysis refreshed.');
  }

  Future<void> _runLedgerAudit() async {
    await _runAction(() async {
      final response = await hospitalityApi.postJson(
        'finance/ledger-health/run',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      if (response is Map) {
        setState(() => _ledgerHealth = Map<String, dynamic>.from(response));
      }
      await _loadAuditReferences();
    }, 'Ledger integrity audit completed.');
  }

  Future<void> _createAuditPlan() async {
    if (_auditPlanTitle.trim().isEmpty ||
        _auditPlanPeriodStart.isEmpty ||
        _auditPlanPeriodEnd.isEmpty) {
      setState(() => _error = 'Enter a title and valid audit period.');
      return;
    }
    final start = DateTime.tryParse(_auditPlanPeriodStart);
    final end = DateTime.tryParse(_auditPlanPeriodEnd);
    if (start == null || end == null || end.isBefore(start)) {
      setState(
        () => _error = 'The audit period end must not precede its start.',
      );
      return;
    }
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/audit-plans',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'title': _auditPlanTitle.trim(),
          'scope': _auditPlanScope.trim(),
          'periodStart': _auditPlanPeriodStart,
          'periodEnd': _auditPlanPeriodEnd,
          'dueDate': _auditPlanDueDate.isEmpty ? null : _auditPlanDueDate,
          'status': 'InProgress',
        },
      );
      await _loadAuditReferences();
    }, 'Financial audit plan created.');
  }

  Future<void> _createAuditFinding() async {
    if (_auditFindingTitle.trim().isEmpty ||
        _auditFindingDescription.trim().isEmpty ||
        _auditFindingSeverity == null) {
      setState(
        () => _error =
            'Enter a finding title and description, and choose severity.',
      );
      return;
    }
    final severity = _auditFindingSeverity!;
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/audit-findings',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'planId': _auditFindingPlanId,
          'title': _auditFindingTitle.trim(),
          'description': _auditFindingDescription.trim(),
          'severity': severity,
          'status': 'Open',
          'managementOwnerUserId': _auditFindingOwnerId,
          'managementResponse': null,
        },
      );
      await _loadAuditReferences();
    }, 'Audit finding recorded.');
  }

  Future<void> _createAuditEvidence() async {
    if (_auditEvidenceTitle.trim().isEmpty ||
        _auditEvidenceReference.trim().isEmpty) {
      setState(() => _error = 'Enter an evidence title and reference.');
      return;
    }
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/audit-evidence',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'planId': _auditEvidencePlanId,
          'findingId': _auditEvidenceFindingId,
          'title': _auditEvidenceTitle.trim(),
          'description': _auditEvidenceDescription.trim().isEmpty
              ? null
              : _auditEvidenceDescription.trim(),
          'reference': _auditEvidenceReference.trim(),
        },
      );
      await _loadAuditReferences();
    }, 'Evidence linked.');
  }

  Future<void> _updateAuditPlanStatus(
    Map<String, dynamic> plan,
    String status,
  ) async {
    final id = _string(plan, 'id');
    if (id == null) return;
    await _runAction(() async {
      await hospitalityApi.putJson(
        'finance/audit-plans/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'title': _string(plan, 'title') ?? '',
          'scope': _string(plan, 'scope') ?? '',
          'periodStart': _string(plan, 'periodStart'),
          'periodEnd': _string(plan, 'periodEnd'),
          'dueDate': _string(plan, 'dueDate'),
          'status': status,
        },
      );
      await _loadAuditReferences();
    }, 'Audit plan marked complete.');
  }

  Future<void> _signOffAuditPlan(Map<String, dynamic> plan) async {
    final id = _string(plan, 'id');
    if (id == null) return;
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/audit-plans/$id/sign-off',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      await _loadAuditReferences();
    }, 'Audit plan independently signed off.');
  }

  Future<void> _recordFindingResponse(
    Map<String, dynamic> finding,
    String nextStatus,
  ) async {
    final id = _string(finding, 'id');
    if (id == null) return;
    final controller = TextEditingController(
      text: _string(finding, 'managementResponse') ?? '',
    );
    final response = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          nextStatus == 'Resolved'
              ? 'Verify corrective action'
              : 'Record management response',
        ),
        content: TextField(
          controller: controller,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Management response / corrective action',
            alignLabelWithHint: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: controller.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (response == null || !mounted) return;
    await _runAction(
      () async {
        await hospitalityApi.putJson(
          'finance/audit-findings/$id',
          principal: ApiPrincipal.tenant,
          tenant: widget.session.tenant,
          body: {
            'planId': _string(finding, 'planId'),
            'title': _string(finding, 'title') ?? '',
            'description': _string(finding, 'description') ?? '',
            'severity': _string(finding, 'severity') ?? 'Medium',
            'status': nextStatus,
            'managementOwnerUserId': _string(finding, 'managementOwnerUserId'),
            'dueDate': _string(finding, 'dueDate'),
            'managementResponse': response,
          },
        );
        await _loadAuditReferences();
      },
      nextStatus == 'Resolved'
          ? 'Finding marked resolved.'
          : 'Management response recorded.',
    );
  }

  Future<void> _signOffAuditFinding(Map<String, dynamic> finding) async {
    final id = _string(finding, 'id');
    if (id == null) return;
    await _runAction(() async {
      await hospitalityApi.postJson(
        'finance/audit-findings/$id/sign-off',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: const {},
      );
      await _loadAuditReferences();
    }, 'Audit finding independently signed off.');
  }

  Future<void> _createBankReconciliation() async {
    if (_saving) return;
    final opening = double.tryParse(_bankOpeningStatementBalance);
    final closing = double.tryParse(_bankClosingStatementBalance);
    final from = DateTime.tryParse(_bankStatementFrom);
    final to = DateTime.tryParse(_bankStatementTo);
    if (_bankReconciliationAccountId.isEmpty ||
        from == null ||
        to == null ||
        opening == null ||
        closing == null ||
        to.isBefore(from)) {
      setState(
        () => _error =
            'Choose a bank account, valid statement range, and opening/closing balances.',
      );
      return;
    }
    await _runAction(
      () => hospitalityApi.postJson(
        'finance/bank-reconciliations',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'bankAccountId': _bankReconciliationAccountId,
          'statementFrom': _bankStatementFrom,
          'statementTo': _bankStatementTo,
          'openingBalance': opening,
          'closingBalance': closing,
        },
      ),
      'Bank reconciliation created.',
    );
  }

  Future<bool> _confirm(String title, String detail, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _deleteDraft(Map<String, dynamic> journal) async {
    final id = _string(journal, 'id');
    if (id == null || _string(journal, 'status') != 'Draft') return;
    if (_proposalsLoading || _proposalError != null) {
      setState(
        () => _notice =
            'Load approval data successfully before deleting this draft.',
      );
      return;
    }
    if (_journalHasOpenProposal(journal)) {
      setState(
        () => _notice =
            'Resolve or expire the linked approval proposal before deleting this draft.',
      );
      return;
    }
    if (!await _confirm(
      'Delete draft journal?',
      'This permanently deletes the unposted journal draft.',
      'Delete draft',
    )) {
      return;
    }
    await _runAction(
      () => hospitalityApi.deleteJson(
        'finance/journals/$id',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
      ),
      'Draft journal deleted.',
    );
  }

  Future<void> _reverseJournal(Map<String, dynamic> journal) async {
    final id = _string(journal, 'id');
    if (id == null ||
        _string(journal, 'status') != 'Posted' ||
        journal['reversalOfId'] != null) {
      return;
    }
    final reasonController = TextEditingController();
    var reversalDate = _today();
    final reversal = await showDialog<_JournalReversalInput>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Reverse posted journal'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final selected = await showDatePicker(
                    context: context,
                    initialDate: DateTime.parse(reversalDate),
                    firstDate: MobileDateBounds.earliest(),
                    lastDate: MobileDateBounds.latest(),
                  );
                  if (selected != null) {
                    setDialogState(() => reversalDate = _dateOnly(selected));
                  }
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text('Reversal date · $reversalDate'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextField(
                controller: reasonController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reason for reversal',
                  alignLabelWithHint: true,
                ),
                onChanged: (_) => setDialogState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: reasonController.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      _JournalReversalInput(
                        date: reversalDate,
                        reason: reasonController.text.trim(),
                      ),
                    ),
              child: const Text('Create reversal'),
            ),
          ],
        ),
      ),
    );
    reasonController.dispose();
    if (reversal == null || !mounted) return;
    await _runAction(
      () => hospitalityApi.postJson(
        'finance/journals/$id/reverse',
        principal: ApiPrincipal.tenant,
        tenant: widget.session.tenant,
        body: {
          'idempotencyKey': newIdempotencyKey(),
          'reversalDate': reversal.date,
          'reason': reversal.reason,
        },
      ),
      'Reversal journal created.',
    );
  }

  Future<void> _runAction(
    Future<dynamic> Function() action,
    String successMessage,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() => _notice = successMessage);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openDetails(Map<String, dynamic> journal) async {
    final id = _string(journal, 'id');
    if (id == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _JournalDetailSheet(
        session: widget.session,
        journalId: id,
        currency: _baseCurrencyCode,
      ),
    );
  }

  Future<void> _selectDate() async {
    final current = DateTime.tryParse(_journalDate) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: MobileDateBounds.earliest(),
      lastDate: MobileDateBounds.latest(),
    );
    if (selected != null) setState(() => _journalDate = _dateOnly(selected));
  }

  void _updateLine(int index, _JournalLineEditor line) {
    setState(() => _lines[index] = line);
  }

  void _addLine() {
    if (_lines.length >= 500) return;
    setState(() => _lines = [..._lines, _newLine()]);
  }

  void _removeLine(int index) {
    if (_lines.length <= 2) return;
    setState(() => _lines.removeAt(index));
  }

  double _lineTotal(String Function(_JournalLineEditor) getValue) =>
      _lines.fold<double>(
        0,
        (sum, line) => sum + (double.tryParse(getValue(line)) ?? 0),
      );

  String _money(double amount) {
    final formatted = amount.toStringAsFixed(4);
    final trimmed = formatted.replaceFirst(RegExp(r'\.?0+$'), '');
    return '${_baseCurrencyCode ?? 'Currency not set'} $trimmed';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Finance'),
      actions: [
        IconButton(
          tooltip: 'Refresh finance',
          onPressed: _loading || _saving ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null && _accounts.isEmpty && _journals.isEmpty
        ? _FinanceError(message: _error!, onRetry: () => _load())
        : RefreshIndicator(
            onRefresh: () => _load(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(MobileSpacing.fieldInset),
              children: [
                Text(
                  switch (_section) {
                    'ledger' => 'Journal ledger',
                    'accounts' => 'Chart of accounts',
                    'periods' => 'Accounting periods',
                    'fx' => 'FX & settings',
                    'trial-balance' => 'Trial balance',
                    'workflows' => 'AR/AP & banking',
                    'readiness' => 'Data readiness',
                    'planning' => 'Planning',
                    _ => 'Financial audit',
                  },
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: MobileSpacing.xxs),
                Wrap(
                  spacing: MobileSpacing.xxsPlus,
                  runSpacing: MobileSpacing.xxs,
                  children: [
                    for (final section in const [
                      ('ledger', 'Journal ledger'),
                      ('accounts', 'Chart of accounts'),
                      ('periods', 'Accounting periods'),
                      ('fx', 'FX & settings'),
                      ('trial-balance', 'Trial balance'),
                      ('workflows', 'AR/AP & banking'),
                      ('readiness', 'Data readiness'),
                      ('planning', 'Planning'),
                      ('audit', 'Financial audit'),
                    ])
                      ChoiceChip(
                        label: Text(section.$2),
                        selected: _section == section.$1,
                        onSelected: _saving
                            ? null
                            : (selected) {
                                if (selected) {
                                  setState(() => _section = section.$1);
                                }
                              },
                      ),
                  ],
                ),
                if (_section == 'ledger') ...[
                  const SizedBox(height: MobileSpacing.xs),
                  Text(
                    'Tenant ledger currency: ${_baseCurrencyCode ?? 'Not configured'}',
                    style: const TextStyle(color: MobilePalette.mutedText),
                  ),
                ],
                if (_error != null)
                  _FinanceBanner(message: _error!, error: true),
                if (_proposalError != null)
                  _FinanceBanner(
                    message:
                        'Approval proposals could not be loaded: $_proposalError',
                    error: true,
                  ),
                if (_notice != null)
                  _FinanceBanner(message: _notice!, error: false),
                const SizedBox(height: MobileSpacing.buttonVertical),
                if (_section != 'periods' &&
                    _section != 'fx' &&
                    _venues.isNotEmpty)
                  DropdownButtonFormField<String>(
                    key: ValueKey('property-scope-$_selectedVenueId'),
                    initialValue: _selectedVenueId ?? '',
                    decoration: const InputDecoration(
                      labelText: 'Property scope',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All properties / tenant-wide'),
                      ),
                      for (final venue in _venues)
                        if (_string(venue, 'id') case final String id)
                          DropdownMenuItem(
                            value: id,
                            child: Text(
                              _string(venue, 'name') ?? 'Property',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            setState(() {
                              _selectedVenueId = value == null || value.isEmpty
                                  ? null
                                  : value;
                              _parentAccountId = null;
                              _page = 1;
                            });
                            _load(requestedPage: 1);
                          },
                  ),
                const SizedBox(height: MobileSpacing.sm),
                if (_section == 'ledger') ...[
                  _buildDraftForm(),
                  const SizedBox(height: MobileSpacing.fieldInset),
                  _buildJournalList(),
                ] else if (_section == 'accounts')
                  _buildAccounts(),
                if (_section == 'periods') _buildPeriods(),
                if (_section == 'fx') _buildFxAndSettings(),
                if (_section == 'trial-balance') _buildTrialBalance(),
                if (_section == 'workflows') _buildWorkflows(),
                if (_section == 'readiness') _buildReadiness(),
                if (_section == 'planning') _buildPlanning(),
                if (_section == 'audit') _buildAudit(),
              ],
            ),
          ),
  );

  Widget _buildDraftForm() => Card(
    child: ExpansionTile(
      leading: const Icon(Icons.post_add_outlined, color: indigo),
      title: const Text(
        'Create journal draft',
        style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
      ),
      subtitle: const Text('Drafts are saved without posting'),
      childrenPadding: const EdgeInsets.fromLTRB(
        MobileSpacing.fieldInset,
        0,
        MobileSpacing.fieldInset,
        MobileSpacing.md,
      ),
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'A draft can be submitted as a ManualJournal proposal. Approval and posting require separate users.',
            style: TextStyle(color: MobilePalette.warningText),
          ),
        ),
        const SizedBox(height: MobileSpacing.sm),
        OutlinedButton.icon(
          onPressed: _saving ? null : _selectDate,
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text('Journal date · $_journalDate'),
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextField(
          onChanged: (value) => _description = value,
          decoration: const InputDecoration(labelText: 'Description'),
        ),
        const SizedBox(height: MobileSpacing.sm),
        if (_activeAccounts.isEmpty)
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'No active chart-of-account entries are available for this property scope.',
              style: TextStyle(color: MobilePalette.warningText),
            ),
          ),
        for (var index = 0; index < _lines.length; index++) ...[
          _buildJournalLine(index),
          const SizedBox(height: MobileSpacing.buttonVertical),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _saving || _lines.length >= 500 ? null : _addLine,
            icon: const Icon(Icons.add),
            label: const Text('Add line'),
          ),
        ),
        const SizedBox(height: MobileSpacing.xs),
        _FinanceSummaryLine(
          label: 'Debits',
          value: _money(_lineTotal((line) => line.debit)),
        ),
        _FinanceSummaryLine(
          label: 'Credits',
          value: _money(_lineTotal((line) => line.credit)),
        ),
        const SizedBox(height: MobileSpacing.sm),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _saving || _activeAccounts.isEmpty ? null : _createDraft,
            icon: _saving
                ? const SizedBox(
                    width: MobileLayout.inlineProgressIndicatorSize,
                    height: MobileLayout.inlineProgressIndicatorSize,
                    child: CircularProgressIndicator(
                      strokeWidth: MobileLayout.progressStrokeWidth,
                    ),
                  )
                : const Icon(Icons.save_outlined),
            label: Text(_saving ? 'Saving…' : 'Save draft journal'),
          ),
        ),
      ],
    ),
  );

  Widget _buildAccounts() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Card(
        child: ExpansionTile(
          leading: const Icon(Icons.addchart_outlined, color: indigo),
          title: const Text(
            'Add account',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            _selectedVenueId == null
                ? 'Create a tenant-wide account'
                : 'Create an account for the selected property',
          ),
          childrenPadding: const EdgeInsets.fromLTRB(
            MobileSpacing.fieldInset,
            0,
            MobileSpacing.fieldInset,
            MobileSpacing.md,
          ),
          children: [
            TextFormField(
              key: ValueKey('account-code-$_accountCode'),
              initialValue: _accountCode,
              decoration: const InputDecoration(labelText: 'Account code'),
              onChanged: (value) => _accountCode = value,
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextFormField(
              key: ValueKey('account-name-$_accountName'),
              initialValue: _accountName,
              decoration: const InputDecoration(labelText: 'Account name'),
              onChanged: (value) => _accountName = value,
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _accountType,
              decoration: const InputDecoration(labelText: 'Account type'),
              items: const [
                DropdownMenuItem(value: 'Asset', child: Text('Asset')),
                DropdownMenuItem(value: 'Liability', child: Text('Liability')),
                DropdownMenuItem(value: 'Equity', child: Text('Equity')),
                DropdownMenuItem(value: 'Revenue', child: Text('Revenue')),
                DropdownMenuItem(value: 'Expense', child: Text('Expense')),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _accountType = value),
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _normalBalance,
              decoration: const InputDecoration(labelText: 'Normal balance'),
              items: const [
                DropdownMenuItem(value: 'Debit', child: Text('Debit')),
                DropdownMenuItem(value: 'Credit', child: Text('Credit')),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _normalBalance = value),
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              key: ValueKey('parent-account-$_selectedVenueId'),
              initialValue: _parentAccountId ?? '',
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Parent account'),
              items: [
                const DropdownMenuItem(value: '', child: Text('No parent')),
                for (final account in _visibleAccounts)
                  if (_string(account, 'id') case final String id)
                    DropdownMenuItem(
                      value: id,
                      child: Text(
                        '${_string(account, 'code') ?? ''} — ${_string(account, 'name') ?? 'Account'}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(
                      () => _parentAccountId = value == null || value.isEmpty
                          ? null
                          : value,
                    ),
            ),
            const SizedBox(height: MobileSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _createAccount,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save account'),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      Text(
        'Accounts',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_visibleAccounts.isEmpty)
        const _FinanceEmpty(
          title: 'No chart-of-account entries',
          detail: 'Add an account to establish the ledger structure.',
        )
      else
        for (final account in _visibleAccounts) ...[
          _accountCard(account),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _accountCard(Map<String, dynamic> account) {
    final active = account['isActive'] == true;
    final parentId = _string(account, 'parentId');
    final parent = parentId == null
        ? null
        : _visibleAccounts.where((item) => _string(item, 'id') == parentId);
    final venueId = _string(account, 'venueId');
    final venue = venueId == null
        ? null
        : _venues.where((item) => _string(item, 'id') == venueId);
    return Card(
      child: ListTile(
        title: Text(
          '${_string(account, 'code') ?? 'No code'} · ${_string(account, 'name') ?? 'Account'}',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            '${_string(account, 'accountType') ?? 'Type unavailable'} · '
                '${_string(account, 'normalBalance') ?? 'Balance unavailable'}',
            if (parent?.isNotEmpty == true)
              'Parent: ${_string(parent!.first, 'code') ?? ''} '
                  '${_string(parent.first, 'name') ?? ''}',
            venue?.isNotEmpty == true
                ? 'Property: ${_string(venue!.first, 'name') ?? 'Selected property'}'
                : 'Tenant-wide',
            active ? 'Active' : 'Inactive',
          ].join('\n'),
        ),
        isThreeLine: true,
        trailing: IconButton(
          tooltip: active ? 'Deactivate account' : 'Activate account',
          onPressed: _saving
              ? null
              : () => _setAccountActive(account, isActive: !active),
          icon: Icon(
            active ? Icons.toggle_on_outlined : Icons.toggle_off_outlined,
            color: active ? teal : MobilePalette.mutedText,
            size: MobileIconSize.large,
          ),
        ),
      ),
    );
  }

  Widget _buildTrialBalance() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(MobileSpacing.fieldInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton.icon(
                onPressed: _saving ? null : () => _selectTrialDate(from: true),
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text('From · $_trialFrom'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              OutlinedButton.icon(
                onPressed: _saving ? null : () => _selectTrialDate(from: false),
                icon: const Icon(Icons.event_outlined),
                label: Text('To · $_trialTo'),
              ),
              const SizedBox(height: MobileSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _runTrialBalance,
                  icon: _saving
                      ? const SizedBox(
                          width: MobileLayout.inlineProgressIndicatorSize,
                          height: MobileLayout.inlineProgressIndicatorSize,
                          child: CircularProgressIndicator(
                            strokeWidth: MobileLayout.progressStrokeWidth,
                          ),
                        )
                      : const Icon(Icons.play_arrow_outlined),
                  label: Text(_saving ? 'Running…' : 'Run report'),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      if (_trialBalance != null) _trialBalanceResult(),
    ],
  );

  Widget _trialBalanceResult() {
    final report = _trialBalance!;
    final rawLines = report['lines'];
    final lines = rawLines is List
        ? rawLines
              .whereType<Map>()
              .map((line) => Map<String, dynamic>.from(line))
              .toList()
        : <Map<String, dynamic>>[];
    final debit = _number(report['totalDebit']) ?? 0;
    final credit = _number(report['totalCredit']) ?? 0;
    final outOfBalance = (debit - credit).abs() > 0.00005;
    final from = _string(report, 'from') ?? _trialFrom;
    final to = _string(report, 'to') ?? _trialTo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Trial balance · $from to $to',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: enamel,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: MobileSpacing.xxs),
        Text(
          'Ledger currency: ${_baseCurrencyCode ?? 'Not configured'}',
          style: const TextStyle(color: MobilePalette.mutedText),
        ),
        const SizedBox(height: MobileSpacing.xs),
        if (lines.isEmpty)
          const _FinanceEmpty(
            title: 'No posted ledger lines',
            detail: 'No posted journal activity matched this report range.',
          )
        else
          for (final line in lines) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(MobileSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_string(line, 'code') ?? ''} — ${_string(line, 'name') ?? 'Account'}',
                      style: const TextStyle(
                        color: enamel,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: MobileSpacing.xxs),
                    Text(
                      _string(line, 'accountType') ?? 'Type unavailable',
                      style: const TextStyle(color: MobilePalette.mutedText),
                    ),
                    const SizedBox(height: MobileSpacing.xxsPlus),
                    _FinanceSummaryLine(
                      label: 'Debit',
                      value: _money(_number(line['debit']) ?? 0),
                    ),
                    _FinanceSummaryLine(
                      label: 'Credit',
                      value: _money(_number(line['credit']) ?? 0),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
          ],
        Card(
          color: outOfBalance
              ? MobilePalette.errorSurface
              : MobilePalette.successSurface,
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Totals',
                  style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
                ),
                _FinanceSummaryLine(label: 'Debit', value: _money(debit)),
                _FinanceSummaryLine(label: 'Credit', value: _money(credit)),
                if (outOfBalance)
                  const Text(
                    'The posted journal ledger is out of balance for this report range.',
                    style: TextStyle(color: MobilePalette.errorText),
                  )
                else
                  const Text(
                    'The posted journal ledger is balanced.',
                    style: TextStyle(color: MobilePalette.successText),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReadiness() {
    final periods = _readinessPeriods;
    if (_readinessPeriodId != null &&
        !periods.any((period) => _string(period, 'id') == _readinessPeriodId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _readinessPeriodId = null;
          _readinessAssessment = null;
          _readinessError = null;
        });
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'A trusted baseline requires a closed period, healthy ledger, reconciled subledgers, signed-off bank statements, and approved inventory counts.',
          style: TextStyle(color: MobilePalette.mutedText),
        ),
        const SizedBox(height: MobileSpacing.buttonVertical),
        if (periods.isEmpty)
          const _FinanceEmpty(
            title: 'No accounting periods in this scope',
            detail:
                'Create an accounting period before assessing planning readiness.',
          )
        else
          DropdownButtonFormField<String>(
            initialValue: _readinessPeriodId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Accounting period'),
            items: [
              for (final period in periods)
                if (_string(period, 'id') case final String id)
                  DropdownMenuItem(
                    value: id,
                    child: Text(
                      '${_string(period, 'periodStart') ?? ''} to ${_string(period, 'periodEnd') ?? ''} · ${_string(period, 'status') ?? ''}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
            ],
            onChanged: _saving
                ? null
                : (value) async {
                    setState(() {
                      _readinessPeriodId = value;
                      _readinessAssessment = null;
                      _readinessError = null;
                    });
                    await _loadReadiness();
                  },
          ),
        const SizedBox(height: MobileSpacing.sm),
        if (_readinessPeriodId != null)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed:
                  _saving || _readinessLoading || _readinessPeriodId == null
                  ? null
                  : () => _loadReadiness(evaluate: true),
              icon: _readinessLoading
                  ? const SizedBox(
                      width: MobileLayout.inlineProgressIndicatorSize,
                      height: MobileLayout.inlineProgressIndicatorSize,
                      child: CircularProgressIndicator(
                        strokeWidth: MobileLayout.progressStrokeWidth,
                      ),
                    )
                  : const Icon(Icons.shield_outlined),
              label: Text(
                _readinessLoading
                    ? 'Checking readiness…'
                    : 'Evaluate readiness',
              ),
            ),
          ),
        if (_readinessError != null)
          _FinanceBanner(message: _readinessError!, error: true),
        if (_readinessLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: MobileSpacing.lg),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_readinessPeriodId != null &&
            _readinessError == null &&
            _readinessAssessment == null)
          const _FinanceEmpty(
            title: 'No readiness assessment',
            detail:
                'Evaluate this period to record a tenant- and venue-scoped readiness snapshot.',
          )
        else if (_readinessAssessment != null)
          _readinessResult(),
      ],
    );
  }

  Widget _readinessResult() {
    final assessment = _readinessAssessment!;
    final status = _string(assessment, 'status') ?? 'Unknown';
    final stale = assessment['isStale'] == true;
    final checks = assessment['checks'];
    final resultTitle = stale
        ? 'Stale · provisional'
        : status == 'Trusted'
        ? 'Trusted for planning'
        : 'Provisional data';
    final staleReason = _string(assessment, 'staleReason');
    final evaluatedAt = _string(assessment, 'evaluatedAt');
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(MobileSpacing.fieldInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  resultTitle,
                  style: const TextStyle(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (evaluatedAt != null)
                  Text(
                    'Evaluated $evaluatedAt',
                    style: const TextStyle(color: MobilePalette.mutedText),
                  ),
                if (staleReason != null)
                  Padding(
                    padding: const EdgeInsets.only(top: MobileSpacing.xxsPlus),
                    child: Text(
                      staleReason,
                      style: const TextStyle(color: MobilePalette.warningText),
                    ),
                  ),
              ],
            ),
          ),
          if (checks is List)
            for (final rawCheck in checks)
              if (rawCheck is Map)
                _readinessCheck(Map<String, dynamic>.from(rawCheck)),
        ],
      ),
    );
  }

  Widget _buildPlanning() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: MobileSpacing.xxsPlus,
        runSpacing: MobileSpacing.xxs,
        children: [
          for (final section in const [
            ('budgets', 'Budgets'),
            ('forecasts', 'Forecasts'),
            ('scenarios', 'Scenarios'),
            ('labor', 'Labor analysis'),
          ])
            ChoiceChip(
              label: Text(section.$2),
              selected: _planningSection == section.$1,
              onSelected: _saving
                  ? null
                  : (selected) {
                      if (selected) {
                        setState(() => _planningSection = section.$1);
                      }
                    },
            ),
        ],
      ),
      const SizedBox(height: MobileSpacing.sm),
      if (_planningSection == 'budgets') _buildPlanningBudgets(),
      if (_planningSection == 'forecasts') _buildPlanningForecasts(),
      if (_planningSection == 'scenarios') _buildPlanningScenarios(),
      if (_planningSection == 'labor') _buildPlanningLabor(),
    ],
  );

  Widget _buildPlanningBudgets() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(MobileSpacing.fieldInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                initialValue: _budgetName,
                decoration: const InputDecoration(labelText: 'Budget name'),
                onChanged: (value) => _budgetName = value,
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                initialValue: _budgetFiscalYear.toString(),
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Fiscal year'),
                onChanged: (value) {
                  final year = int.tryParse(value);
                  if (year != null) _budgetFiscalYear = year;
                },
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _budgetIncludeProvisional,
                title: const Text('Include provisional periods'),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: _currentUserRole == 'Owner' && !_saving
                    ? (value) => setState(
                        () => _budgetIncludeProvisional = value == true,
                      )
                    : null,
              ),
              if (_budgetIncludeProvisional)
                TextFormField(
                  initialValue: _budgetProvisionalReason,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Owner acknowledgement and reason',
                  ),
                  onChanged: (value) => _budgetProvisionalReason = value,
                ),
              const SizedBox(height: MobileSpacing.xs),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _createPlanningBudget,
                  icon: const Icon(Icons.add),
                  label: const Text('Create draft budget'),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      if (_planningBudgets.isEmpty)
        const _FinanceEmpty(
          title: 'No budgets',
          detail: 'Create a budget to establish a planning baseline.',
        )
      else
        for (final budget in _planningBudgets) ...[
          Card(
            child: InkWell(
              onTap: _saving
                  ? null
                  : () async {
                      setState(() => _selectedBudgetId = _string(budget, 'id'));
                      await _loadPlanningVariance();
                    },
              child: Padding(
                padding: const EdgeInsets.all(MobileSpacing.fieldInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _string(budget, 'name') ?? 'Budget',
                            style: const TextStyle(
                              color: enamel,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (_selectedBudgetId == _string(budget, 'id'))
                          const Icon(Icons.check_circle_outline, color: teal),
                      ],
                    ),
                    const SizedBox(height: MobileSpacing.xxs),
                    Text(
                      '${_string(budget, 'fiscalYear') ?? ''} · ${_string(budget, 'status') ?? 'Unknown'} · '
                      '${_string(budget, 'trustStatus') ?? 'Trust unavailable'}',
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      if (_selectedBudgetId != null) _budgetActions(),
    ],
  );

  Widget _budgetActions() {
    Map<String, dynamic>? budget;
    for (final item in _planningBudgets) {
      if (_string(item, 'id') == _selectedBudgetId) {
        budget = item;
        break;
      }
    }
    if (budget == null) return const SizedBox.shrink();
    final status = _string(budget, 'status') ?? '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.fieldInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Selected budget',
              style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _budgetLineAccountId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Budget account'),
              items: [
                for (final account in _accounts)
                  if (_string(account, 'accountType') == 'Revenue' ||
                      _string(account, 'accountType') == 'Expense')
                    if (_string(account, 'id') case final String id)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          '${_string(account, 'code') ?? ''} — ${_string(account, 'name') ?? 'Account'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
              ],
              onChanged: (value) =>
                  setState(() => _budgetLineAccountId = value),
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextFormField(
              initialValue: _budgetLinePeriod,
              decoration: const InputDecoration(
                labelText: 'Period month (YYYY-MM)',
              ),
              onChanged: (value) => _budgetLinePeriod = value,
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextFormField(
              initialValue: _budgetLineAmount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Amount'),
              onChanged: (value) => _budgetLineAmount = value,
            ),
            const SizedBox(height: MobileSpacing.buttonVertical),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _saving ? null : _savePlanningBudgetLine,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save budget line'),
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextField(
              onChanged: (value) => _budgetDecisionComment = value,
              decoration: const InputDecoration(labelText: 'Approval comment'),
            ),
            const SizedBox(height: MobileSpacing.xs),
            Wrap(
              spacing: MobileSpacing.xs,
              runSpacing: MobileSpacing.xs,
              children: [
                if (status == 'Draft')
                  OutlinedButton(
                    onPressed: _saving ? null : _submitPlanningBudget,
                    child: const Text('Submit'),
                  ),
                if (status == 'Submitted' && _currentUserRole == 'Owner') ...[
                  FilledButton(
                    onPressed: _saving
                        ? null
                        : () => _changePlanningBudgetStatus(true),
                    child: const Text('Approve'),
                  ),
                  OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () => _changePlanningBudgetStatus(false),
                    child: const Text('Return to Draft'),
                  ),
                ],
                if (status == 'Approved' && _currentUserRole == 'Owner')
                  OutlinedButton(
                    onPressed: _saving ? null : _lockPlanningBudget,
                    child: const Text('Lock'),
                  ),
              ],
            ),
            if (_planningVariance != null) ...[
              const SizedBox(height: MobileSpacing.sm),
              Text(
                'Budget variance',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              _FinanceSummaryLine(
                label: 'Budget revenue',
                value: '${_planningVariance!['budgetRevenue']}',
              ),
              _FinanceSummaryLine(
                label: 'Actual revenue',
                value: '${_planningVariance!['actualRevenue']}',
              ),
              _FinanceSummaryLine(
                label: 'Budget expenses',
                value: '${_planningVariance!['budgetExpenses']}',
              ),
              _FinanceSummaryLine(
                label: 'Actual expenses',
                value: '${_planningVariance!['actualExpenses']}',
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlanningForecasts() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(MobileSpacing.fieldInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                initialValue: _forecastName,
                decoration: const InputDecoration(labelText: 'Forecast name'),
                onChanged: (value) => _forecastName = value,
              ),
              const SizedBox(height: MobileSpacing.xs),
              DropdownButtonFormField<String>(
                initialValue: _forecastMeasure,
                decoration: const InputDecoration(labelText: 'Measure'),
                items: const [
                  DropdownMenuItem(value: 'Revenue', child: Text('Revenue')),
                  DropdownMenuItem(value: 'Expense', child: Text('Expense')),
                  DropdownMenuItem(value: 'Account', child: Text('Account')),
                  DropdownMenuItem(
                    value: 'Occupancy',
                    child: Text('Occupancy'),
                  ),
                  DropdownMenuItem(value: 'Covers', child: Text('Covers')),
                  DropdownMenuItem(
                    value: 'Purchasing',
                    child: Text('Purchasing'),
                  ),
                  DropdownMenuItem(value: 'CashFlow', child: Text('Cash flow')),
                ],
                onChanged: (value) => setState(() => _forecastMeasure = value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                initialValue: _forecastDataFrom,
                decoration: const InputDecoration(
                  labelText: 'Baseline from (YYYY-MM)',
                ),
                onChanged: (value) => _forecastDataFrom = value,
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                initialValue: _forecastDataTo,
                decoration: const InputDecoration(
                  labelText: 'Baseline to (YYYY-MM)',
                ),
                onChanged: (value) => _forecastDataTo = value,
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                initialValue: _forecastWindow?.toString() ?? '',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Moving average window (months)',
                ),
                onChanged: (value) => _forecastWindow = int.tryParse(value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                initialValue: _forecastHorizon?.toString() ?? '',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Forecast horizon (months)',
                ),
                onChanged: (value) => _forecastHorizon = int.tryParse(value),
              ),
              const SizedBox(height: MobileSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _createPlanningForecast,
                  icon: const Icon(Icons.insights_outlined),
                  label: const Text('Create forecast'),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      if (_planningForecasts.isEmpty)
        const _FinanceEmpty(
          title: 'No forecasts',
          detail: 'Create a transparent monthly forecast from posted actuals.',
        )
      else
        for (final forecast in _planningForecasts) ...[
          Card(
            child: ListTile(
              title: Text(
                _string(forecast, 'name') ?? 'Forecast',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(forecast, 'measure') ?? ''} · ${_string(forecast, 'method') ?? ''}'
                '${forecast['isStale'] == true ? ' · Stale' : ''}',
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildPlanningScenarios() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(MobileSpacing.fieldInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                initialValue: _scenarioName,
                decoration: const InputDecoration(labelText: 'Scenario name'),
                onChanged: (value) => _scenarioName = value,
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                initialValue: _scenarioRevenue?.toString() ?? '',
                decoration: const InputDecoration(
                  labelText: 'Revenue price change %',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                onChanged: (value) => _scenarioRevenue = double.tryParse(value),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                initialValue: _scenarioOccupancy?.toString() ?? '',
                decoration: const InputDecoration(
                  labelText: 'Occupancy change %',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                onChanged: (value) =>
                    _scenarioOccupancy = double.tryParse(value),
              ),
              const SizedBox(height: MobileSpacing.sm),
              FilledButton.icon(
                onPressed: _saving ? null : _createPlanningScenario,
                icon: const Icon(Icons.tune_outlined),
                label: const Text('Save scenario'),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      if (_planningScenarios.isEmpty)
        const _FinanceEmpty(
          title: 'No scenarios',
          detail: 'Create a scenario against an approved or locked budget.',
        )
      else
        for (final scenario in _planningScenarios) ...[
          Card(
            child: ListTile(
              title: Text(
                _string(scenario, 'name') ?? 'Scenario',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                'Approved ${scenario['approvedTotal']} · '
                'Scenario ${scenario['scenarioTotal']} · '
                'Change ${scenario['change']}',
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildPlanningLabor() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FilledButton.icon(
        onPressed: _saving ? null : _loadPlanningLabor,
        icon: const Icon(Icons.analytics_outlined),
        label: const Text('Load labor analysis'),
      ),
      const SizedBox(height: MobileSpacing.sm),
      if (_planningLabor == null)
        const _FinanceEmpty(
          title: 'No labor analysis',
          detail: 'Load payroll and revenue indicators for the selected range.',
        )
      else
        Card(
          child: Padding(
            padding: const EdgeInsets.all(MobileSpacing.fieldInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FinanceSummaryLine(
                  label: 'Range',
                  value:
                      '${_planningLabor!['from']} to ${_planningLabor!['to']}',
                ),
                _FinanceSummaryLine(
                  label: 'Payroll expense',
                  value: '${_planningLabor!['postedPayrollExpense']}',
                ),
                _FinanceSummaryLine(
                  label: 'Revenue',
                  value: '${_planningLabor!['revenue']}',
                ),
                _FinanceSummaryLine(
                  label: 'Labor / revenue',
                  value:
                      '${_planningLabor!['laborCostPercentOfRevenue'] ?? 'Unavailable'}',
                ),
                _FinanceSummaryLine(
                  label: 'Payroll hours',
                  value: '${_planningLabor!['payrollHours']}',
                ),
                _FinanceSummaryLine(
                  label: 'Overtime hours',
                  value: '${_planningLabor!['payrollOvertimeHours']}',
                ),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _readinessCheck(Map<String, dynamic> check) {
    final key = _string(check, 'checkKey') ?? 'Readiness check';
    final result = _string(check, 'result') ?? 'Unknown';
    final reason = _string(check, 'reason') ?? 'No detail available.';
    final evidence = check['evidence'];
    Color color;
    if (result == 'Pass') {
      color = MobilePalette.successText;
    } else if (result == 'Warning') {
      color = MobilePalette.warningText;
    } else if (result == 'NotApplicable') {
      color = MobilePalette.mutedText;
    } else {
      color = MobilePalette.errorText;
    }
    return ExpansionTile(
      title: Text(
        key.replaceAll('-', ' '),
        style: const TextStyle(color: enamel, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(reason),
      trailing: Text(
        result,
        style: TextStyle(color: color, fontWeight: FontWeight.w700),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(
        MobileSpacing.md,
        0,
        MobileSpacing.md,
        MobileSpacing.fieldInset,
      ),
      children: [
        Text(
          evidence == null
              ? 'No evidence returned.'
              : const JsonEncoder.withIndent('  ').convert(evidence),
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: MobileTypography.bodySmall,
            color: MobilePalette.strongText,
          ),
        ),
      ],
    );
  }

  Widget _buildAudit() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(MobileSpacing.fieldInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ledger integrity',
                style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: MobileSpacing.xxs),
              const Text(
                'Check balanced journals, source links, posting health, and control-account reconciliations.',
                style: TextStyle(color: MobilePalette.mutedText),
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              FilledButton.icon(
                onPressed: _saving ? null : _runLedgerAudit,
                icon: const Icon(Icons.health_and_safety_outlined),
                label: const Text('Run audit'),
              ),
              if (_ledgerHealth != null) ...[
                const SizedBox(height: MobileSpacing.buttonVertical),
                _FinanceSummaryLine(
                  label: 'Status',
                  value: _string(_ledgerHealth!, 'status') ?? 'Unknown',
                ),
                _FinanceSummaryLine(
                  label: 'Findings',
                  value: '${_ledgerHealth!['findingCount'] ?? 0}',
                ),
                if (_ledgerHealth!['findings'] is List)
                  for (final rawFinding in _ledgerHealth!['findings'] as List)
                    if (rawFinding is Map)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(MobileSpacing.sm),
                          child: Text(
                            '${_string(Map<String, dynamic>.from(rawFinding), 'category') ?? 'Finding'} · '
                            '${_string(Map<String, dynamic>.from(rawFinding), 'details') ?? 'No details'}',
                          ),
                        ),
                      ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      _auditPlanForm(),
      const SizedBox(height: MobileSpacing.fieldInset),
      _auditFindingForm(),
      const SizedBox(height: MobileSpacing.fieldInset),
      _auditEvidenceForm(),
    ],
  );

  Widget _auditPlanForm() => Card(
    child: ExpansionTile(
      leading: const Icon(Icons.assignment_outlined, color: indigo),
      title: const Text(
        'Audit plans',
        style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(
        MobileSpacing.fieldInset,
        0,
        MobileSpacing.fieldInset,
        MobileSpacing.md,
      ),
      children: [
        TextFormField(
          initialValue: _auditPlanTitle,
          decoration: const InputDecoration(labelText: 'Plan title'),
          onChanged: (value) => _auditPlanTitle = value,
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextFormField(
          initialValue: _auditPlanScope,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Scope / planned procedures',
            alignLabelWithHint: true,
          ),
          onChanged: (value) => _auditPlanScope = value,
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextFormField(
          initialValue: _auditPlanPeriodStart,
          decoration: const InputDecoration(
            labelText: 'Period start (YYYY-MM-DD)',
          ),
          onChanged: (value) => _auditPlanPeriodStart = value,
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextFormField(
          initialValue: _auditPlanPeriodEnd,
          decoration: const InputDecoration(
            labelText: 'Period end (YYYY-MM-DD)',
          ),
          onChanged: (value) => _auditPlanPeriodEnd = value,
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextFormField(
          initialValue: _auditPlanDueDate,
          decoration: const InputDecoration(labelText: 'Due date (YYYY-MM-DD)'),
          onChanged: (value) => _auditPlanDueDate = value,
        ),
        const SizedBox(height: MobileSpacing.sm),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _saving ? null : _createAuditPlan,
            icon: const Icon(Icons.add),
            label: const Text('Create audit plan'),
          ),
        ),
        const SizedBox(height: MobileSpacing.sm),
        if (_auditPlans.isEmpty)
          const _FinanceEmpty(
            title: 'No audit plans',
            detail: 'Create a plan to define audit scope and coverage.',
          )
        else
          for (final plan in _auditPlans)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(MobileSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _string(plan, 'title') ?? 'Audit plan',
                      style: const TextStyle(
                        color: enamel,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: MobileSpacing.xxs),
                    Text(
                      '${_string(plan, 'periodStart') ?? ''} – ${_string(plan, 'periodEnd') ?? ''} · '
                      '${_string(plan, 'status') ?? 'Unknown'}',
                    ),
                    if (_string(plan, 'scope') case final String scope
                        when scope.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: MobileSpacing.xxsPlus,
                        ),
                        child: Text(scope),
                      ),
                    const SizedBox(height: MobileSpacing.xs),
                    Wrap(
                      spacing: MobileSpacing.xs,
                      children: [
                        if (_string(plan, 'status') == 'InProgress')
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () =>
                                      _updateAuditPlanStatus(plan, 'Completed'),
                            child: const Text('Mark complete'),
                          ),
                        if (_string(plan, 'status') == 'Completed')
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => _signOffAuditPlan(plan),
                            child: const Text('Independent sign-off'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    ),
  );

  Widget _auditFindingForm() => Card(
    child: ExpansionTile(
      leading: const Icon(Icons.report_outlined, color: indigo),
      title: const Text(
        'Findings and management actions',
        style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(
        MobileSpacing.fieldInset,
        0,
        MobileSpacing.fieldInset,
        MobileSpacing.md,
      ),
      children: [
        TextFormField(
          initialValue: _auditFindingTitle,
          decoration: const InputDecoration(labelText: 'Finding title'),
          onChanged: (value) => _auditFindingTitle = value,
        ),
        const SizedBox(height: MobileSpacing.xs),
        DropdownButtonFormField<String>(
          initialValue: _auditFindingPlanId,
          decoration: const InputDecoration(labelText: 'Audit plan'),
          items: [
            for (final plan in _auditPlans)
              if (_string(plan, 'id') case final String id)
                DropdownMenuItem(
                  value: id,
                  child: Text(_string(plan, 'title') ?? 'Audit plan'),
                ),
          ],
          onChanged: (value) => setState(() => _auditFindingPlanId = value),
        ),
        const SizedBox(height: MobileSpacing.xs),
        DropdownButtonFormField<String>(
          initialValue: _auditFindingSeverity,
          decoration: const InputDecoration(labelText: 'Severity'),
          items: const [
            DropdownMenuItem(value: 'Low', child: Text('Low')),
            DropdownMenuItem(value: 'Medium', child: Text('Medium')),
            DropdownMenuItem(value: 'High', child: Text('High')),
            DropdownMenuItem(value: 'Critical', child: Text('Critical')),
          ],
          onChanged: (value) => setState(() => _auditFindingSeverity = value),
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextFormField(
          initialValue: _auditFindingDescription,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Condition / finding detail',
            alignLabelWithHint: true,
          ),
          onChanged: (value) => _auditFindingDescription = value,
        ),
        const SizedBox(height: MobileSpacing.sm),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _saving ? null : _createAuditFinding,
            icon: const Icon(Icons.add),
            label: const Text('Record finding'),
          ),
        ),
        const SizedBox(height: MobileSpacing.sm),
        if (_auditFindings.isEmpty)
          const _FinanceEmpty(
            title: 'No findings',
            detail: 'Record audit issues and management actions here.',
          )
        else
          for (final finding in _auditFindings)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(MobileSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _string(finding, 'title') ?? 'Finding',
                      style: const TextStyle(
                        color: enamel,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: MobileSpacing.xxs),
                    Text(
                      '${_string(finding, 'severity') ?? 'Medium'} · '
                      '${_string(finding, 'status') ?? 'Open'}',
                      style: const TextStyle(color: MobilePalette.mutedText),
                    ),
                    const SizedBox(height: MobileSpacing.xxsPlus),
                    Text(_string(finding, 'description') ?? ''),
                    if (_string(finding, 'managementResponse')
                        case final String response when response.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(
                          top: MobileSpacing.xxsPlus,
                        ),
                        child: Text('Recorded response: $response'),
                      ),
                    const SizedBox(height: MobileSpacing.xs),
                    Wrap(
                      spacing: MobileSpacing.xs,
                      runSpacing: MobileSpacing.xs,
                      children: [
                        if (_string(finding, 'status') == 'Open')
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => _recordFindingResponse(
                                    finding,
                                    'ManagementResponse',
                                  ),
                            child: const Text('Record response'),
                          ),
                        if (_string(finding, 'status') == 'ManagementResponse')
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => _recordFindingResponse(
                                    finding,
                                    'Resolved',
                                  ),
                            child: const Text('Mark resolved'),
                          ),
                        if (_string(finding, 'status') == 'Resolved')
                          FilledButton(
                            onPressed: _saving
                                ? null
                                : () => _signOffAuditFinding(finding),
                            child: const Text('Independent sign-off'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    ),
  );

  Widget _auditEvidenceForm() => Card(
    child: ExpansionTile(
      leading: const Icon(Icons.attach_file_outlined, color: indigo),
      title: const Text(
        'Evidence register',
        style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(
        MobileSpacing.fieldInset,
        0,
        MobileSpacing.fieldInset,
        MobileSpacing.md,
      ),
      children: [
        TextFormField(
          initialValue: _auditEvidenceTitle,
          decoration: const InputDecoration(labelText: 'Evidence title'),
          onChanged: (value) => _auditEvidenceTitle = value,
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextFormField(
          initialValue: _auditEvidenceReference,
          decoration: const InputDecoration(
            labelText: 'Evidence reference (URL or document ID)',
          ),
          onChanged: (value) => _auditEvidenceReference = value,
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextFormField(
          initialValue: _auditEvidenceDescription,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Description'),
          onChanged: (value) => _auditEvidenceDescription = value,
        ),
        const SizedBox(height: MobileSpacing.sm),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _saving ? null : _createAuditEvidence,
            icon: const Icon(Icons.add_link_outlined),
            label: const Text('Link evidence'),
          ),
        ),
        const SizedBox(height: MobileSpacing.sm),
        if (_auditEvidence.isEmpty)
          const _FinanceEmpty(
            title: 'No evidence',
            detail: 'Link an approved document URL or reference.',
          )
        else
          for (final evidence in _auditEvidence)
            Card(
              child: ListTile(
                title: Text(
                  _string(evidence, 'title') ?? 'Evidence',
                  style: const TextStyle(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  '${_string(evidence, 'reference') ?? ''}'
                  '${(_string(evidence, 'description')?.isNotEmpty ?? false) ? '\n${_string(evidence, 'description')}' : ''}',
                ),
              ),
            ),
      ],
    ),
  );

  Widget _buildWorkflows() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: MobileSpacing.xxsPlus,
        runSpacing: MobileSpacing.xxs,
        children: [
          for (final section in const [
            ('ar', 'Accounts receivable'),
            ('ap', 'Accounts payable'),
            ('bank', 'Bank reconciliation'),
          ])
            ChoiceChip(
              label: Text(section.$2),
              selected: _workflowSection == section.$1,
              onSelected: _saving
                  ? null
                  : (selected) {
                      if (selected) {
                        setState(() => _workflowSection = section.$1);
                      }
                    },
            ),
        ],
      ),
      const SizedBox(height: MobileSpacing.sm),
      if (_workflowSection == 'ar') _buildArWorkflows(),
      if (_workflowSection == 'ap') _buildApWorkflows(),
      if (_workflowSection == 'bank') _buildBankWorkflows(),
    ],
  );

  Widget _buildArWorkflows() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _buildWorkflowInvoiceForm(isAr: true),
      const SizedBox(height: MobileSpacing.fieldInset),
      Text(
        'Customer invoices',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_arInvoices.isEmpty)
        const _FinanceEmpty(
          title: 'No AR invoices',
          detail: 'Create a customer invoice to begin receivables tracking.',
        )
      else
        for (final invoice in _arInvoices) ...[
          _invoiceCard(invoice, isAr: true),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildApWorkflows() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _buildWorkflowInvoiceForm(isAr: false),
      const SizedBox(height: MobileSpacing.fieldInset),
      Text(
        'Supplier invoices',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_apInvoices.isEmpty)
        const _FinanceEmpty(
          title: 'No AP invoices',
          detail: 'Create a supplier invoice to begin payable tracking.',
        )
      else
        for (final invoice in _apInvoices) ...[
          _invoiceCard(invoice, isAr: false),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildWorkflowInvoiceForm({required bool isAr}) {
    final partyOptions = isAr ? _customers : _suppliers;
    final payableOrReceivable = isAr ? 'Receivable account' : 'Payable account';
    final operationLabel = isAr ? 'Revenue account' : 'Expense account';
    return Card(
      child: ExpansionTile(
        leading: Icon(
          isAr ? Icons.call_received_outlined : Icons.call_made_outlined,
          color: indigo,
        ),
        title: Text(
          isAr ? 'Create AR invoice' : 'Create AP invoice',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.fieldInset,
          0,
          MobileSpacing.fieldInset,
          MobileSpacing.md,
        ),
        children: [
          DropdownButtonFormField<String>(
            initialValue: _workflowPartyId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: isAr ? 'Customer' : 'Supplier',
            ),
            items: [
              for (final party in partyOptions)
                if (_string(party, 'id') case final String id)
                  DropdownMenuItem(
                    value: id,
                    child: Text(
                      isAr
                          ? '${_string(party, 'firstName') ?? ''} ${_string(party, 'lastName') ?? ''}'
                                .trim()
                          : _string(party, 'name') ?? 'Supplier',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _workflowPartyId = value),
          ),
          const SizedBox(height: MobileSpacing.xs),
          TextFormField(
            initialValue: _invoiceNumber,
            decoration: const InputDecoration(labelText: 'Invoice number'),
            onChanged: (value) => _invoiceNumber = value,
          ),
          const SizedBox(height: MobileSpacing.xs),
          DropdownButtonFormField<String>(
            initialValue: _invoiceCurrency.isEmpty
                ? _baseCurrencyCode
                : _invoiceCurrency,
            decoration: const InputDecoration(labelText: 'Currency'),
            items: [
              for (final currency in _currencies)
                if (_string(currency, 'code') case final String code)
                  DropdownMenuItem(value: code, child: Text(code)),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _invoiceCurrency = value ?? ''),
          ),
          const SizedBox(height: MobileSpacing.xs),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  initialValue: _invoiceSubtotal,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Subtotal'),
                  onChanged: (value) => _invoiceSubtotal = value,
                ),
              ),
              const SizedBox(width: MobileSpacing.xs),
              Expanded(
                child: TextFormField(
                  initialValue: _invoiceTax,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Tax'),
                  onChanged: (value) => _invoiceTax = value,
                ),
              ),
            ],
          ),
          const SizedBox(height: MobileSpacing.xs),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _saving ? null : _selectWorkflowInvoiceDate,
                  child: Text('Invoice · $_invoiceDate'),
                ),
              ),
              const SizedBox(width: MobileSpacing.xs),
              Expanded(
                child: OutlinedButton(
                  onPressed: _saving ? null : _selectWorkflowDueDate,
                  child: Text(
                    _invoiceDueDate.isEmpty
                        ? 'Due date'
                        : 'Due · $_invoiceDueDate',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: MobileSpacing.xs),
          DropdownButtonFormField<String>(
            initialValue: _invoiceReceivableOrPayableAccountId,
            isExpanded: true,
            decoration: InputDecoration(labelText: payableOrReceivable),
            items: [
              for (final account in _accounts)
                if (_string(account, 'accountType') ==
                        (isAr ? 'Asset' : 'Liability') &&
                    account['isActive'] == true &&
                    (_string(account, 'venueId') == null ||
                        _string(account, 'venueId')!.isEmpty))
                  if (_string(account, 'id') case final String id)
                    DropdownMenuItem(
                      value: id,
                      child: Text(
                        '${_string(account, 'code') ?? ''} — ${_string(account, 'name') ?? 'Account'}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(
                    () => _invoiceReceivableOrPayableAccountId = value,
                  ),
          ),
          const SizedBox(height: MobileSpacing.xs),
          DropdownButtonFormField<String>(
            initialValue: _invoiceOperationAccountId,
            isExpanded: true,
            decoration: InputDecoration(labelText: operationLabel),
            items: [
              for (final account in _accounts)
                if (_string(account, 'accountType') ==
                        (isAr ? 'Revenue' : 'Expense') &&
                    account['isActive'] == true)
                  if (_string(account, 'id') case final String id)
                    DropdownMenuItem(
                      value: id,
                      child: Text(
                        '${_string(account, 'code') ?? ''} — ${_string(account, 'name') ?? 'Account'}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _invoiceOperationAccountId = value),
          ),
          const SizedBox(height: MobileSpacing.xs),
          TextFormField(
            initialValue: _invoiceMemo,
            decoration: const InputDecoration(labelText: 'Memo'),
            onChanged: (value) => _invoiceMemo = value,
          ),
          const SizedBox(height: MobileSpacing.sm),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _saving ? null : _createWorkflowInvoice,
              icon: const Icon(Icons.save_outlined),
              label: Text(isAr ? 'Create AR invoice' : 'Create AP invoice'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _invoiceCard(Map<String, dynamic> invoice, {required bool isAr}) {
    final id = _string(invoice, 'id');
    final partyId = isAr
        ? _string(invoice, 'customerId')
        : _string(invoice, 'supplierId');
    final partyName = _workflowPartyName(isAr: isAr, partyId: partyId);
    final status = _string(invoice, 'status') ?? 'Unknown';
    final balance = _number(invoice['balance']) ?? 0;
    final total = _number(invoice['total']) ?? 0;
    final open =
        balance > 0 &&
        (status == 'Open' || status == 'Partial' || status == 'Draft');
    return Card(
      child: ExpansionTile(
        leading: Icon(
          status == 'Paid'
              ? Icons.check_circle_outline
              : isAr
              ? Icons.call_received_outlined
              : Icons.call_made_outlined,
          color: status == 'Paid' ? teal : indigo,
        ),
        title: Text(
          _string(invoice, 'invoiceNumber') ??
              (id == null ? 'Invoice' : id.substring(0, 8)),
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text('${partyName ?? 'Party unavailable'} · $status'),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _FinanceSummaryLine(
            label: 'Currency',
            value: _string(invoice, 'currencyCode') ?? 'Unavailable',
          ),
          _FinanceSummaryLine(
            label: 'Invoice date',
            value: _string(invoice, 'invoiceDate') ?? 'Unavailable',
          ),
          _FinanceSummaryLine(
            label: 'Due date',
            value: _string(invoice, 'dueDate') ?? 'Not set',
          ),
          _FinanceSummaryLine(
            label: 'Total',
            value:
                '${_string(invoice, 'currencyCode') ?? ''} ${total.toStringAsFixed(4)}',
          ),
          _FinanceSummaryLine(
            label: 'Balance',
            value:
                '${_string(invoice, 'currencyCode') ?? ''} ${balance.toStringAsFixed(4)}',
          ),
          if (open)
            OutlinedButton.icon(
              onPressed: _saving
                  ? null
                  : () => _settleWorkflowInvoice(invoice, isAr: isAr),
              icon: const Icon(Icons.payments_outlined),
              label: Text(isAr ? 'Receive payment' : 'Pay supplier'),
            ),
          if (!isAr && status == 'Draft')
            OutlinedButton.icon(
              onPressed: _saving
                  ? null
                  : () => _runAction(
                      () => hospitalityApi.postJson(
                        'finance/ap/invoices/$id/post',
                        principal: ApiPrincipal.tenant,
                        tenant: widget.session.tenant,
                        body: const {},
                      ),
                      'Draft AP invoice posted.',
                    ),
              icon: const Icon(Icons.publish_outlined),
              label: const Text('Post draft'),
            ),
        ],
      ),
    );
  }

  String? _workflowPartyName({required bool isAr, required String? partyId}) {
    if (partyId == null) return null;
    for (final party in isAr ? _customers : _suppliers) {
      if (_string(party, 'id') == partyId) {
        if (isAr) {
          final name =
              '${_string(party, 'firstName') ?? ''} ${_string(party, 'lastName') ?? ''}'
                  .trim();
          return name.isEmpty ? 'Customer' : name;
        }
        return _string(party, 'name') ?? 'Supplier';
      }
    }
    return null;
  }

  Widget _buildBankWorkflows() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Card(
        child: ExpansionTile(
          leading: const Icon(Icons.account_balance_outlined, color: indigo),
          title: const Text(
            'Create bank account',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(
            MobileSpacing.fieldInset,
            0,
            MobileSpacing.fieldInset,
            MobileSpacing.md,
          ),
          children: [
            TextFormField(
              initialValue: _bankAccountName,
              decoration: const InputDecoration(labelText: 'Bank account name'),
              onChanged: (value) => _bankAccountName = value,
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextFormField(
              initialValue: _bankAccountNumber,
              decoration: const InputDecoration(
                labelText: 'Account number mask',
              ),
              onChanged: (value) => _bankAccountNumber = value,
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _bankGlAccountId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'GL account'),
              items: [
                for (final account in _accounts)
                  if ((_string(account, 'accountType') == 'Asset') &&
                      account['isActive'] == true &&
                      (_string(account, 'venueId') == null ||
                          _string(account, 'venueId')!.isEmpty))
                    if (_string(account, 'id') case final String id)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          '${_string(account, 'code') ?? ''} — ${_string(account, 'name') ?? 'Account'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _bankGlAccountId = value),
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextFormField(
              initialValue: _bankOpeningBalance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Opening balance'),
              onChanged: (value) => _bankOpeningBalance = value,
            ),
            const SizedBox(height: MobileSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _createBankAccount,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Create bank account'),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      Card(
        child: ExpansionTile(
          leading: const Icon(Icons.receipt_long_outlined, color: indigo),
          title: const Text(
            'Create reconciliation',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(
            MobileSpacing.fieldInset,
            0,
            MobileSpacing.fieldInset,
            MobileSpacing.md,
          ),
          children: [
            DropdownButtonFormField<String>(
              initialValue: _bankReconciliationAccountId.isEmpty
                  ? null
                  : _bankReconciliationAccountId,
              decoration: const InputDecoration(labelText: 'Bank account'),
              items: [
                for (final account in _bankAccounts)
                  if (account['isActive'] == true)
                    if (_string(account, 'id') case final String id)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          '${_string(account, 'name') ?? 'Bank'} · ${_string(account, 'currencyCode') ?? ''}',
                        ),
                      ),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(
                      () => _bankReconciliationAccountId = value ?? '',
                    ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            OutlinedButton.icon(
              onPressed: _saving ? null : () => _selectBankDate(from: true),
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                _bankStatementFrom.isEmpty
                    ? 'Statement from'
                    : 'From · $_bankStatementFrom',
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            OutlinedButton.icon(
              onPressed: _saving ? null : () => _selectBankDate(from: false),
              icon: const Icon(Icons.event_outlined),
              label: Text(
                _bankStatementTo.isEmpty
                    ? 'Statement to'
                    : 'To · $_bankStatementTo',
              ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextFormField(
              initialValue: _bankOpeningStatementBalance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Opening statement balance',
              ),
              onChanged: (value) => _bankOpeningStatementBalance = value,
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextFormField(
              initialValue: _bankClosingStatementBalance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Closing statement balance',
              ),
              onChanged: (value) => _bankClosingStatementBalance = value,
            ),
            const SizedBox(height: MobileSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _createBankReconciliation,
                icon: const Icon(Icons.add),
                label: const Text('Create reconciliation'),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      Text(
        'Bank accounts',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_bankAccounts.isEmpty)
        const _FinanceEmpty(
          title: 'No bank accounts',
          detail: 'Create an active bank account before reconciliation.',
        )
      else
        for (final account in _bankAccounts) ...[
          Card(
            child: ListTile(
              title: Text(
                _string(account, 'name') ?? 'Bank account',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(account, 'currencyCode') ?? ''} · '
                '${account['isActive'] == true ? 'Active' : 'Inactive'}',
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      const SizedBox(height: MobileSpacing.xs),
      Text(
        'Reconciliations',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_bankReconciliations.isEmpty)
        const _FinanceEmpty(
          title: 'No bank reconciliations',
          detail: 'Create a statement reconciliation for a bank account.',
        )
      else
        for (final reconciliation in _bankReconciliations) ...[
          Card(
            child: ListTile(
              title: Text(
                '${_string(reconciliation, 'statementFrom') ?? ''} – '
                '${_string(reconciliation, 'statementTo') ?? ''}',
                style: const TextStyle(
                  color: enamel,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${_string(reconciliation, 'status') ?? 'Unknown'} · '
                'Opening ${reconciliation['openingBalance']} · '
                'Closing ${reconciliation['closingBalance']}',
              ),
            ),
          ),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _buildFxAndSettings() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Card(
        child: ExpansionTile(
          leading: const Icon(Icons.tune_outlined, color: indigo),
          title: const Text(
            'Tenant accounting settings',
            style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          initiallyExpanded: true,
          childrenPadding: const EdgeInsets.fromLTRB(
            MobileSpacing.fieldInset,
            0,
            MobileSpacing.fieldInset,
            MobileSpacing.md,
          ),
          children: [
            DropdownButtonFormField<String>(
              initialValue: _settingsBaseCurrency,
              decoration: const InputDecoration(labelText: 'Base currency'),
              items: [
                for (final currency in _currencies)
                  if (_string(currency, 'code') case final String code)
                    DropdownMenuItem(
                      value: code,
                      child: Text(
                        '$code — ${_string(currency, 'name') ?? code}',
                      ),
                    ),
              ],
              onChanged: _saving || _currentUserRole != 'Owner'
                  ? null
                  : (value) => setState(() => _settingsBaseCurrency = value),
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _settingsAccountingBasis,
              decoration: const InputDecoration(labelText: 'Accounting basis'),
              items: const [
                DropdownMenuItem(value: 'Accrual', child: Text('Accrual')),
                DropdownMenuItem(value: 'Cash', child: Text('Cash')),
              ],
              onChanged: _saving || _currentUserRole != 'Owner'
                  ? null
                  : (value) => setState(() => _settingsAccountingBasis = value),
            ),
            const SizedBox(height: MobileSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _settingsFiscalMonth,
                    decoration: const InputDecoration(
                      labelText: 'Fiscal start month',
                    ),
                    items: [
                      for (var month = 1; month <= 12; month++)
                        DropdownMenuItem(
                          value: month,
                          child: Text(_monthName(month)),
                        ),
                    ],
                    onChanged: _saving || _currentUserRole != 'Owner'
                        ? null
                        : (value) =>
                              setState(() => _settingsFiscalMonth = value),
                  ),
                ),
                const SizedBox(width: MobileSpacing.xs),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _settingsFiscalDay,
                    decoration: const InputDecoration(
                      labelText: 'Fiscal start day',
                    ),
                    items: [
                      for (var day = 1; day <= 31; day++)
                        DropdownMenuItem(value: day, child: Text('$day')),
                    ],
                    onChanged: _saving || _currentUserRole != 'Owner'
                        ? null
                        : (value) => setState(() => _settingsFiscalDay = value),
                  ),
                ),
              ],
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _settingsGainAccountId ?? '',
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Realized FX gain account',
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Not configured'),
                ),
                for (final account in _accounts)
                  if (_string(account, 'accountType') == 'Revenue' &&
                      account['isActive'] == true &&
                      (_string(account, 'venueId') == null ||
                          _string(account, 'venueId')!.isEmpty))
                    if (_string(account, 'id') case final String id)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          '${_string(account, 'code') ?? ''} — ${_string(account, 'name') ?? 'Account'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
              ],
              onChanged: _saving || _currentUserRole != 'Owner'
                  ? null
                  : (value) => setState(
                      () => _settingsGainAccountId =
                          value == null || value.isEmpty ? null : value,
                    ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _settingsLossAccountId ?? '',
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Realized FX loss account',
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Not configured'),
                ),
                for (final account in _accounts)
                  if (_string(account, 'accountType') == 'Expense' &&
                      account['isActive'] == true &&
                      (_string(account, 'venueId') == null ||
                          _string(account, 'venueId')!.isEmpty))
                    if (_string(account, 'id') case final String id)
                      DropdownMenuItem(
                        value: id,
                        child: Text(
                          '${_string(account, 'code') ?? ''} — ${_string(account, 'name') ?? 'Account'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
              ],
              onChanged: _saving || _currentUserRole != 'Owner'
                  ? null
                  : (value) => setState(
                      () => _settingsLossAccountId =
                          value == null || value.isEmpty ? null : value,
                    ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _settingsPoMode,
              decoration: const InputDecoration(
                labelText: 'PO receive → finance behavior',
              ),
              items: const [
                DropdownMenuItem(value: 'Manual', child: Text('Manual only')),
                DropdownMenuItem(
                  value: 'AutoDraftAp',
                  child: Text('Auto-create draft AP invoice'),
                ),
              ],
              onChanged: _saving || _currentUserRole != 'Owner'
                  ? null
                  : (value) => setState(() => _settingsPoMode = value),
            ),
            const SizedBox(height: MobileSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: _settingsPaymentMode,
              decoration: const InputDecoration(
                labelText: 'Verified payment → finance behavior',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'AutoPost',
                  child: Text('Post automatically'),
                ),
                DropdownMenuItem(
                  value: 'DraftForReview',
                  child: Text('Create draft for Finance review'),
                ),
              ],
              onChanged: _saving || _currentUserRole != 'Owner'
                  ? null
                  : (value) => setState(() => _settingsPaymentMode = value),
            ),
            if (_currentUserRole != 'Owner')
              const Padding(
                padding: EdgeInsets.only(top: MobileSpacing.xs),
                child: Text(
                  'Only an Owner can change finance settings.',
                  style: TextStyle(color: MobilePalette.mutedText),
                ),
              ),
            if (_currentUserRole == 'Owner') ...[
              const SizedBox(height: MobileSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _saveFinanceSettings,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save finance settings'),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(MobileSpacing.fieldInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Propose effective-dated FX rate',
                style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: MobileSpacing.xxs),
              Text(
                'Source currency per 1 unit converted to '
                '${_baseCurrencyCode ?? 'the tenant base currency'}.',
                style: const TextStyle(color: MobilePalette.mutedText),
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              DropdownButtonFormField<String>(
                initialValue: _fxSourceCurrency.isEmpty
                    ? null
                    : _fxSourceCurrency,
                decoration: const InputDecoration(labelText: 'Source currency'),
                isExpanded: true,
                items: [
                  for (final currency in _currencies)
                    if (_string(currency, 'code') case final String code
                        when code != _baseCurrencyCode)
                      DropdownMenuItem(
                        value: code,
                        child: Text(
                          '$code — ${_string(currency, 'name') ?? code}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                ],
                onChanged: _saving
                    ? null
                    : (value) =>
                          setState(() => _fxSourceCurrency = value ?? ''),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                initialValue: _fxRate,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Rate to ${_baseCurrencyCode ?? 'base'}',
                  hintText: 'Up to eight decimal places',
                ),
                onChanged: (value) => _fxRate = value,
              ),
              const SizedBox(height: MobileSpacing.xs),
              OutlinedButton.icon(
                onPressed: _saving ? null : _selectFxEffectiveDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text('Effective · $_fxEffectiveDate'),
              ),
              const SizedBox(height: MobileSpacing.xs),
              TextFormField(
                initialValue: _fxRateSource,
                decoration: const InputDecoration(labelText: 'Rate source'),
                onChanged: (value) => _fxRateSource = value,
              ),
              const SizedBox(height: MobileSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _createExchangeRate,
                  icon: const Icon(Icons.approval_outlined),
                  label: const Text('Submit for review'),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      Text(
        'Exchange rates',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_exchangeRates.isEmpty)
        const _FinanceEmpty(
          title: 'No FX rates',
          detail:
              'Submit a rate for review when a foreign-currency workflow needs it.',
        )
      else
        for (final rate in _exchangeRates) ...[
          _exchangeRateCard(rate),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _exchangeRateCard(Map<String, dynamic> rate) {
    final status = _string(rate, 'status') ?? 'Unknown';
    final source = _string(rate, 'sourceCurrencyCode') ?? '';
    final target =
        _string(rate, 'targetCurrencyCode') ?? _baseCurrencyCode ?? '';
    final rawRate = rate['rate'];
    final value = rawRate is num
        ? rawRate.toString()
        : rawRate?.toString() ?? 'Unavailable';
    return Card(
      child: ExpansionTile(
        leading: Icon(
          status == 'Approved'
              ? Icons.check_circle_outline
              : status == 'Rejected'
              ? Icons.cancel_outlined
              : Icons.schedule_outlined,
          color: status == 'Approved' ? teal : indigo,
        ),
        title: Text(
          '$source/$target · $value',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${_string(rate, 'effectiveFrom') ?? 'Effective date unavailable'} · $status',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _FinanceSummaryLine(
            label: 'Source',
            value: _string(rate, 'rateSource') ?? 'Unavailable',
          ),
          if (_string(rate, 'reviewNote') case final String note
              when note.isNotEmpty)
            _FinanceSummaryLine(label: 'Review note', value: note),
          if (status == 'Draft')
            Wrap(
              spacing: MobileSpacing.xs,
              children: [
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _reviewExchangeRate(rate, approve: true),
                  child: const Text('Approve'),
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _reviewExchangeRate(rate, approve: false),
                  child: const Text('Reject'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildPeriods() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Accounting periods are tenant-wide and non-overlapping.',
        style: TextStyle(color: MobilePalette.mutedText),
      ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(MobileSpacing.fieldInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Create accounting period',
                style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: MobileSpacing.buttonVertical),
              OutlinedButton.icon(
                onPressed: _saving
                    ? null
                    : () => _selectPeriodDate(start: true),
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  _periodStart.isEmpty
                      ? 'Choose period start'
                      : 'Period start · $_periodStart',
                ),
              ),
              const SizedBox(height: MobileSpacing.xs),
              OutlinedButton.icon(
                onPressed: _saving
                    ? null
                    : () => _selectPeriodDate(start: false),
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  _periodEnd.isEmpty
                      ? 'Choose period end'
                      : 'Period end · $_periodEnd',
                ),
              ),
              const SizedBox(height: MobileSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed:
                      _saving || _periodStart.isEmpty || _periodEnd.isEmpty
                      ? null
                      : _createPeriod,
                  icon: const Icon(Icons.add),
                  label: const Text('Create period'),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: MobileSpacing.fieldInset),
      Text(
        'Accounting periods',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      if (_periods.isEmpty)
        const _FinanceEmpty(
          title: 'No accounting periods',
          detail:
              'Create the tenant reporting calendar before posting journals.',
        )
      else
        for (final period in _periods) ...[
          _periodCard(period),
          const SizedBox(height: MobileSpacing.xs),
        ],
    ],
  );

  Widget _periodCard(Map<String, dynamic> period) {
    final id = _string(period, 'id');
    final status = _string(period, 'status') ?? 'Unknown';
    final canReviewClose = status == 'Open' || status == 'SoftClosed';
    final canReopen = status == 'Closed' || status == 'Locked';
    final start = _string(period, 'periodStart') ?? 'Start unavailable';
    final end = _string(period, 'periodEnd') ?? 'End unavailable';
    return Card(
      child: ExpansionTile(
        onExpansionChanged: (expanded) {
          if (expanded && canReviewClose && id != null) {
            _loadPeriodChecklist(id);
          }
        },
        leading: Icon(
          status == 'Locked'
              ? Icons.lock_outline
              : Icons.event_available_outlined,
          color: status == 'Open' ? teal : indigo,
        ),
        title: Text(
          '$start – $end',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          'Tenant-wide · $status'
          '${_string(period, 'reopenedAt') == null ? '' : ' · Reopened ${_string(period, 'reopenedAt')}'}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          if (_string(period, 'reopenedAt') != null)
            _FinanceSummaryLine(
              label: 'Last reopened',
              value:
                  '${_string(period, 'reopenedAt')} · '
                  '${_string(period, 'lastReopenReason') ?? 'Reason unavailable'}',
            ),
          if (canReviewClose) ...[
            if (id != null) _periodChecklist(period),
            const SizedBox(height: MobileSpacing.xs),
            _periodProposalActions(period, proposalType: 'PeriodClose'),
          ],
          if (canReopen && _currentUserRole == 'Owner') ...[
            if (status == 'Closed')
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : () => _lockPeriod(period),
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Lock period'),
                ),
              ),
            _periodProposalActions(period, proposalType: 'PeriodReopen'),
          ],
        ],
      ),
    );
  }

  Widget _periodChecklist(Map<String, dynamic> period) {
    final id = _string(period, 'id');
    if (id == null) return const SizedBox.shrink();
    if (_periodChecklistLoading.contains(id)) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: MobileSpacing.buttonVertical),
        child: LinearProgressIndicator(),
      );
    }
    if (_periodChecklistErrors[id] case final String error) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FinanceBanner(
            message: 'Close checklist failed: $error',
            error: true,
          ),
          OutlinedButton.icon(
            onPressed: _saving
                ? null
                : () => _loadPeriodChecklist(id, refresh: true),
            icon: const Icon(Icons.refresh),
            label: const Text('Retry checklist'),
          ),
        ],
      );
    }
    final checklist = _periodChecklists[id];
    if (checklist == null) {
      return OutlinedButton.icon(
        onPressed: _saving
            ? null
            : () => _loadPeriodChecklist(id, refresh: true),
        icon: const Icon(Icons.fact_check_outlined),
        label: const Text('Check close readiness'),
      );
    }
    final canClose = checklist['canClose'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Close checklist',
                style: TextStyle(color: enamel, fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              tooltip: 'Refresh close checklist',
              onPressed: _saving
                  ? null
                  : () => _loadPeriodChecklist(id, refresh: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        _FinanceSummaryLine(
          label: 'Draft journals',
          value: '${_integer(checklist, 'draftJournalCount') ?? 0}',
        ),
        _FinanceSummaryLine(
          label: 'Pending postings',
          value: '${_integer(checklist, 'pendingPostingCount') ?? 0}',
        ),
        _FinanceSummaryLine(
          label: 'Invoice matches',
          value:
              '${_integer(checklist, 'unresolvedInvoiceMatchCount') ?? 0} unresolved',
        ),
        _FinanceSummaryLine(
          label: 'Bank reconciliations',
          value:
              '${_integer(checklist, 'unfinishedBankReconciliationCount') ?? 0} unfinished',
        ),
        _FinanceSummaryLine(
          label: 'Payment runs',
          value:
              '${_integer(checklist, 'pendingPaymentRunCount') ?? 0} pending',
        ),
        _FinanceSummaryLine(
          label: 'Approvals',
          value: '${_integer(checklist, 'pendingApprovalCount') ?? 0} pending',
        ),
        _FinanceSummaryLine(
          label: 'Required reconciliations',
          value:
              '${_integer(checklist, 'unfinishedRequiredReconciliationCount') ?? 0} incomplete',
        ),
        const SizedBox(height: MobileSpacing.xxs),
        Text(
          canClose
              ? 'All close checks passed.'
              : 'Resolve the listed blockers before requesting close approval.',
          style: TextStyle(
            color: canClose
                ? MobilePalette.successText
                : MobilePalette.warningText,
          ),
        ),
      ],
    );
  }

  Widget _periodProposalActions(
    Map<String, dynamic> period, {
    required String proposalType,
  }) {
    final periodId = _string(period, 'id');
    if (periodId == null) return const SizedBox.shrink();
    final matching = _periodProposals(period, proposalType)
      ..sort((first, second) {
        final firstCreated = DateTime.tryParse(
          _string(first, 'createdAt') ?? '',
        );
        final secondCreated = DateTime.tryParse(
          _string(second, 'createdAt') ?? '',
        );
        if (firstCreated == null || secondCreated == null) return 0;
        return secondCreated.compareTo(firstCreated);
      });
    final open = matching.where(_proposalIsOpen).toList();
    if (_proposalsLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: MobileSpacing.xs),
        child: LinearProgressIndicator(),
      );
    }
    if (_proposalError != null) {
      return OutlinedButton.icon(
        onPressed: _saving ? null : _loadProposals,
        icon: const Icon(Icons.refresh),
        label: const Text('Retry approval data'),
      );
    }
    if (open.isEmpty) {
      final expired =
          matching.isNotEmpty &&
          _string(matching.first, 'status') == 'PendingApproval' &&
          _proposalExpired(matching.first);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (expired)
            const Text(
              'The previous proposal expired. Submit a new one to continue.',
              style: TextStyle(color: MobilePalette.warningText),
            ),
          if (proposalType == 'PeriodClose')
            _buildPeriodCloseRequest(period)
          else
            _buildPeriodReopenRequest(period),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final proposal in open) ...[
          Text(
            '${proposalType == 'PeriodClose' ? 'Close' : 'Reopen'} approval · '
            '${_string(proposal, 'status') ?? 'Unknown'}',
            style: const TextStyle(color: MobilePalette.strongText),
          ),
          const SizedBox(height: MobileSpacing.xxs),
          if (_string(proposal, 'status') == 'PendingApproval')
            if (_string(proposal, 'preparedByUserId') == _currentUserId)
              const Text(
                'Prepared by you. Another user must approve this proposal.',
                style: TextStyle(color: MobilePalette.warningText),
              )
            else
              Wrap(
                spacing: MobileSpacing.xs,
                children: [
                  OutlinedButton(
                    onPressed: _saving || _currentUserId == null
                        ? null
                        : () => _decideProposal(proposal, approve: true),
                    child: const Text('Approve'),
                  ),
                  TextButton(
                    onPressed: _saving || _currentUserId == null
                        ? null
                        : () => _decideProposal(proposal, approve: false),
                    child: const Text('Reject'),
                  ),
                ],
              )
          else if (_string(proposal, 'status') == 'Approved')
            if (_string(proposal, 'preparedByUserId') == _currentUserId)
              const Text(
                'The preparer cannot execute this action. A third, separate user must proceed.',
                style: TextStyle(color: MobilePalette.warningText),
              )
            else
              OutlinedButton.icon(
                onPressed: _saving || _currentUserId == null
                    ? null
                    : () => _executePeriodProposal(period, proposal),
                icon: const Icon(Icons.verified_outlined),
                label: Text(
                  proposalType == 'PeriodClose'
                      ? 'Validate and close'
                      : 'Validate and reopen',
                ),
              ),
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }

  Widget _buildPeriodCloseRequest(Map<String, dynamic> period) {
    final periodId = _string(period, 'id');
    final checklist = periodId == null ? null : _periodChecklists[periodId];
    if (periodId == null ||
        _periodChecklistLoading.contains(periodId) ||
        _periodChecklistErrors.containsKey(periodId)) {
      return const SizedBox.shrink();
    }
    if (checklist == null) {
      return OutlinedButton.icon(
        onPressed: _saving
            ? null
            : () => _loadPeriodChecklist(periodId, refresh: true),
        icon: const Icon(Icons.fact_check_outlined),
        label: const Text('Check close readiness'),
      );
    }
    if (checklist['canClose'] != true) {
      return const Text(
        'Close approval is unavailable until every checklist blocker is resolved.',
        style: TextStyle(color: MobilePalette.warningText),
      );
    }
    return OutlinedButton.icon(
      onPressed: _saving || _currentUserId == null
          ? null
          : () => _createPeriodProposal(period, proposalType: 'PeriodClose'),
      icon: const Icon(Icons.approval_outlined),
      label: const Text('Request close approval'),
    );
  }

  Widget _buildPeriodReopenRequest(Map<String, dynamic> period) {
    final periodId = _string(period, 'id');
    if (_currentUserRole != 'Owner' || periodId == null) {
      return const SizedBox.shrink();
    }
    if (_reopeningPeriodId != periodId) {
      return OutlinedButton.icon(
        onPressed: _saving
            ? null
            : () => setState(() {
                _reopeningPeriodId = periodId;
                _reopenReason = '';
              }),
        icon: const Icon(Icons.lock_open_outlined),
        label: const Text('Request reopening'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          maxLength: 500,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Reason for reopening',
            alignLabelWithHint: true,
          ),
          onChanged: (value) => setState(() => _reopenReason = value),
        ),
        Wrap(
          spacing: MobileSpacing.xs,
          children: [
            FilledButton(
              onPressed: _saving || _reopenReason.trim().isEmpty
                  ? null
                  : () => _createPeriodProposal(
                      period,
                      proposalType: 'PeriodReopen',
                      reopenReason: _reopenReason,
                    ),
              child: const Text('Submit reopen proposal'),
            ),
            TextButton(
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _reopeningPeriodId = null;
                      _reopenReason = '';
                    }),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _draftProposalActions(Map<String, dynamic> journal) {
    final matching = _proposalsForJournal(journal)
      ..sort((first, second) {
        final firstCreated = DateTime.tryParse(
          _string(first, 'createdAt') ?? '',
        );
        final secondCreated = DateTime.tryParse(
          _string(second, 'createdAt') ?? '',
        );
        if (firstCreated == null || secondCreated == null) return 0;
        return secondCreated.compareTo(firstCreated);
      });
    final open = matching.where(_proposalIsOpen).toList();
    if (open.isEmpty) {
      final latestStatus = matching.isEmpty
          ? null
          : _string(matching.first, 'status');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (latestStatus == 'PendingApproval' &&
              _proposalExpired(matching.first))
            const Text(
              'The previous approval proposal expired. Submit a new one to continue.',
              style: TextStyle(color: MobilePalette.warningText),
            ),
          if (_proposalsLoading)
            const LinearProgressIndicator()
          else if (_proposalError != null)
            OutlinedButton.icon(
              onPressed: _saving ? null : _loadProposals,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry approval data'),
            )
          else
            OutlinedButton.icon(
              onPressed: _saving
                  ? null
                  : () => _createManualJournalProposal(journal),
              icon: const Icon(Icons.approval_outlined),
              label: const Text('Submit for approval'),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final proposal in open) ...[
          Text(
            'Approval status: ${_string(proposal, 'status') ?? 'Unknown'}',
            style: const TextStyle(color: MobilePalette.strongText),
          ),
          const SizedBox(height: MobileSpacing.xxs),
          if (_string(proposal, 'status') == 'PendingApproval') ...[
            if (_string(proposal, 'preparedByUserId') == _currentUserId)
              const Text(
                'Prepared by you. Another manager must approve this proposal.',
                style: TextStyle(color: MobilePalette.warningText),
              )
            else
              Wrap(
                spacing: MobileSpacing.xs,
                children: [
                  OutlinedButton(
                    onPressed: _saving || _currentUserId == null
                        ? null
                        : () => _decideProposal(proposal, approve: true),
                    child: const Text('Approve'),
                  ),
                  TextButton(
                    onPressed: _saving || _currentUserId == null
                        ? null
                        : () => _decideProposal(proposal, approve: false),
                    child: const Text('Reject'),
                  ),
                ],
              ),
          ] else if (_string(proposal, 'status') == 'Approved') ...[
            if (_string(proposal, 'preparedByUserId') == _currentUserId)
              const Text(
                'The preparer cannot post this journal. A third, separate user must execute it.',
                style: TextStyle(color: MobilePalette.warningText),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Posting must be executed by a user different from both the preparer and approver.',
                    style: TextStyle(color: MobilePalette.mutedText),
                  ),
                  OutlinedButton.icon(
                    onPressed: _saving || _currentUserId == null
                        ? null
                        : () => _postApprovedJournal(journal, proposal),
                    icon: const Icon(Icons.publish_outlined),
                    label: const Text('Validate and post'),
                  ),
                ],
              ),
          ],
          const SizedBox(height: MobileSpacing.xs),
        ],
      ],
    );
  }

  Widget _buildJournalLine(int index) {
    final line = _lines[index];
    return Card(
      color: MobilePalette.neutralSurfaceSubtle,
      child: Padding(
        padding: const EdgeInsets.all(MobileSpacing.sm),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Line ${index + 1}',
                    style: const TextStyle(
                      color: enamel,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove line',
                  onPressed: _saving || _lines.length <= 2
                      ? null
                      : () => _removeLine(index),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            DropdownButtonFormField<String>(
              initialValue: line.accountId.isEmpty ? null : line.accountId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Account'),
              items: [
                for (final account in _activeAccounts)
                  if (_string(account, 'id') case final String id)
                    DropdownMenuItem(
                      value: id,
                      child: Text(
                        '${_string(account, 'code') ?? ''} — ${_string(account, 'name') ?? 'Account'}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged: _saving
                  ? null
                  : (value) => _updateLine(
                      index,
                      line.copyWith(accountId: value ?? ''),
                    ),
            ),
            const SizedBox(height: MobileSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('debit-${line.id}'),
                    initialValue: line.debit,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Debit'),
                    onChanged: _saving
                        ? null
                        : (value) =>
                              _updateLine(index, line.copyWith(debit: value)),
                  ),
                ),
                const SizedBox(width: MobileSpacing.xs),
                Expanded(
                  child: TextFormField(
                    key: ValueKey('credit-${line.id}'),
                    initialValue: line.credit,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Credit'),
                    onChanged: _saving
                        ? null
                        : (value) =>
                              _updateLine(index, line.copyWith(credit: value)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: MobileSpacing.xs),
            TextFormField(
              key: ValueKey('memo-${line.id}'),
              initialValue: line.memo,
              decoration: const InputDecoration(labelText: 'Memo'),
              onChanged: _saving
                  ? null
                  : (value) => _updateLine(index, line.copyWith(memo: value)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJournalList() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Journal entries',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: enamel,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      TextField(
        onChanged: (value) => setState(() => _search = value),
        decoration: const InputDecoration(
          labelText: 'Search current page',
          prefixIcon: Icon(Icons.search),
        ),
      ),
      const SizedBox(height: MobileSpacing.xs),
      DropdownButtonFormField<String>(
        initialValue: _statusFilter,
        decoration: const InputDecoration(labelText: 'Status'),
        items: const [
          DropdownMenuItem(value: 'All', child: Text('All statuses')),
          DropdownMenuItem(value: 'Draft', child: Text('Draft')),
          DropdownMenuItem(value: 'Posted', child: Text('Posted')),
        ],
        onChanged: (value) => setState(() => _statusFilter = value ?? 'All'),
      ),
      const SizedBox(height: MobileSpacing.buttonVertical),
      if (_journals.isEmpty)
        const _FinanceEmpty(
          title: 'No journal entries',
          detail:
              'Create a balanced draft once an open accounting period and chart of accounts are configured.',
        )
      else if (_visibleJournals.isEmpty)
        const _FinanceEmpty(
          title: 'No matching journals',
          detail: 'Change the search or status filter.',
        )
      else
        for (final journal in _visibleJournals) ...[
          _journalCard(journal),
          const SizedBox(height: MobileSpacing.xs),
        ],
      if (_totalPages > 1)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Page $_page of $_totalPages'),
            Row(
              children: [
                OutlinedButton(
                  onPressed: _saving || _loading || _page <= 1
                      ? null
                      : () => _load(requestedPage: _page - 1),
                  child: const Text('Previous'),
                ),
                const SizedBox(width: MobileSpacing.xs),
                OutlinedButton(
                  onPressed: _saving || _loading || _page >= _totalPages
                      ? null
                      : () => _load(requestedPage: _page + 1),
                  child: const Text('Next'),
                ),
              ],
            ),
          ],
        ),
    ],
  );

  Widget _journalCard(Map<String, dynamic> journal) {
    final status = _string(journal, 'status') ?? 'Unknown';
    final id = _string(journal, 'id');
    final isReversal = journal['reversalOfId'] != null;
    return Card(
      child: ExpansionTile(
        leading: Icon(
          status == 'Posted' ? Icons.fact_check_outlined : Icons.edit_note,
          color: status == 'Posted' ? teal : indigo,
        ),
        title: Text(
          _string(journal, 'description') ??
              _string(journal, 'sourceType') ??
              'Journal entry',
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${_string(journal, 'journalDate') ?? 'Date unavailable'} · '
          '$status · ${_string(journal, 'currencyCode') ?? _baseCurrencyCode ?? 'Currency unavailable'}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          MobileSpacing.md,
          0,
          MobileSpacing.md,
          MobileSpacing.fieldInset,
        ),
        children: [
          _FinanceSummaryLine(
            label: 'Source',
            value: _string(journal, 'sourceType') ?? 'Manual',
          ),
          if (isReversal)
            const _FinanceSummaryLine(label: 'Entry type', value: 'Reversal'),
          Wrap(
            spacing: MobileSpacing.xs,
            runSpacing: MobileSpacing.xxsPlus,
            children: [
              OutlinedButton(
                onPressed: _saving ? null : () => _openDetails(journal),
                child: const Text('View lines'),
              ),
              if (status == 'Draft')
                TextButton(
                  onPressed:
                      _saving ||
                          _proposalsLoading ||
                          _proposalError != null ||
                          _journalHasOpenProposal(journal)
                      ? null
                      : () => _deleteDraft(journal),
                  child: const Text('Delete draft'),
                ),
              if (status == 'Draft') _draftProposalActions(journal),
              if (status == 'Posted' && !isReversal)
                OutlinedButton(
                  onPressed: _saving ? null : () => _reverseJournal(journal),
                  child: const Text('Reverse'),
                ),
            ],
          ),
          if (id != null)
            const Padding(
              padding: EdgeInsets.only(top: MobileSpacing.xxsPlus),
              child: Text(
                'Journal actions are tenant-scoped and the accounting API enforces role and period rules.',
                style: TextStyle(
                  color: MobilePalette.mutedText,
                  fontSize: MobileTypography.bodySmall,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WorkflowSettlementDialog extends StatefulWidget {
  const _WorkflowSettlementDialog({
    required this.bankAccounts,
    required this.amountController,
    required this.transactionDate,
    required this.currencyCode,
  });

  final List<Map<String, dynamic>> bankAccounts;
  final TextEditingController amountController;
  final String transactionDate;
  final String? currencyCode;

  @override
  State<_WorkflowSettlementDialog> createState() =>
      _WorkflowSettlementDialogState();
}

class _WorkflowSettlementDialogState extends State<_WorkflowSettlementDialog> {
  String? _bankAccountId;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Settle invoice'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _bankAccountId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Bank account'),
          items: [
            for (final account in widget.bankAccounts)
              if (_string(account, 'id') case final String id)
                DropdownMenuItem(
                  value: id,
                  child: Text(
                    '${_string(account, 'name') ?? 'Bank'} · '
                    '${_string(account, 'currencyCode') ?? ''}',
                  ),
                ),
          ],
          onChanged: (value) => setState(() => _bankAccountId = value),
        ),
        const SizedBox(height: MobileSpacing.xs),
        TextField(
          controller: widget.amountController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Amount · ${widget.currencyCode ?? ''}',
          ),
        ),
        const SizedBox(height: MobileSpacing.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Transaction date · ${widget.transactionDate}',
            style: const TextStyle(color: MobilePalette.mutedText),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed:
            _bankAccountId == null ||
                (double.tryParse(widget.amountController.text) ?? 0) <= 0
            ? null
            : () => Navigator.pop(context, _bankAccountId),
        child: const Text('Post settlement'),
      ),
    ],
  );
}

class _JournalLineEditor {
  const _JournalLineEditor({
    required this.id,
    this.accountId = '',
    this.debit = '',
    this.credit = '',
    this.memo = '',
  });

  final int id;
  final String accountId;
  final String debit;
  final String credit;
  final String memo;

  _JournalLineEditor copyWith({
    String? accountId,
    String? debit,
    String? credit,
    String? memo,
  }) => _JournalLineEditor(
    id: id,
    accountId: accountId ?? this.accountId,
    debit: debit ?? this.debit,
    credit: credit ?? this.credit,
    memo: memo ?? this.memo,
  );
}

class _JournalReversalInput {
  const _JournalReversalInput({required this.date, required this.reason});

  final String date;
  final String reason;
}

class _JournalDetailSheet extends StatefulWidget {
  const _JournalDetailSheet({
    required this.session,
    required this.journalId,
    required this.currency,
  });

  final MobileSession session;
  final String journalId;
  final String? currency;

  @override
  State<_JournalDetailSheet> createState() => _JournalDetailSheetState();
}

class _JournalDetailSheetState extends State<_JournalDetailSheet> {
  late final Future<dynamic> _journal;

  @override
  void initState() {
    super.initState();
    _journal = hospitalityApi.getJson(
      'finance/journals/${widget.journalId}',
      principal: ApiPrincipal.tenant,
      tenant: widget.session.tenant,
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        MobileSpacing.md,
        MobileSpacing.xs,
        MobileSpacing.md,
        MobileSpacing.lg,
      ),
      child: FutureBuilder<dynamic>(
        future: _journal,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SizedBox(
              height: MobileLayout.detailPlaceholderHeight,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError) {
            return SizedBox(
              height: MobileLayout.detailPlaceholderHeight,
              child: Center(
                child: Text(
                  'Could not load journal details: ${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          if (snapshot.data is! Map) {
            return const SizedBox(
              height: MobileLayout.detailPlaceholderHeight,
              child: Center(child: Text('Journal details are invalid.')),
            );
          }
          final journal = Map<String, dynamic>.from(snapshot.data as Map);
          final rawLines = journal['lines'];
          if (rawLines is! List) {
            return const SizedBox(
              height: MobileLayout.detailPlaceholderHeight,
              child: Center(
                child: Text('Journal detail response did not include lines.'),
              ),
            );
          }
          final lines = rawLines
              .whereType<Map>()
              .map((line) => Map<String, dynamic>.from(line))
              .toList();
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.82,
            child: ListView(
              children: [
                Text(
                  'Journal details',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: enamel,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: MobileSpacing.buttonVertical),
                _FinanceSummaryLine(
                  label: 'Date',
                  value: _string(journal, 'journalDate') ?? 'Unavailable',
                ),
                _FinanceSummaryLine(
                  label: 'Description',
                  value:
                      _string(journal, 'description') ??
                      _string(journal, 'sourceType') ??
                      'Journal entry',
                ),
                _FinanceSummaryLine(
                  label: 'Status',
                  value: _string(journal, 'status') ?? 'Unknown',
                ),
                _FinanceSummaryLine(
                  label: 'Currency',
                  value:
                      _string(journal, 'currencyCode') ??
                      widget.currency ??
                      'Not available',
                ),
                const SizedBox(height: MobileSpacing.sm),
                for (var index = 0; index < lines.length; index++)
                  _JournalDetailLine(
                    index: index,
                    line: lines[index],
                    currency:
                        _string(journal, 'currencyCode') ?? widget.currency,
                  ),
                if (lines.isEmpty)
                  const _FinanceEmpty(
                    title: 'No journal lines',
                    detail: 'This journal contains no visible line items.',
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _JournalDetailLine extends StatelessWidget {
  const _JournalDetailLine({
    required this.index,
    required this.line,
    required this.currency,
  });

  final int index;
  final Map<String, dynamic> line;
  final String? currency;

  String _money(dynamic raw) {
    final value = raw is num ? raw.toDouble() : double.tryParse('$raw');
    return value == null
        ? 'Unavailable'
        : '${currency ?? 'Currency not set'} ${value.toStringAsFixed(4)}';
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Line ${index + 1} · ${_string(line, 'accountCode') ?? ''} '
            '${_string(line, 'accountName') ?? 'Account unavailable'}',
            style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: MobileSpacing.xxsPlus),
          _FinanceSummaryLine(label: 'Debit', value: _money(line['debit'])),
          _FinanceSummaryLine(label: 'Credit', value: _money(line['credit'])),
          if (_string(line, 'memo') case final String memo when memo.isNotEmpty)
            _FinanceSummaryLine(label: 'Memo', value: memo),
          if (line['transactionAmount'] is num)
            _FinanceSummaryLine(
              label: 'Transaction amount',
              value:
                  '${_string(line, 'transactionCurrencyCode') ?? ''} '
                  '${line['transactionAmount']}',
            ),
        ],
      ),
    ),
  );
}

class _FinanceSummaryLine extends StatelessWidget {
  const _FinanceSummaryLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MobileSummaryRow(
    label: label,
    value: Text(value),
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xxs),
  );
}

class _FinanceBanner extends StatelessWidget {
  const _FinanceBanner({required this.message, required this.error});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: MobileSpacing.buttonVertical),
    padding: const EdgeInsets.all(MobileSpacing.sm),
    decoration: BoxDecoration(
      color: error ? MobilePalette.errorSurface : MobilePalette.successSurface,
      borderRadius: BorderRadius.circular(MobileRadius.control),
      border: Border.all(
        color: error
            ? MobilePalette.errorSurfaceBorder
            : MobilePalette.successSurfaceBorder,
      ),
    ),
    child: Text(
      message,
      style: TextStyle(
        color: error ? MobilePalette.errorText : MobilePalette.successText,
      ),
    ),
  );
}

class _FinanceEmpty extends StatelessWidget {
  const _FinanceEmpty({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: MobileSpacing.xlPlus),
    child: Column(
      children: [
        const Icon(
          Icons.account_balance_outlined,
          size: MobileIconSize.emptyState,
          color: MobilePalette.mutedText,
        ),
        const SizedBox(height: MobileSpacing.xs),
        Text(
          title,
          style: const TextStyle(color: enamel, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: MobileSpacing.xxs),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: const TextStyle(color: MobilePalette.mutedText),
        ),
      ],
    ),
  );
}

class _FinanceError extends StatelessWidget {
  const _FinanceError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(MobileSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline,
            color: MobilePalette.errorText,
            size: MobileIconSize.emptyState,
          ),
          const SizedBox(height: MobileSpacing.buttonVertical),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: MobileSpacing.sm),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

String? _string(Map<String, dynamic> record, String key) {
  final value = record[key];
  if (value == null) return null;
  return value.toString();
}

int? _integer(Map<String, dynamic> record, String key) {
  final value = record[key];
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value');
}

double? _number(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value');
}

String _dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

String _today() => _dateOnly(DateTime.now());

String _monthName(int month) => const [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
][month - 1];
