import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../data/models/worker_models.dart';
import '../../../../core/models/payment_models.dart';
import '../../../../core/models/insurance_models.dart';
import '../../../../core/config/dependency_injection.dart';
import '../widgets/worker_top_app_bar_actions.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../core/localization/locale_controller.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/services/worker_earnings_slip_service.dart';

class _EarningsData {
  final WorkerProfile worker;
  final List<PaymentModel> releasedPayments;
  final List<JobRequest> allBookings;
  final WorkerInsuranceModel? insurance;
  final List<Map<String, dynamic>> welfareBenefits;

  _EarningsData({
    required this.worker,
    required this.releasedPayments,
    required this.allBookings,
    this.insurance,
    this.welfareBenefits = const [],
  });
}

class _SettledPayoutItem {
  final String id;
  final String bookingId;
  final String title;
  final String subtitle;
  final double amount;
  final DateTime date;

  const _SettledPayoutItem({
    required this.id,
    required this.bookingId,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.date,
  });
}

class WorkerEarningsScreen extends StatefulWidget {
  const WorkerEarningsScreen({super.key});

  @override
  State<WorkerEarningsScreen> createState() => _WorkerEarningsScreenState();
}

class _WorkerEarningsScreenState extends State<WorkerEarningsScreen> {
  int _selectedPeriod = 1; // 0: Today, 1: This Week, 2: This Month
  bool _isDownloadingSlip = false;
  late Future<_EarningsData> _earningsDataFuture;
  StreamSubscription<List<JobRequest>>? _jobsSubscription;

  @override
  void initState() {
    super.initState();
    _refreshData();
    _jobsSubscription = DI.workerRepo.watchWorkerBookings().listen(
      (_) {
        if (mounted) _refreshData();
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _jobsSubscription?.cancel();
    super.dispose();
  }

  void _refreshData() {
    setState(() {
      _earningsDataFuture = _loadData();
    });
  }

  Future<_EarningsData> _loadData() async {
    final user = await DI.authRepo.getCurrentUser();
    final storedId = LocalStorageService.getString('active_user_id');
    final workerId = (user != null && user.id.isNotEmpty)
        ? user.id
        : (storedId != null && storedId.isNotEmpty ? storedId : 'mock-worker-id');

    WorkerProfile worker;
    try {
      worker = await DI.workerRepo.getWorkerProfile(workerId);
    } catch (e) {
      debugPrint('[WorkerEarnings] getWorkerProfile fallback: $e');
      worker = WorkerProfile(
        id: workerId,
        name: 'Artisan Partner',
        profileImage: '',
        phone: user?.phone ?? '',
        skills: ['General Service'],
        experience: '2 Years',
        rating: 0.0,
        completedJobs: 0,
        earnings: 0.0,
        isVerified: true,
        verificationStatus: VerificationStatus.approved,
        isAvailable: true,
        serviceLocation: 'Pune',
        guildName: 'Pune Labour Collective Guild',
        guildId: '#101',
      );
    }

    final effectiveWorkerId = worker.id.isNotEmpty ? worker.id : workerId;

    List<PaymentModel> releasedPayments;
    try {
      releasedPayments = await DI.paymentRepo.getWorkerReleasedPayments(effectiveWorkerId);
    } catch (e) {
      debugPrint('[WorkerEarnings] getWorkerReleasedPayments fallback: $e');
      releasedPayments = [];
    }

    List<JobRequest> allBookings;
    try {
      allBookings = await DI.workerRepo.getWorkerBookings();
    } catch (e) {
      debugPrint('[WorkerEarnings] getWorkerBookings fallback: $e');
      allBookings = [];
    }

    WorkerInsuranceModel? insurance;
    try {
      insurance = await DI.workerRepo.getWorkerInsurance(effectiveWorkerId);
    } catch (e) {
      debugPrint('[WorkerEarnings] getWorkerInsurance fallback: $e');
    }

    List<Map<String, dynamic>> welfareBenefits = [];
    try {
      welfareBenefits = await DI.workerRepo.getWelfareBenefits(effectiveWorkerId);
    } catch (e) {
      debugPrint('[WorkerEarnings] getWelfareBenefits fallback: $e');
    }

    return _EarningsData(
      worker: worker,
      releasedPayments: releasedPayments,
      allBookings: allBookings,
      insurance: insurance,
      welfareBenefits: welfareBenefits,
    );
  }

  String get _periodTitle {
    switch (_selectedPeriod) {
      case 0:
        return 'TODAY\'S PAYOUT'.tr();
      case 1:
        return 'TOTAL WEEK PAYOUT'.tr();
      case 2:
        return 'TOTAL MONTH PAYOUT'.tr();
      default:
        return 'TOTAL PAYOUT'.tr();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) {
        return FutureBuilder<_EarningsData>(
      future: _earningsDataFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: _buildAppBar('#101'),
            body: const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: _buildAppBar('#101'),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.spacingLg),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.error_outline, size: 48, color: AppColors.error),
                    const SizedBox(height: 12),
                    Text(
                      'Failed to load earnings: ${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _refreshData,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                      ),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final data = snapshot.data!;
        final worker = data.worker;
        final releasedPayments = data.releasedPayments;
        final allBookings = data.allBookings;
        final workerName = worker.name.isNotEmpty ? worker.name : 'Artisan';
        final guildId = worker.guildId.isNotEmpty ? worker.guildId : '101';

        // 1. Unify all completed / released items
        final List<_SettledPayoutItem> allSettledItems = [];
        final Set<String> processedBookingIds = {};

        // Primary: Authoritative released payments from escrow
        for (final p in releasedPayments) {
          final bookingRef = p.bookingId.length >= 6
              ? p.bookingId.substring(0, 6).toUpperCase()
              : p.bookingId.toUpperCase();

          final matchingBk = allBookings.where((b) => b.id == p.bookingId).firstOrNull;
          final serviceName = matchingBk?.serviceName;
          final transferInfo = [
            if (p.transferId != null && p.transferId!.isNotEmpty) 'Transfer: ${p.transferId}',
            if (p.utrNumber != null && p.utrNumber!.isNotEmpty) 'UTR: ${p.utrNumber}',
          ].join(' • ');
          final baseSub = serviceName != null && serviceName.isNotEmpty
              ? 'Escrow Released • ${p.paymentMethod ?? "UPI"} • $serviceName'
              : 'Escrow Released • ${p.paymentMethod ?? "UPI"}';
          final subtitle = transferInfo.isNotEmpty ? '$baseSub\n$transferInfo' : baseSub;

          allSettledItems.add(_SettledPayoutItem(
            id: p.id,
            bookingId: p.bookingId,
            title: 'Job #$bookingRef',
            subtitle: subtitle,
            amount: p.amount,
            date: p.updatedAt,
          ));
          processedBookingIds.add(p.bookingId);
        }

        // Secondary: Include Cash-settled completed bookings ONLY (Gateway jobs stay HELD until weekly admin release)
        double pendingWeeklyGatewayEscrow = 0.0;
        int pendingWeeklyGatewayCount = 0;
        for (final b in allBookings) {
          if (b.status == BookingStatus.completed && !processedBookingIds.contains(b.id)) {
            final amount = b.totalAmount > 0 ? b.totalAmount : b.baseAmount;
            if (!b.isCash) {
              pendingWeeklyGatewayEscrow += amount;
              pendingWeeklyGatewayCount += 1;
              continue;
            }
            final bookingRef = b.id.length >= 6
                ? b.id.substring(0, 6).toUpperCase()
                : b.id.toUpperCase();

            DateTime itemDate = DateTime.now();
            if (b.createdAt.toLowerCase() != 'recently' && b.createdAt.toLowerCase() != 'just now') {
              final parsed = DateTime.tryParse(b.createdAt);
              if (parsed != null) itemDate = parsed;
            }

            allSettledItems.add(_SettledPayoutItem(
              id: 'bk_${b.id}',
              bookingId: b.id,
              title: 'Job #$bookingRef',
              subtitle: 'Cash Collected On Site • No Escrow Payout • ${b.serviceName}',
              amount: amount,
              date: itemDate,
            ));
            processedBookingIds.add(b.id);
          }
        }

        // Sort descending by date
        allSettledItems.sort((a, b) => b.date.compareTo(a.date));

        // 2. Filter by period (Today / This Week / This Month)
        final now = DateTime.now();
        final List<_SettledPayoutItem> periodItems = allSettledItems.where((item) {
          switch (_selectedPeriod) {
            case 0: // Today
              return item.date.year == now.year &&
                  item.date.month == now.month &&
                  item.date.day == now.day;
            case 1: // This Week (from Monday 00:00 to now)
              final daysSinceMonday = (now.weekday - DateTime.monday) % 7;
              final monday = DateTime(now.year, now.month, now.day).subtract(Duration(days: daysSinceMonday));
              final endOfWeek = monday.add(const Duration(days: 7));
              return (item.date.isAfter(monday) || item.date.isAtSameMomentAs(monday)) &&
                  item.date.isBefore(endOfWeek);
            case 2: // This Month
              return item.date.year == now.year && item.date.month == now.month;
            default:
              return true;
          }
        }).toList();

        final double periodEarnings = periodItems.fold(0.0, (sum, i) => sum + i.amount);
        final int periodJobsCount = periodItems.length;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: _buildAppBar(guildId, worker: worker),
          body: RefreshIndicator(
            onRefresh: () async => _refreshData(),
            color: AppColors.primary,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.marginMobile,
                vertical: AppSpacing.spacingSm,
              ),
              child: Column(
                children: [
                  _buildPeriodSelector(),
                  const SizedBox(height: 12),
                  _buildFinancialHighlightCard(
                    earnings: periodEarnings,
                    jobsCount: periodJobsCount,
                    worker: worker,
                    pendingWeeklyEscrow: pendingWeeklyGatewayEscrow,
                    pendingWeeklyCount: pendingWeeklyGatewayCount,
                  ),
                  const SizedBox(height: 12),
                  _buildRecentPayoutsSection(periodItems),
                  const SizedBox(height: 12),
                  _buildDailyIncomeChart(allSettledItems),
                  const SizedBox(height: 12),
                  _buildWelfareFundSection(
                    workerName: workerName,
                    guildId: guildId,
                    periodEarnings: periodEarnings,
                    insurance: data.insurance,
                    workerId: worker.id,
                    welfareBenefits: data.welfareBenefits,
                  ),
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: ElevatedButton.icon(
                      onPressed: _isDownloadingSlip
                          ? null
                          : () => _handleDownloadTaxSlip(
                                worker: worker,
                                periodEarnings: periodEarnings,
                                periodJobsCount: periodJobsCount,
                                periodItems: periodItems,
                                insurance: data.insurance,
                                toolLoan: _findLatestToolLoan(data.welfareBenefits),
                              ),
                      icon: _isDownloadingSlip
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.download, size: 18),
                      label: Column(
                        children: [
                          Text(
                            _isDownloadingSlip
                                ? 'Generating Tax & Earnings Slip...'
                                : 'Download Tax & Earnings Slip (PDF)',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          const Text(
                            'GST & Union Welfare Compliant',
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w400),
                          ),
                        ],
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 80),
                ],
              ),
            ),
          ),
        );
      },
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(String guildId, {WorkerProfile? worker}) {
    final guildDistrict = (worker?.district?.isNotEmpty == true ? worker!.district : "COOPERATIVE")!.toUpperCase();
    return AppBar(
      backgroundColor: Colors.white.withValues(alpha: 0.95),
      elevation: 0,
      scrolledUnderElevation: 1,
      shadowColor: Colors.black.withValues(alpha: 0.05),
      titleSpacing: AppSpacing.marginMobile,
      title: Row(
        children: [
          Image.asset('assets/images/logo.jpg', height: 32, width: 32, fit: BoxFit.contain),
          const SizedBox(width: AppSpacing.spacingXs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: AppColors.onTertiaryContainer,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        '$guildDistrict GUILD #$guildId',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.onSurfaceVariant,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  'Worker Earnings'.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        WorkerTopAppBarActions(
          worker: worker,
          showAvatar: false,
        ),
      ],
    );
  }

  Widget _buildPeriodSelector() {
    final periods = ['Today'.tr(), 'This Week'.tr(), 'This Month'.tr()];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Row(
        children: List.generate(periods.length, (index) {
          final isSelected = _selectedPeriod == index;
          return Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _selectedPeriod = index),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  border: isSelected ? Border.all(color: AppColors.outlineVariant) : null,
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          )
                        ]
                      : null,
                ),
                child: Text(
                  periods[index],
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: isSelected ? AppColors.primary : AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildFinancialHighlightCard({
    required double earnings,
    required int jobsCount,
    required WorkerProfile worker,
    double pendingWeeklyEscrow = 0,
    int pendingWeeklyCount = 0,
  }) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(Icons.account_balance_wallet, color: AppColors.secondary, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _periodTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.onSurfaceVariant,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: earnings > 0 ? AppColors.tertiaryContainer : AppColors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: earnings > 0 ? AppColors.tertiaryFixed : AppColors.outlineVariant,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      earnings > 0 ? Icons.verified : Icons.schedule,
                      size: 13,
                      color: earnings > 0 ? AppColors.onTertiaryContainer : AppColors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      earnings > 0 ? 'Instant Settled' : 'Ready to Earn',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: earnings > 0 ? AppColors.onTertiaryContainer : AppColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '₹${earnings.toStringAsFixed(0)}',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w900,
                  color: AppColors.primary,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: earnings > 0 ? AppColors.tertiaryContainer : AppColors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  earnings > 0 ? '100% Payout' : '0% Payout',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: earnings > 0 ? AppColors.onTertiaryContainer : AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                earnings > 0 ? Icons.check_circle : Icons.info_outline,
                size: 14,
                color: earnings > 0 ? AppColors.onTertiaryContainer : AppColors.outline,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  earnings > 0
                      ? (worker.hasBankDetails
                          ? 'Disbursed to ${worker.bankName ?? 'Bank Account'} (${worker.maskedAccountNumber})${worker.upiId != null && worker.upiId!.isNotEmpty ? ' • ${worker.upiId}' : ''}'
                          : 'Disbursed to linked payout account (Update Bank Details in Profile Settings)')
                      : (worker.hasBankDetails
                          ? 'No payouts settled for this period • Linked: ${worker.bankName ?? 'Bank'} (${worker.maskedAccountNumber})'
                          : 'No payouts settled for this period • Add Bank Account in Profile Settings'),
                  style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (pendingWeeklyEscrow > 0) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFFE3F2FD),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF90CAF9)),
              ),
              child: Text(
                'Main Gateway Escrow Held ($pendingWeeklyCount ${pendingWeeklyCount == 1 ? 'order' : 'orders'}): ₹${pendingWeeklyEscrow.toStringAsFixed(0)} • Released weekly by Federation Admin with UTR',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0D47A1)),
              ),
            ),
          ],
          const SizedBox(height: 14),
          // 0% Commission Guarantee Ribbon
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.secondary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.verified_user, color: AppColors.secondary, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            '0% Commission Guarantee',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                          Text(
                            '• ${worker.trade != null && worker.trade!.isNotEmpty ? worker.trade! : "Union Member"}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.secondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${worker.guildName.isNotEmpty ? worker.guildName : "Pune Plumbers Guild"} returns 100% of fair customer fees directly to you.',
                        style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // 2x2 Grid
          GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              mainAxisExtent: 108.0 * MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.35),
            ),
            children: [
              _buildMetricCard('Completed Jobs'.tr(), '$jobsCount', 'Jobs'.tr(), null),
              _buildMetricCard(
                'Avg. per Job'.tr(),
                jobsCount > 0 ? '₹${(earnings / jobsCount).toStringAsFixed(0)}' : '₹0',
                jobsCount > 0 ? 'avg' : 'none',
                AppColors.onTertiaryContainer,
              ),
              _buildMetricCard(
                'Total Active Hours'.tr(),
                jobsCount > 0 ? (jobsCount * 1.5).toStringAsFixed(1) : '0.0',
                'hrs',
                null,
              ),
              _buildMetricCard('Platform Fee'.tr(), '₹0', '0%', AppColors.onTertiaryContainer),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecentPayoutsSection(List<_SettledPayoutItem> items) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Recent Settled Payouts'.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: items.isNotEmpty ? AppColors.tertiaryContainer : AppColors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${items.length} ${'Settled'.tr()}',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: items.isNotEmpty ? AppColors.onTertiaryContainer : AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Column(
                children: [
                  const Icon(Icons.account_balance_wallet_outlined, size: 36, color: AppColors.outline),
                  const SizedBox(height: 8),
                  Text(
                    'No released payouts yet'.tr(),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Earnings from completed jobs are deposited directly here once customer releases escrow.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              separatorBuilder: (_, index) => const Divider(height: 16),
              itemBuilder: (context, index) {
                final item = items[index];
                return Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.tertiaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.check_circle_outline, size: 18, color: AppColors.onTertiaryContainer),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          Text(
                            item.subtitle,
                            style: const TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '₹${item.amount.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.onTertiaryContainer,
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildMetricCard(String title, String value, String subtitle, Color? badgeColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.onSurfaceVariant,
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: badgeColor != null ? FontWeight.w800 : FontWeight.w600,
                    color: badgeColor ?? AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDailyIncomeChart(List<_SettledPayoutItem> allItems) {
    final now = DateTime.now();
    final daysSinceMonday = (now.weekday - DateTime.monday) % 7;
    final monday = DateTime(now.year, now.month, now.day).subtract(Duration(days: daysSinceMonday));

    final dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final List<double> dayTotals = List.filled(7, 0.0);

    for (int i = 0; i < 7; i++) {
      final targetDate = monday.add(Duration(days: i));
      for (final item in allItems) {
        if (item.date.year == targetDate.year &&
            item.date.month == targetDate.month &&
            item.date.day == targetDate.day) {
          dayTotals[i] += item.amount;
        }
      }
    }

    final double maxDay = dayTotals.reduce((a, b) => a > b ? a : b);
    const double benchmark = 1500.0;
    final double scaleBasis = max(maxDay, benchmark);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Daily Income Breakdown'.tr(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const Text(
                      'Pune Fair Wage Index Benchmark: ₹1,500/day',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                children: [
                  CircleAvatar(radius: 4, backgroundColor: AppColors.secondary),
                  SizedBox(width: 4),
                  Text(
                    'Fair Base',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 150,
            child: Stack(
              children: [
                // Benchmark Reference Line (1500)
                Positioned(
                  top: 75,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 1.5,
                    color: AppColors.secondary.withValues(alpha: 0.3),
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: AppColors.outlineVariant),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'Min ₹1,500',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: List.generate(7, (i) {
                    final val = dayTotals[i];
                    final isOff = val <= 0;
                    final isPeak = val > 0 && val == maxDay;
                    final heightPercent = isOff ? 0.06 : (val / scaleBasis).clamp(0.12, 1.0);
                    final label = isOff
                        ? '-'
                        : (val >= 1000
                            ? '${(val / 1000).toStringAsFixed(1)}k'
                            : '₹${val.toInt()}');
                    return _buildChartBar(
                      label,
                      heightPercent,
                      dayNames[i],
                      isPeak: isPeak,
                      isOff: isOff,
                    );
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChartBar(String val, double heightPercent, String day, {bool isPeak = false, bool isOff = false}) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isPeak ? FontWeight.w800 : FontWeight.w600,
            color: isPeak ? AppColors.secondary : AppColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: 24,
          height: 100 * heightPercent,
          decoration: BoxDecoration(
            color: isPeak
                ? AppColors.secondary
                : (isOff ? AppColors.outlineVariant : AppColors.primary),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          day.tr(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: isPeak ? FontWeight.w800 : FontWeight.w600,
            color: isPeak ? AppColors.secondary : (isOff ? AppColors.outline : AppColors.primary),
          ),
        ),
      ],
    );
  }

  Widget _buildWelfareFundSection({
    required String workerName,
    required String guildId,
    required double periodEarnings,
    required String workerId,
    WorkerInsuranceModel? insurance,
    List<Map<String, dynamic>> welfareBenefits = const [],
  }) {
    final int cessAccrued = (periodEarnings * 0.02).round();
    final String cessBadge = cessAccrued > 0 ? '+₹$cessAccrued this mo' : '₹0 this mo';

    final bool isApproved = insurance?.isApproved ?? false;
    final bool isPending = insurance?.isPendingApproval ?? false;
    final bool isCancelled = insurance?.isCancelled ?? false;
    final bool isRejected = insurance?.isRejected ?? false;
    final bool canApply = insurance == null || insurance.isNotApplied || isRejected;

    const headerBadgeBg = AppColors.tertiaryContainer;
    const headerBadgeBorder = AppColors.tertiaryFixed;
    const headerBadgeText = AppColors.onTertiaryContainer;
    const headerBadgeLabel = '100% Protected';

    final coverageAmountFormatted = '₹${(insurance?.coverageAmount ?? 500000.0).toStringAsFixed(0)}';
    final policyNoDisplay = (insurance != null && insurance.policyNumber.startsWith('POL-'))
        ? insurance.policyNumber
        : (insurance?.maskedPolicyNumber ?? 'Pending Issuance');
    final provider = insurance?.providerName ?? 'Maharashtra State Cooperative Labour Federation Welfare Pool';

    String bannerText;
    IconData bannerIcon;
    Color bannerIconColor;
    if (isApproved) {
      bannerText = 'Policy Approved & Active (${insurance?.formattedSerial ?? ''}) — No further application required.';
      bannerIcon = Icons.verified_user_outlined;
      bannerIconColor = AppColors.onTertiaryContainer;
    } else if (isPending) {
      bannerText = 'Group insurance request (${insurance?.formattedSerial ?? ''}) submitted. Awaiting Federation Admin analysis & serial policy issuance.';
      bannerIcon = Icons.hourglass_top_rounded;
      bannerIconColor = AppColors.onWarningContainer;
    } else if (isCancelled) {
      bannerText = 'Your group policy (${insurance?.policyNumber ?? ''}) was paused/cancelled by Federation Admin. Contact Admin to restart it.';
      bannerIcon = Icons.pause_circle_outline;
      bannerIconColor = AppColors.error;
    } else if (isRejected) {
      bannerText = 'Previous application was declined (${insurance?.adminRemarks ?? 'See remarks'}). You can re-apply below.';
      bannerIcon = Icons.error_outline;
      bannerIconColor = AppColors.error;
    } else {
      bannerText = 'Artisan group welfare insurance available. Submit your application below to get covered up to ₹5,00,000.';
      bannerIcon = Icons.info_outline;
      bannerIconColor = AppColors.secondary;
    }

    String insuranceCardBadge;
    String insuranceCardDesc;
    if (isApproved) {
      insuranceCardBadge = 'Active Policy';
      insuranceCardDesc = '$provider\nPolicy No: $policyNoDisplay • Serial: ${insurance?.formattedSerial ?? 'REQ-0001'}\nHelpline: ${insurance?.claimSupportPhone ?? "1800-266-9090"}';
    } else if (isPending) {
      insuranceCardBadge = 'Pending Approval';
      insuranceCardDesc = '$provider\nRequest: ${insurance?.formattedSerial ?? 'Queued'} • Policy: Awaiting Admin Serial Issuance';
    } else if (isCancelled) {
      insuranceCardBadge = 'Cancelled by Admin';
      insuranceCardDesc = '$provider\nPolicy No: $policyNoDisplay • Reason: ${insurance?.adminRemarks ?? 'Paused by Admin'}';
    } else if (isRejected) {
      insuranceCardBadge = 'Rejected';
      insuranceCardDesc = '$provider\nReason: ${insurance?.adminRemarks ?? 'Declined by Admin'}';
    } else {
      insuranceCardBadge = 'Not Applied';
      insuranceCardDesc = '$provider\n100% Federation sponsored medical and accident cover for registered artisans.';
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.verified, color: AppColors.onTertiaryContainer, size: 18),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Partner Welfare & Protection'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '$workerName • ShramSetu Member #$guildId',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: headerBadgeBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: headerBadgeBorder),
                ),
                child: Text(
                  headerBadgeLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: headerBadgeText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // External Provider Integration / Status Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: Row(
              children: [
                Icon(bannerIcon, size: 14, color: bannerIconColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    bannerText,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          _buildWelfareCard(
            icon: Icons.health_and_safety,
            iconColor: isApproved ? const Color(0xFF0284C7) : (isPending ? const Color(0xFFE65100) : const Color(0xFF6B7280)),
            iconBgColor: isApproved ? const Color(0xFFE0F2FE) : (isPending ? const Color(0xFFFFF3E0) : const Color(0xFFF3F4F6)),
            title: insurance?.coverageType ?? 'Accidental & Health Insurance',
            badge: insuranceCardBadge,
            amount: coverageAmountFormatted,
            desc: insuranceCardDesc,
          ),
          if (canApply) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => _handleApplyForInsurance(workerId),
                icon: const Icon(Icons.security, size: 16),
                label: const Text(
                  'Apply for ₹5,00,000 Group Insurance',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          _buildWelfareCard(
            icon: Icons.savings,
            iconColor: const Color(0xFFB45309),
            iconBgColor: const Color(0xFFFEF3C7),
            title: 'Welfare Cess Accrued',
            badge: cessBadge,
            desc: 'Held securely in Cooperative Labour Federation Emergency Reserve.'.tr(),
          ),
          const SizedBox(height: 8),
          _buildWelfareCard(
            icon: Icons.elderly,
            iconColor: const Color(0xFF6D28D9),
            iconBgColor: const Color(0xFFEDE9FE),
            title: 'Micro-Pension (PMSYM)',
            badge: 'Auto-Draft',
            desc: '₹100/mo matched 1:1 by Central Union Subsidy.',
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final loan = _findLatestToolLoan(welfareBenefits);
              final loanStatus = (loan?['status']?.toString().toUpperCase() ?? '');
              final isLoanPending = loanStatus == 'PENDING' || loanStatus == 'UNDER_REVIEW';
              final isLoanApproved = loanStatus == 'APPROVED' || loanStatus == 'DISBURSED' || loanStatus == 'ACTIVE';
              final isLoanRejected = loanStatus == 'REJECTED';
              final loanAmtNum = double.tryParse(loan?['amount']?.toString() ?? '0') ?? 0;
              final loanAmtLabel = loanAmtNum > 0 ? '₹${loanAmtNum.toStringAsFixed(0)}' : 'Up to ₹20k';

              String badgeLabel = 'Eligible';
              Color badgeBg = AppColors.tertiaryContainer;
              Color badgeText = AppColors.onTertiaryContainer;
              String descText = '0% interest cooperative loan for approved trade tools. Tap to apply.';
              String hintText = 'Apply Now →';

              if (isLoanPending) {
                badgeLabel = 'Pending Review';
                badgeBg = const Color(0xFFFFF3E0);
                badgeText = const Color(0xFFE65100);
                descText = '0% loan request submitted to Federation Admin.\n${loan?['description'] ?? ''}';
                hintText = 'View Request Status →';
              } else if (isLoanApproved) {
                badgeLabel = loanStatus == 'DISBURSED' ? 'Disbursed' : 'Approved';
                badgeBg = AppColors.tertiaryContainer;
                badgeText = AppColors.onTertiaryContainer;
                final rem = loan?['admin_remarks']?.toString().trim();
                descText = (rem != null && rem.isNotEmpty)
                    ? '0% Cooperative Loan Approved • $rem'
                    : '0% Cooperative Loan Approved by Federation Admin.';
                hintText = 'View Loan Details →';
              } else if (isLoanRejected) {
                badgeLabel = 'Re-apply Allowed';
                badgeBg = AppColors.errorContainer;
                badgeText = AppColors.error;
                final rem = loan?['admin_remarks']?.toString().trim();
                descText = (rem != null && rem.isNotEmpty)
                    ? 'Previous request declined ($rem). Tap to submit revised application.'
                    : 'Previous request declined. Tap to re-apply.';
                hintText = 'Re-apply →';
              }

              return _buildWelfareCard(
                icon: Icons.handyman,
                iconColor: const Color(0xFFAC3400),
                iconBgColor: const Color(0xFFFFEDD5),
                title: 'Tool Upgrade Loan',
                badge: badgeLabel,
                badgeBg: badgeBg,
                badgeTextColor: badgeText,
                amount: loanAmtLabel,
                desc: descText,
                actionHint: hintText,
                onTap: () => _handleToolLoanCardTap(workerId, loan),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildWelfareCard({
    required IconData icon,
    required Color iconColor,
    required Color iconBgColor,
    required String title,
    required String badge,
    String? amount,
    required String desc,
    Color? badgeBg,
    Color? badgeTextColor,
    String? actionHint,
    VoidCallback? onTap,
  }) {
    final cardContent = Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: onTap != null ? AppColors.primary.withValues(alpha: 0.25) : AppColors.outlineVariant,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconBgColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: iconColor, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: badgeBg ?? AppColors.tertiaryContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        badge,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: badgeTextColor ?? AppColors.onTertiaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
                if (amount != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    amount,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  desc,
                  style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                ),
                if (actionHint != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    actionHint,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return cardContent;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: cardContent,
      ),
    );
  }

  Map<String, dynamic>? _findLatestToolLoan(List<Map<String, dynamic>> benefits) {
    for (final item in benefits) {
      final tp = (item['type']?.toString().toLowerCase() ?? '');
      if (tp.contains('tool') || tp.contains('loan')) {
        return item;
      }
    }
    return null;
  }

  Future<void> _handleDownloadTaxSlip({
    required WorkerProfile worker,
    required double periodEarnings,
    required int periodJobsCount,
    required List<_SettledPayoutItem> periodItems,
    WorkerInsuranceModel? insurance,
    Map<String, dynamic>? toolLoan,
  }) async {
    setState(() => _isDownloadingSlip = true);
    try {
      final slipItems = periodItems
          .map(
            (i) => EarningsSlipPayoutItem(
              title: i.title,
              bookingId: i.bookingId,
              subtitle: i.subtitle,
              amount: i.amount,
              date: i.date,
            ),
          )
          .toList();
      final fileName = await WorkerEarningsSlipService.downloadOrPrintSlip(
        worker: worker,
        periodLabel: _periodTitle,
        periodEarnings: periodEarnings,
        periodJobsCount: periodJobsCount,
        items: slipItems,
        insurance: insurance,
        toolLoan: toolLoan,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF2E7D32),
            content: Text('✓ Tax & Earnings Slip ready: $fileName'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.error,
            content: Text('Failed to generate earnings slip: $e'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isDownloadingSlip = false);
      }
    }
  }

  Future<void> _handleToolLoanCardTap(
    String workerId,
    Map<String, dynamic>? existingLoan,
  ) async {
    final existingStatus = (existingLoan?['status']?.toString().toUpperCase() ?? '');
    if (existingLoan != null &&
        existingStatus != 'REJECTED' &&
        existingStatus != 'CANCELLED') {
      final amt = double.tryParse(existingLoan['amount']?.toString() ?? '0') ?? 0;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.handyman, color: Color(0xFFAC3400)),
              SizedBox(width: 8),
              Expanded(child: Text('Tool Upgrade Loan Status', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Loan Amount: ₹${amt.toStringAsFixed(0)} (0% Interest)', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text('Status: $existingStatus'),
              const SizedBox(height: 6),
              Text('Details: ${existingLoan['description'] ?? 'Approved Trade Tools'}'),
              if ((existingLoan['admin_remarks']?.toString().trim().isNotEmpty ?? false)) ...[
                const SizedBox(height: 8),
                Text(
                  'Admin Remarks: ${existingLoan['admin_remarks']}',
                  style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.primary),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      );
      return;
    }

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _ToolLoanApplicationDialog(),
    );
    if (result == null) return;

    try {
      await DI.workerRepo.applyForToolLoan(
        workerId: workerId,
        amount: (result['amount'] as num).toDouble(),
        purpose: result['purpose']?.toString() ?? '',
        toolCategory: result['category']?.toString(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF2E7D32),
            content: Text('✓ Tool Upgrade Loan application submitted! Sent to Federation Admin for approval.'),
          ),
        );
        _refreshData();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.error,
            content: Text('Failed to submit loan request: $e'),
          ),
        );
      }
    }
  }

  Future<void> _handleApplyForInsurance(String workerId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.health_and_safety, color: AppColors.primary),
            SizedBox(width: 8),
            Text('Apply for Welfare Insurance', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enroll in the Maharashtra State Cooperative Labour Federation Group Insurance Plan:',
              style: TextStyle(fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Column(
                children: [
                  Row(
                    children: [
                      Icon(Icons.check, size: 16, color: Color(0xFF2E7D32)),
                      SizedBox(width: 8),
                      Expanded(child: Text('₹5,00,000 Accidental & Hospitalization Cover', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                    ],
                  ),
                  SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.check, size: 16, color: Color(0xFF2E7D32)),
                      SizedBox(width: 8),
                      Expanded(child: Text('100% Federation Funded (Zero Premium)', style: TextStyle(fontSize: 12))),
                    ],
                  ),
                  SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.check, size: 16, color: Color(0xFF2E7D32)),
                      SizedBox(width: 8),
                      Expanded(child: Text('24x7 Emergency Claim Helpline 1800-266-9090', style: TextStyle(fontSize: 12))),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Your application will be sent to the Federation Admin for verification and official policy number assignment.',
              style: TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Submit Application'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await DI.workerRepo.applyForInsurance(workerId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF2E7D32),
              content: Text('✓ Insurance application submitted! Pending Federation Admin approval.'),
            ),
          );
          _refreshData();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: AppColors.error,
              content: Text('Failed to submit application: $e'),
            ),
          );
        }
      }
    }
  }
}

class _ToolLoanApplicationDialog extends StatefulWidget {
  const _ToolLoanApplicationDialog();

  @override
  State<_ToolLoanApplicationDialog> createState() => _ToolLoanApplicationDialogState();
}

class _ToolLoanApplicationDialogState extends State<_ToolLoanApplicationDialog> {
  final _amountController = TextEditingController(text: '10000');
  final _purposeController = TextEditingController();
  String _selectedCategory = 'Approved Trade Tools';
  double _selectedPreset = 10000;

  static const List<String> _categories = [
    'Approved Trade Tools',
    'Electrical Diagnostic & Safety Kit',
    'Plumbing & Pipe Fitting Equipment',
    'Carpentry Power Tools',
    'Painting & Spray Equipment',
  ];

  @override
  void dispose() {
    _amountController.dispose();
    _purposeController.dispose();
    super.dispose();
  }

  void _selectPreset(double amt) {
    setState(() {
      _selectedPreset = amt;
      _amountController.text = amt.toStringAsFixed(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.handyman, color: Color(0xFFAC3400)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Apply for Tool Upgrade Loan',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '0% interest cooperative equipment finance up to ₹20,000 for verified artisans.',
                style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [5000.0, 10000.0, 15000.0, 20000.0].map((amt) {
                  final selected = _selectedPreset == amt;
                  return ChoiceChip(
                    label: Text('₹${amt.toStringAsFixed(0)}'),
                    selected: selected,
                    onSelected: (_) => _selectPreset(amt),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Loan Amount (₹1,000 – ₹20,000) *',
                  prefixText: '₹ ',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) {
                  final parsed = double.tryParse(v.trim());
                  if (parsed != null) {
                    setState(() => _selectedPreset = parsed);
                  }
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _selectedCategory,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Tool Category',
                  border: OutlineInputBorder(),
                ),
                items: _categories
                    .map((c) => DropdownMenuItem(value: c, child: Text(c, style: const TextStyle(fontSize: 13))))
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedCategory = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _purposeController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Tools / Equipment Needed *',
                  hintText: 'e.g. Digital clamp meter, rotary hammer drill & insulated toolkit',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
          ),
          onPressed: () {
            final amt = double.tryParse(_amountController.text.trim()) ?? 0;
            final purpose = _purposeController.text.trim();
            if (amt < 1000 || amt > 20000) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Please enter an amount between ₹1,000 and ₹20,000.')),
              );
              return;
            }
            if (purpose.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Please describe the tools you plan to upgrade.')),
              );
              return;
            }
            Navigator.pop(context, {
              'amount': amt,
              'category': _selectedCategory,
              'purpose': purpose,
            });
          },
          child: const Text('Submit Loan Request'),
        ),
      ],
    );
  }
}

