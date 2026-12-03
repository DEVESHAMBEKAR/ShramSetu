import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/utils/order_id_formatter.dart';
import '../../data/models/admin_models.dart';

class AdminPaymentsScreen extends StatefulWidget {
  final bool isSuperAdmin;
  const AdminPaymentsScreen({super.key, this.isSuperAdmin = false});

  @override
  State<AdminPaymentsScreen> createState() => _AdminPaymentsScreenState();
}

class _AdminPaymentsScreenState extends State<AdminPaymentsScreen> {
  late Future<List<PaymentRecord>> _paymentsFuture;
  List<PaymentRecord>? _cachedPayments;
  String _statusFilter = 'ALL'; // 'ALL', 'PENDING_RELEASE', 'RELEASED', 'CASH'
  String _searchQuery = '';
  bool _isBatchReleasing = false;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _refreshData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refreshData() {
    setState(() {
      _paymentsFuture = DI.adminRepo.getPayments();
    });
  }

  Future<void> _showReleasePayoutDialog(PaymentRecord payment) async {
    if (!payment.workerBankVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFE65100),
          content: Text('Worker bank account & passbook must be verified before releasing payout.'),
        ),
      );
      return;
    }

    final updated = await showDialog<PaymentRecord>(
      context: context,
      builder: (_) => _ReleasePayoutDialog(payment: payment),
    );

    if (updated != null && mounted) {
      _refreshData();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF2E7D32),
          content: Text('Payout released • Transfer ${updated.allocatedTransferId} • UTR ${updated.utrNumber}'),
        ),
      );
    }
  }

  Future<void> _releaseSingleOneClick(PaymentRecord payment) async {
    if (payment.isCashPayment) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFE65100),
          content: Text('Cash payment collected on site — no Gateway escrow release allowed.'),
        ),
      );
      return;
    }
    if (!payment.workerBankVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFE65100),
          content: Text('Worker bank account & passbook must be verified before releasing payout.'),
        ),
      );
      return;
    }
    final generatedUtr = payment.generateWeeklyUtr(sequence: 1);
    try {
      final updated = await DI.adminRepo.releasePaymentPayout(
        paymentId: payment.id,
        transferId: payment.allocatedTransferId,
        utrNumber: generatedUtr,
      );
      if (!mounted) return;
      _refreshData();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF2E7D32),
          content: Text(
            '1-Click Weekly Release complete • ${updated.workerName} • UTR: ${updated.utrNumber}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppColors.error, content: Text('Weekly release failed: $e')),
      );
    }
  }

  Future<void> _releaseWeeklyBatchOneClick(List<PaymentRecord> eligible) async {
    if (_isBatchReleasing || eligible.isEmpty) return;
    setState(() => _isBatchReleasing = true);
    try {
      final released = await DI.adminRepo.releaseWeeklyEscrowBatch();
      if (!mounted) return;
      _refreshData();
      if (released.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFE65100),
            content: Text('No bank-verified Gateway escrow payouts eligible for weekly release.'),
          ),
        );
        return;
      }
      final totalAmount = released.fold<double>(0.0, (s, p) => s + p.amount);
      if (mounted) setState(() => _isBatchReleasing = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: Color(0xFF2E7D32)),
              SizedBox(width: 8),
              Expanded(child: Text('Weekly Gateway Payouts Released')),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Released ${released.length} verified Gateway escrow ${released.length == 1 ? 'payout' : 'payouts'} totalling ₹${totalAmount.toStringAsFixed(0)}:',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  ...released.map(
                    (p) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF81C784)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${p.workerName} • ₹${p.amount.toStringAsFixed(0)}',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1B5E20)),
                          ),
                          const SizedBox(height: 2),
                          Text('Transfer ID: ${p.allocatedTransferId}', style: const TextStyle(fontSize: 11, color: Color(0xFF2E7D32))),
                          Text('UTR: ${p.utrNumber ?? '-'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2E7D32), foregroundColor: Colors.white),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppColors.error, content: Text('Weekly batch release failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isBatchReleasing = false);
    }
  }

  List<PaymentRecord> _applyFilters(List<PaymentRecord> payments) {
    return payments.where((p) {
      if (_statusFilter == 'PENDING_RELEASE' && !p.isReadyForWeeklyEscrowRelease) {
        return false;
      }
      if (_statusFilter == 'RELEASED' && !(p.isGatewayEscrow && p.isPayoutReleased)) {
        return false;
      }
      if (_statusFilter == 'CASH' && !p.isCashPayment) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final matches = p.workerName.toLowerCase().contains(q) ||
            p.customerName.toLowerCase().contains(q) ||
            p.bookingId.toLowerCase().contains(q) ||
            p.allocatedTransferId.toLowerCase().contains(q) ||
            (p.utrNumber?.toLowerCase().contains(q) ?? false) ||
            (p.federationName?.toLowerCase().contains(q) ?? false);
        if (!matches) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<PaymentRecord>>(
      future: _paymentsFuture,
      initialData: _cachedPayments,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          _cachedPayments = snapshot.data;
        }
        if (snapshot.connectionState == ConnectionState.waiting && _cachedPayments == null) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError && _cachedPayments == null) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Error loading payments', style: AppTypography.bodyMd),
                  const SizedBox(height: 8),
                  TextButton(onPressed: _refreshData, child: const Text('Retry')),
                ],
              ),
            ),
          );
        }

        final allPayments = snapshot.data ?? _cachedPayments ?? [];
        final filtered = _applyFilters(allPayments);
        final readyGateway = allPayments.where((p) => p.isReadyForWeeklyEscrowRelease).toList();
        final verifiedReadyGateway = readyGateway.where((p) => p.workerBankVerified).toList();
        final readyCount = readyGateway.length;
        final releasedCount = allPayments.where((p) => p.isGatewayEscrow && p.isPayoutReleased).length;
        final cashCount = allPayments.where((p) => p.isCashPayment).length;
        final weeklyReadyTotal = verifiedReadyGateway.fold<double>(0.0, (s, p) => s + p.amount);

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.surface.withValues(alpha: 0.9),
            elevation: 1,
            title: Text(
              widget.isSuperAdmin ? 'All Federation Payouts & UTR' : 'Federation Payouts & UTR',
              style: AppTypography.titleLg.copyWith(color: AppColors.primary),
            ),
            actions: [
              IconButton(icon: const Icon(Icons.refresh), onPressed: _refreshData),
            ],
          ),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.marginMobile, 12, AppSpacing.marginMobile, 6),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _searchQuery = v),
                      decoration: InputDecoration(
                        hintText: 'Search worker, Transfer ID, UTR, booking...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildFilterChip('ALL', 'All (${allPayments.length})'),
                          const SizedBox(width: 8),
                          _buildFilterChip('PENDING_RELEASE', 'Pending Weekly ($readyCount)'),
                          const SizedBox(width: 8),
                          _buildFilterChip('RELEASED', 'Released w/ UTR ($releasedCount)'),
                          if (cashCount > 0) ...[
                            const SizedBox(width: 8),
                            _buildFilterChip('CASH', 'Cash Settled ($cashCount)'),
                          ],
                        ],
                      ),
                    ),
                    if (verifiedReadyGateway.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF81C784)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Weekly Gateway Settlement • ${verifiedReadyGateway.length} verified ${verifiedReadyGateway.length == 1 ? 'payout' : 'payouts'} (₹${weeklyReadyTotal.toStringAsFixed(0)})',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1B5E20),
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Only main gateway payments are queued here. Cash orders are settled on site and excluded.',
                              style: TextStyle(fontSize: 11, color: Color(0xFF2E7D32)),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: _isBatchReleasing
                                    ? null
                                    : () => _releaseWeeklyBatchOneClick(verifiedReadyGateway),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1B5E20),
                                  foregroundColor: Colors.white,
                                ),
                                icon: _isBatchReleasing
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                      )
                                    : const Icon(Icons.flash_on_outlined, size: 16),
                                label: Text(
                                  _isBatchReleasing
                                      ? 'Releasing Weekly Batch...'
                                      : 'Release Weekly Escrow (1-Click UTR)',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.payments_outlined, size: 48, color: AppColors.outline),
                            const SizedBox(height: 8),
                            Text('No payments match your filter', style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant)),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(AppSpacing.marginMobile),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) => _buildPaymentCard(filtered[index]),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final selected = _statusFilter == key;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : AppColors.primary,
        ),
      ),
      selected: selected,
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      onSelected: (_) => setState(() => _statusFilter = key),
    );
  }

  Widget _buildPaymentCard(PaymentRecord payment) {
    final formattedBookingId = OrderIdFormatter.display(payment.bookingId);
    final canRelease = payment.isGatewayEscrow && payment.status == PaymentStatus.paid;

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.spacingSm),
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.radiusXl,
        border: Border.all(
          color: payment.isPayoutReleased ? const Color(0xFF81C784) : AppColors.outlineVariant,
        ),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Transfer ID: ${payment.allocatedTransferId}',
                  style: AppTypography.labelSm.copyWith(color: AppColors.primary, fontWeight: FontWeight.w800),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              _buildStatusBadge(payment.status.name),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Order $formattedBookingId',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleMd.copyWith(color: AppColors.primary),
                ),
              ),
              const SizedBox(width: 8),
              Text('₹${payment.amount.toInt()}', style: AppTypography.titleLg.copyWith(color: AppColors.secondary, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: AppSpacing.spacingSm),
          Text('Customer: ${payment.customerName}', style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant)),
          Text('Worker: ${payment.workerName}', style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant)),
          if (payment.federationName != null && payment.federationName!.isNotEmpty)
            Text('Federation: ${payment.federationName}', style: AppTypography.bodySm.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: payment.workerBankVerified ? const Color(0xFFF1F8E9) : const Color(0xFFFFF8E1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      payment.workerBankVerified ? Icons.verified_outlined : Icons.warning_amber_rounded,
                      size: 15,
                      color: payment.workerBankVerified ? const Color(0xFF2E7D32) : const Color(0xFFE65100),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        payment.workerBankVerified
                            ? 'Verified Bank: ${payment.workerBankName ?? 'Bank'} (${payment.workerMaskedAccount ?? '••••'})'
                            : 'Bank & Passbook Unverified — Verify before payout release',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: payment.workerBankVerified ? const Color(0xFF2E7D32) : const Color(0xFFE65100),
                        ),
                      ),
                    ),
                  ],
                ),
                if (payment.utrNumber != null && payment.utrNumber!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'UTR Number: ${payment.utrNumber}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.spacingSm),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _buildEscrowBadge(payment.escrowStatus),
              Text(payment.date.toString().substring(0, 16), style: AppTypography.labelSm.copyWith(color: AppColors.outline)),
            ],
          ),
          if (payment.isCashPayment) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFFB74D)),
              ),
              child: const Text(
                'Cash Collected On Site • No Gateway Escrow Payout Released',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFE65100)),
              ),
            ),
          ] else if (canRelease) ...[
            const SizedBox(height: 10),
            if (payment.isPayoutReleased)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _showReleasePayoutDialog(payment),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Update UTR Number'),
                ),
              )
            else ...[
              if (payment.workerBankVerified) ...[
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1B5E20),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _releaseSingleOneClick(payment),
                    icon: const Icon(Icons.flash_on_outlined, size: 16),
                    label: Text('1-Click Release (${payment.generateWeeklyUtr()})'),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: payment.workerBankVerified ? const Color(0xFF2E7D32) : Colors.grey.shade700,
                    side: BorderSide(
                      color: payment.workerBankVerified ? const Color(0xFF2E7D32) : Colors.grey.shade400,
                    ),
                  ),
                  onPressed: () => _showReleasePayoutDialog(payment),
                  icon: const Icon(Icons.account_balance_wallet_outlined, size: 16),
                  label: Text(
                    payment.workerBankVerified
                        ? 'Release Payment & Enter UTR'
                        : 'Bank Passbook Unverified',
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    final color = switch (status.toLowerCase()) {
      'paid' => AppColors.onTertiaryContainer,
      'failed' => Colors.red.shade700,
      'refunded' => AppColors.secondary,
      'cancelled' => Colors.grey,
      _ => AppColors.outline,
    };
    final bg = switch (status.toLowerCase()) {
      'paid' => AppColors.tertiaryContainer,
      'failed' => Colors.red.shade50,
      'refunded' => AppColors.secondaryFixed,
      _ => AppColors.surfaceContainerLow,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.radiusSm),
      child: Text(status.toUpperCase(), style: AppTypography.labelSm.copyWith(color: color, fontWeight: FontWeight.w700)),
    );
  }

  Widget _buildEscrowBadge(EscrowStatus escrow) {
    final (label, color, bg) = switch (escrow) {
      EscrowStatus.held => ('🔒 Held in Escrow', AppColors.primary, AppColors.surfaceContainerLow),
      EscrowStatus.released => ('✅ Released', AppColors.onTertiaryContainer, AppColors.tertiaryContainer),
      EscrowStatus.releasePending => ('⏳ Release Pending', Colors.orange.shade800, Colors.orange.shade50),
      EscrowStatus.refunded => ('↩ Refunded', AppColors.secondary, AppColors.secondaryFixed),
      _ => ('⬜ Not Funded', AppColors.outline, AppColors.surfaceContainerLow),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadius.radiusSm, border: Border.all(color: color.withValues(alpha: 0.3))),
      child: Text(label, style: AppTypography.labelSm.copyWith(color: color, fontWeight: FontWeight.w600, fontSize: 10)),
    );
  }
}

class _ReleasePayoutDialog extends StatefulWidget {
  final PaymentRecord payment;
  const _ReleasePayoutDialog({required this.payment});

  @override
  State<_ReleasePayoutDialog> createState() => _ReleasePayoutDialogState();
}

class _ReleasePayoutDialogState extends State<_ReleasePayoutDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _transferCtrl;
  late final TextEditingController _utrCtrl;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _transferCtrl = TextEditingController(text: widget.payment.allocatedTransferId);
    _utrCtrl = TextEditingController(text: widget.payment.utrNumber ?? '');
  }

  @override
  void dispose() {
    _transferCtrl.dispose();
    _utrCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final payment = widget.payment;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.send_to_mobile_outlined, color: Color(0xFF2E7D32)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              payment.isPayoutReleased ? 'Update UTR for Transfer' : 'Release Payout to Verified Bank',
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF81C784)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Payee: ${payment.workerName} • ₹${payment.amount.toStringAsFixed(0)}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF1B5E20)),
                    ),
                    const SizedBox(height: 4),
                    if (payment.federationName != null && payment.federationName!.isNotEmpty)
                      Text(
                        'Federation: ${payment.federationName}',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF2E7D32)),
                      ),
                    Text(
                      'Bank: ${payment.workerBankName ?? 'Verified Bank'} (${payment.workerMaskedAccount ?? '••••'})',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF2E7D32)),
                    ),
                    if (payment.workerIfscCode != null && payment.workerIfscCode!.isNotEmpty)
                      Text(
                        'IFSC: ${payment.workerIfscCode}${payment.workerUpiId != null && payment.workerUpiId!.isNotEmpty ? ' • UPI: ${payment.workerUpiId}' : ''}',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF2E7D32)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _transferCtrl,
                readOnly: payment.isPayoutReleased,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'Allocated Transfer ID *',
                  hintText: 'e.g. TRF-2026-8F12A0',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                validator: (v) => (v == null || v.trim().length < 4) ? 'Transfer ID required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _utrCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: 'Bank UTR / Reference Number *',
                  hintText: 'e.g. UTR429812340912',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                validator: (v) {
                  final clean = (v ?? '').trim();
                  if (clean.length < 6) {
                    return 'Enter valid UTR / bank reference (min 6 chars)';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF2E7D32),
            foregroundColor: Colors.white,
          ),
          onPressed: _isSubmitting
              ? null
              : () async {
                  if (!_formKey.currentState!.validate()) return;
                  setState(() => _isSubmitting = true);
                  try {
                    final updated = await DI.adminRepo.releasePaymentPayout(
                      paymentId: payment.id,
                      transferId: _transferCtrl.text.trim(),
                      utrNumber: _utrCtrl.text.trim(),
                    );
                    if (context.mounted) Navigator.pop(context, updated);
                  } catch (e) {
                    if (mounted) {
                      setState(() => _isSubmitting = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(backgroundColor: AppColors.error, content: Text('Payout release failed: $e')),
                      );
                    }
                  }
                },
          icon: _isSubmitting
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.check_circle_outline, size: 16),
          label: Text(payment.isPayoutReleased ? 'Save UTR' : 'Release Payout'),
        ),
      ],
    );
  }
}
