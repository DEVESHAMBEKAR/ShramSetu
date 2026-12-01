import 'package:flutter/material.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/models/federation_models.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../worker/data/models/worker_models.dart';
import '../../data/models/admin_models.dart';

class AdminWelfareScreen extends StatefulWidget {
  const AdminWelfareScreen({super.key});

  @override
  State<AdminWelfareScreen> createState() => _AdminWelfareScreenState();
}

class _AdminWelfareScreenState extends State<AdminWelfareScreen> {
  late Future<List<WelfareRecord>> _recordsFuture;
  String _selectedFilter = 'All';
  bool _isGlobalScope = false;
  String? _federationTitle;

  static const List<String> _filters = [
    'All',
    'Pending',
    'Approved',
    'Insurance',
    'Loans & Grants',
  ];

  @override
  void initState() {
    super.initState();
    _loadScopeInfo();
    _refreshData();
  }

  Future<void> _loadScopeInfo() async {
    try {
      final scope = DI.federationScopeService;
      if (scope == null) return;
      final isGlobal = await scope.hasGlobalScope();
      final fedIds = await scope.getAuthorizedFederationIds();
      String? title;
      if (!isGlobal && fedIds.isNotEmpty) {
        final match = FederationModel.defaultFederations.where((f) => f.id == fedIds.first).toList();
        title = match.isNotEmpty ? match.first.name : await scope.getScopeDescription();
      }
      if (mounted) {
        setState(() {
          _isGlobalScope = isGlobal;
          _federationTitle = title;
        });
      }
    } catch (_) {}
  }

  void _refreshData() {
    setState(() {
      _recordsFuture = DI.adminRepo.getWelfareRecords();
    });
  }

  bool _isPendingStatus(String status) {
    final upper = status.toUpperCase();
    return upper.contains('PENDING') || upper.contains('REVIEW');
  }

  bool _isApprovedStatus(String status) {
    final upper = status.toUpperCase();
    return upper == 'ACTIVE' || upper == 'APPROVED' || upper == 'DISBURSED' || upper == 'VERIFIED';
  }

  List<WelfareRecord> _applyFilter(List<WelfareRecord> all) {
    switch (_selectedFilter) {
      case 'Pending':
        return all.where((r) => _isPendingStatus(r.status)).toList();
      case 'Approved':
        return all.where((r) => _isApprovedStatus(r.status)).toList();
      case 'Insurance':
        return all.where((r) => r.type.toLowerCase().contains('insur') || r.sourceTable == 'insurance').toList();
      case 'Loans & Grants':
        return all.where((r) => !r.type.toLowerCase().contains('insur') && r.sourceTable != 'insurance').toList();
      default:
        return all;
    }
  }

  Future<void> _openIssueBenefitDialog() async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const _IssueWelfareBenefitDialog(),
    );
    if (created == true && mounted) {
      _refreshData();
    }
  }

  Future<void> _openInspectDialog(WelfareRecord record) async {
    final updated = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _InspectWelfareRecordDialog(record: record),
    );
    if (updated == true && mounted) {
      _refreshData();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<WelfareRecord>>(
      future: _recordsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(
              backgroundColor: AppColors.surface.withValues(alpha: 0.9),
              elevation: 1,
              title: Text('Welfare & Benefits', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
            ),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(
              backgroundColor: AppColors.surface.withValues(alpha: 0.9),
              elevation: 1,
              title: Text('Welfare & Benefits', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
            ),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 48, color: AppColors.error),
                    const SizedBox(height: 12),
                    Text(
                      'Failed to load welfare & benefits: ${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _refreshData,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final allRecords = snapshot.data ?? [];
        final filteredRecords = _applyFilter(allRecords);
        final pendingCount = allRecords.where((r) => _isPendingStatus(r.status)).length;
        final activeCount = allRecords.where((r) => _isApprovedStatus(r.status)).length;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.surface.withValues(alpha: 0.9),
            elevation: 1,
            title: Text('Welfare & Benefits', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: ElevatedButton.icon(
                  onPressed: _openIssueBenefitDialog,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Issue Benefit'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh, color: AppColors.primary),
                tooltip: 'Refresh Welfare Records',
                onPressed: _refreshData,
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () async => _refreshData(),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.marginMobile),
              children: [
                _buildWelfareSummaryCard(
                  totalCount: allRecords.length,
                  pendingCount: pendingCount,
                  activeCount: activeCount,
                ),
                const SizedBox(height: 12),
                _buildSchemeHighlightsCard(),
                const SizedBox(height: 14),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _filters.map((f) {
                      final selected = f == _selectedFilter;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: selected,
                          label: Text(
                            f,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                              color: selected ? Colors.white : AppColors.primary,
                            ),
                          ),
                          selectedColor: AppColors.primary,
                          backgroundColor: Colors.white,
                          onSelected: (_) => setState(() => _selectedFilter = f),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                if (filteredRecords.isEmpty)
                  _buildEmptyStateCard()
                else
                  ...filteredRecords.map(_buildRecordCard),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWelfareSummaryCard({
    required int totalCount,
    required int pendingCount,
    required int activeCount,
  }) {
    final fedTitle = _federationTitle?.isNotEmpty == true
        ? _federationTitle!
        : (_isGlobalScope ? 'National Cooperative Welfare Pool' : 'Cooperative Welfare Pool');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0A2E5C), Color(0xFF154A8A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.volunteer_activism, color: Colors.white, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  fedTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _buildMetricPill('Total Benefits', '$totalCount', Colors.white.withValues(alpha: 0.16)),
              const SizedBox(width: 8),
              _buildMetricPill('Pending Review', '$pendingCount', const Color(0xFFFFB74D).withValues(alpha: 0.25)),
              const SizedBox(width: 8),
              _buildMetricPill('Active / Issued', '$activeCount', const Color(0xFF66BB6A).withValues(alpha: 0.25)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricPill(String label, String value, Color bg) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Widget _buildSchemeHighlightsCard() {
    const schemes = [
      (Icons.health_and_safety_outlined, 'Health & Accident Cover', 'Up to ₹5,00,000'),
      (Icons.handyman_outlined, 'Subsidized Tool Loan', '4% Cooperative APR'),
      (Icons.family_restroom_outlined, 'Emergency Family Relief', 'Instant Pool Grant'),
      (Icons.school_outlined, 'Apprentice & Child Grant', 'Annual Support'),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Active Cooperative Welfare Programs',
            style: AppTypography.titleMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: schemes.map((s) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.7)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(s.$1, size: 16, color: AppColors.primary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.$2, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primary)),
                          Text(s.$3, style: const TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyStateCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.volunteer_activism_outlined, size: 30, color: AppColors.primary),
          ),
          const SizedBox(height: 12),
          Text(
            'No benefit applications in "$_selectedFilter"',
            textAlign: TextAlign.center,
            style: AppTypography.titleMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'Worker insurance applications, tool loan requests, and federation welfare grants will appear here once submitted or issued.',
            textAlign: TextAlign.center,
            style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton.icon(
                onPressed: _openIssueBenefitDialog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Issue Welfare Benefit'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
              ),
              OutlinedButton.icon(
                onPressed: _refreshData,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Refresh'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecordCard(WelfareRecord item) {
    final isLoan = item.type.toLowerCase().contains('loan');
    final isIns = item.type.toLowerCase().contains('insur') || item.sourceTable == 'insurance';
    final statusColor = AppColors.statusTextColorFromString(item.status);

    return GestureDetector(
      onTap: () => _openInspectDialog(item),
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.spacingSm),
        padding: const EdgeInsets.all(AppSpacing.spacingMd),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: AppRadius.radiusXl,
          border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.7)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerHigh,
                borderRadius: AppRadius.radiusLg,
              ),
              child: Icon(
                isLoan
                    ? Icons.account_balance
                    : (isIns ? Icons.health_and_safety : Icons.volunteer_activism),
                color: isLoan ? AppColors.primary : AppColors.onTertiaryContainer,
              ),
            ),
            const SizedBox(width: AppSpacing.spacingMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: AppTypography.titleMd.copyWith(color: AppColors.primary),
                  ),
                  if (item.workerName != null && item.workerName!.isNotEmpty)
                    Text(
                      'Worker: ${item.workerName}${item.amount > 0 ? ' • ₹${item.amount.toStringAsFixed(0)}' : ''}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.onSurface),
                    ),
                  Text(
                    item.details,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.status,
                          style: AppTypography.labelSm.copyWith(color: statusColor, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (item.federationName != null && item.federationName!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.federationName!,
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF2E7D32)),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 20, color: AppColors.outline),
          ],
        ),
      ),
    );
  }
}

class _InspectWelfareRecordDialog extends StatefulWidget {
  final WelfareRecord record;
  const _InspectWelfareRecordDialog({required this.record});

  @override
  State<_InspectWelfareRecordDialog> createState() => _InspectWelfareRecordDialogState();
}

class _InspectWelfareRecordDialogState extends State<_InspectWelfareRecordDialog> {
  late final TextEditingController _remarksCtrl;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _remarksCtrl = TextEditingController(text: widget.record.adminRemarks ?? '');
  }

  @override
  void dispose() {
    _remarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _updateStatus(String newStatus) async {
    setState(() => _isSaving = true);
    try {
      await DI.adminRepo.updateWelfareRecordStatus(
        widget.record.id,
        status: newStatus,
        sourceTable: widget.record.sourceTable,
        workerId: widget.record.workerId,
        remarks: _remarksCtrl.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: newStatus == 'REJECTED' ? AppColors.error : const Color(0xFF2E7D32),
            content: Text('Benefit status updated to $newStatus.'),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update status: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final upper = r.status.toUpperCase();
    final isInsurance = r.sourceTable == 'insurance';
    final isInsActive = isInsurance && upper == 'ACTIVE';
    final isInsCancelled = isInsurance && (upper == 'CANCELLED' || upper == 'SUSPENDED');
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.volunteer_activism, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Inspect Welfare Benefit',
                      style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(r.title, style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.bold)),
              if (r.workerName != null) ...[
                const SizedBox(height: 4),
                Text('Applicant: ${r.workerName}', style: AppTypography.bodySm),
              ],
              if (r.amount > 0) ...[
                const SizedBox(height: 4),
                Text('Amount / Cover: ₹${r.amount.toStringAsFixed(0)}', style: AppTypography.bodySm.copyWith(fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 6),
              Text(r.details, style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant)),
              const SizedBox(height: 12),
              TextField(
                controller: _remarksCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Federation Admin Remarks',
                  hintText: 'Approval note, disbursement detail, or reason...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (isInsActive)
                    OutlinedButton.icon(
                      onPressed: _isSaving ? null : () => _updateStatus('CANCELLED'),
                      icon: const Icon(Icons.cancel_outlined, size: 16, color: AppColors.error),
                      label: const Text('Cancel Insurance', style: TextStyle(color: AppColors.error)),
                    )
                  else if (isInsCancelled)
                    ElevatedButton.icon(
                      onPressed: _isSaving ? null : () => _updateStatus('ACTIVE'),
                      icon: const Icon(Icons.restart_alt, size: 16),
                      label: const Text('Restart Insurance'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                    )
                  else ...[
                    OutlinedButton.icon(
                      onPressed: _isSaving ? null : () => _updateStatus('REJECTED'),
                      icon: const Icon(Icons.close, size: 16, color: AppColors.error),
                      label: const Text('Reject', style: TextStyle(color: AppColors.error)),
                    ),
                    ElevatedButton.icon(
                      onPressed: _isSaving ? null : () => _updateStatus(isInsurance ? 'ACTIVE' : 'APPROVED'),
                      icon: const Icon(Icons.check_circle_outline, size: 16),
                      label: Text(isInsurance ? 'Approve & Issue Policy' : 'Approve Benefit'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2E7D32),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IssueWelfareBenefitDialog extends StatefulWidget {
  const _IssueWelfareBenefitDialog();

  @override
  State<_IssueWelfareBenefitDialog> createState() => _IssueWelfareBenefitDialogState();
}

class _IssueWelfareBenefitDialogState extends State<_IssueWelfareBenefitDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController(text: '10000');
  final _descCtrl = TextEditingController();

  List<WorkerProfile> _workers = [];
  String? _selectedWorkerId;
  String _selectedType = 'Tool Loan';
  String _selectedStatus = 'APPROVED';
  bool _loadingWorkers = true;
  bool _isSaving = false;

  static const List<String> _benefitTypes = [
    'Tool Loan',
    'Insurance',
    'Medical Grant',
    'Emergency Relief',
    'Education Grant',
  ];

  @override
  void initState() {
    super.initState();
    _loadWorkers();
  }

  Future<void> _loadWorkers() async {
    try {
      final list = await DI.adminRepo.getWorkers();
      if (mounted) {
        setState(() {
          _workers = list;
          _selectedWorkerId = list.isNotEmpty ? list.first.id : null;
          _loadingWorkers = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingWorkers = false);
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _selectedWorkerId == null) return;
    setState(() => _isSaving = true);
    try {
      await DI.adminRepo.createWelfareRecord(
        workerId: _selectedWorkerId!,
        type: _selectedType,
        amount: double.tryParse(_amountCtrl.text.trim()) ?? 0.0,
        description: _descCtrl.text.trim().isNotEmpty
            ? _descCtrl.text.trim()
            : '$_selectedType sanctioned by Federation Welfare Desk',
        status: _selectedStatus,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF2E7D32),
            content: Text('Welfare benefit recorded in cooperative ledger!'),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to issue benefit: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.volunteer_activism, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Issue Welfare Benefit',
                        style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_loadingWorkers)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_workers.isEmpty)
                  const Text(
                    'No federation workers available yet.',
                    style: TextStyle(color: AppColors.error),
                  )
                else ...[
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _selectedWorkerId,
                    decoration: InputDecoration(
                      labelText: 'Select Worker *',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: _workers
                        .map(
                          (w) => DropdownMenuItem(
                            value: w.id,
                            child: Text('${w.name} (${w.skills.isNotEmpty ? w.skills.first : w.guildName})', overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _selectedWorkerId = v),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _selectedType,
                    decoration: InputDecoration(
                      labelText: 'Benefit / Scheme Type *',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: _benefitTypes
                        .map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedType = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Benefit / Cover Amount (₹) *',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    validator: (v) {
                      final num = double.tryParse((v ?? '').trim());
                      if (num == null || num <= 0) return 'Enter a valid amount';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _descCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Details / Purpose *',
                      hintText: 'e.g. Subsidized electrician multimeter & insulated kit',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().length < 3) return 'Enter benefit details';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _selectedStatus,
                    decoration: InputDecoration(
                      labelText: 'Status',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'APPROVED', child: Text('Approved / Active')),
                      DropdownMenuItem(value: 'PENDING', child: Text('Pending Review')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedStatus = v);
                    },
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: _isSaving ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: _isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.check_circle_outline),
                      label: const Text('Save & Issue Benefit', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
