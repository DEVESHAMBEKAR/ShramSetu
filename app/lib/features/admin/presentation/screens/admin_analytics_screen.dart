import 'package:flutter/material.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/models/fairmatch_models.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../worker/data/models/worker_models.dart';
import '../../data/models/admin_models.dart';
import 'admin_demand_forecast_screen.dart';

class _AnalyticsSnapshot {
  final Map<String, dynamic> fairMatchSummary;
  final Map<String, dynamic> forecastSummary;
  final List<AdminService> services;
  final List<JobRequest> bookings;
  final List<PaymentRecord> payments;
  final List<WorkerProfile> workers;

  const _AnalyticsSnapshot({
    required this.fairMatchSummary,
    required this.forecastSummary,
    required this.services,
    required this.bookings,
    required this.payments,
    required this.workers,
  });
}

class AdminAnalyticsScreen extends StatefulWidget {
  const AdminAnalyticsScreen({super.key});

  @override
  State<AdminAnalyticsScreen> createState() => _AdminAnalyticsScreenState();
}

class _AdminAnalyticsScreenState extends State<AdminAnalyticsScreen> {
  late Future<_AnalyticsSnapshot> _snapshotFuture;
  String? _selectedServiceId;
  List<FairMatchResult>? _liveMatchResults;
  bool _isRunningMatch = false;
  String? _matchError;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _snapshotFuture = _loadRealSnapshot();
    });
  }

  Future<_AnalyticsSnapshot> _loadRealSnapshot() async {
    final fairMatchSummary = await DI.fairMatchRepo.getFairMatchAnalyticsSummary();
    final forecastSummary = await DI.demandForecastService.getForecastingAnalyticsSummary();
    final services = await DI.adminRepo.getServices();
    final bookings = await DI.adminRepo.getBookings();
    final payments = await DI.adminRepo.getPayments();
    final workers = await DI.adminRepo.getWorkers();

    if (_selectedServiceId == null && services.isNotEmpty) {
      _selectedServiceId = services.first.id;
    }

    return _AnalyticsSnapshot(
      fairMatchSummary: fairMatchSummary,
      forecastSummary: forecastSummary,
      services: services,
      bookings: bookings,
      payments: payments,
      workers: workers,
    );
  }

  Future<void> _runLiveFairMatchTest() async {
    final svcId = _selectedServiceId;
    if (svcId == null || svcId.isEmpty) return;

    setState(() {
      _isRunningMatch = true;
      _matchError = null;
    });
    try {
      final results = await DI.fairMatchRepo.recommendWorkers(
        serviceId: svcId,
        limit: 10,
      );
      final refreshedSummary = await DI.fairMatchRepo.getFairMatchAnalyticsSummary();
      if (mounted) {
        setState(() {
          _liveMatchResults = results;
          _isRunningMatch = false;
          _snapshotFuture = _snapshotFuture.then((prev) => _AnalyticsSnapshot(
                fairMatchSummary: refreshedSummary,
                forecastSummary: prev.forecastSummary,
                services: prev.services,
                bookings: prev.bookings,
                payments: prev.payments,
                workers: prev.workers,
              ));
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isRunningMatch = false;
          _matchError = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface.withValues(alpha: 0.9),
        elevation: 1,
        title: Text('Platform Analytics', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.primary),
            onPressed: _refresh,
            tooltip: 'Refresh Live DB Metrics',
          ),
        ],
      ),
      body: FutureBuilder<_AnalyticsSnapshot>(
        future: _snapshotFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: AppColors.primary));
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 42, color: AppColors.error),
                    const SizedBox(height: 8),
                    Text('Failed to load live analytics: ${snapshot.error}', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    ElevatedButton(onPressed: _refresh, child: const Text('Retry')),
                  ],
                ),
              ),
            );
          }

          final data = snapshot.data!;
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppSpacing.marginMobile),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildDemandHeroCard(context, data),
                  const SizedBox(height: AppSpacing.spacingLg),
                  Text(
                    'Cooperative AI & Research Intelligence',
                    style: AppTypography.titleLg.copyWith(color: AppColors.primary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Live database inference engines evaluated against real cooperative records.',
                    style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 11),
                  ),
                  const SizedBox(height: AppSpacing.spacingSm),
                  _buildFairMatchModelCard(data),
                  const SizedBox(height: 12),
                  _buildDemandForecastModelCard(data),
                  const SizedBox(height: AppSpacing.spacingLg),
                  Text('Growth Overview', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
                  const SizedBox(height: AppSpacing.spacingSm),
                  _buildMonthlyBookingsCard(data.bookings),
                  const SizedBox(height: AppSpacing.spacingLg),
                  Text('Revenue & Escrow', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
                  const SizedBox(height: AppSpacing.spacingSm),
                  _buildRevenueEscrowCard(data.payments),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDemandHeroCard(BuildContext context, _AnalyticsSnapshot data) {
    final activeWorkers = data.workers.where((w) => w.isVerified && w.isAvailable).length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: AppRadius.radiusXl,
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.secondaryFixed,
                    borderRadius: AppRadius.radiusSm,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.auto_awesome, size: 12, color: AppColors.secondary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'COOP RESEARCH AI • LIVE DB',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.labelSm.copyWith(
                            color: AppColors.secondary,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.show_chart, color: Colors.white, size: 20),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'AI Demand Forecasting',
            style: AppTypography.titleLg.copyWith(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Evaluates ${data.bookings.length} realized DB bookings against $activeWorkers verified active artisans with zero synthetic data injection.',
            style: AppTypography.bodySm.copyWith(color: Colors.white70, fontSize: 11),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.secondary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AdminDemandForecastScreen()),
                );
              },
              icon: const Icon(Icons.analytics_outlined, size: 16),
              label: const Text(
                'Launch Demand Forecasting Hub',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFairMatchModelCard(_AnalyticsSnapshot data) {
    final summary = data.fairMatchSummary;
    final totalEval = (summary['totalEvaluations'] as num?)?.toInt() ?? 0;
    final verifiedWorkers = (summary['verifiedActiveWorkers'] as num?)?.toInt() ??
        data.workers.where((w) => w.isVerified && w.isAvailable).length;
    final avgCand = ((summary['avgCandidates'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1);
    final avgMs = (summary['avgLatencyMs'] as num?)?.toInt() ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.radiusXl,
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
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: AppColors.secondaryFixed,
                        borderRadius: AppRadius.radiusMd,
                      ),
                      child: const Icon(Icons.hub_outlined, size: 16, color: AppColors.secondary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'FairMatch Engine',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary),
                          ),
                          Text(
                            'Operational Matching • Model fairmatch_v1',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.tertiaryContainer,
                  borderRadius: AppRadius.radiusSm,
                ),
                child: Text(
                  'SERVING ACTIVE',
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onTertiaryContainer,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Linear multi-factor objective function ranking strictly verified, available cooperative artisans from Supabase.',
            style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, fontSize: 11),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildFactorChip('Skill', '35%'),
              _buildFactorChip('Distance', '20%'),
              _buildFactorChip('Availability', '15%'),
              _buildFactorChip('Rating', '10%'),
              _buildFactorChip('Experience', '10%'),
              _buildFactorChip('Fairness', '10%'),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildFactorChip('Indexed Artisans', '$verifiedWorkers'),
              _buildFactorChip('DB Logs Recorded', '$totalEval'),
              _buildFactorChip('Avg Candidates', avgCand),
              _buildFactorChip('Avg Latency', '${avgMs}ms'),
            ],
          ),
          const Divider(height: 20),
          Text(
            'Live Database Ranking Evaluation',
            style: AppTypography.labelMd.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary),
          ),
          const SizedBox(height: 8),
          if (data.services.isEmpty)
            Text(
              'No active services configured in database yet.',
              style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 11),
            )
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                final dropdown = DropdownButtonFormField<String>(
                  initialValue: data.services.any((s) => s.id == _selectedServiceId)
                      ? _selectedServiceId
                      : data.services.first.id,
                  isDense: true,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Select Service from DB',
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(borderRadius: AppRadius.radiusMd),
                  ),
                  items: data.services
                      .map((s) => DropdownMenuItem(
                            value: s.id,
                            child: Text(
                              s.federationName != null && s.federationName!.isNotEmpty
                                  ? '${s.name} (${s.federationName})'
                                  : s.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ))
                      .toList(),
                  onChanged: (val) => setState(() => _selectedServiceId = val),
                );
                final runBtn = ElevatedButton.icon(
                  onPressed: _isRunningMatch ? null : _runLiveFairMatchTest,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                  icon: _isRunningMatch
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.play_arrow_rounded, size: 16),
                  label: const Text('Run Live Match', style: TextStyle(fontSize: 12)),
                );

                if (constraints.maxWidth < 420) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      dropdown,
                      const SizedBox(height: 8),
                      runBtn,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: dropdown),
                    const SizedBox(width: 8),
                    runBtn,
                  ],
                );
              },
            ),
            if (_matchError != null) ...[
              const SizedBox(height: 8),
              Text(_matchError!, style: const TextStyle(color: AppColors.error, fontSize: 11)),
            ],
            if (_liveMatchResults != null) ...[
              const SizedBox(height: 10),
              if (_liveMatchResults!.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLow,
                    borderRadius: AppRadius.radiusMd,
                  ),
                  child: const Text(
                    'No verified & available workers in the database matched this service.',
                    style: TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                  ),
                )
              else
                Column(
                  children: _liveMatchResults!.map((res) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainerLow,
                        borderRadius: AppRadius.radiusMd,
                        border: Border.all(color: AppColors.outlineVariant),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '#${res.rank} • ${res.worker.name}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.primary),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.tertiaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Score ${(res.totalScore * 100).toStringAsFixed(1)}%',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.onTertiaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Skill ${(res.features.skillScore * 100).toInt()}% • Dist ${(res.features.distanceScore * 100).toInt()}% • Avail ${(res.features.availabilityScore * 100).toInt()}% • Rating ${(res.features.ratingScore * 100).toInt()}% • Exp ${(res.features.experienceScore * 100).toInt()}% • Fair ${(res.features.fairnessScore * 100).toInt()}%',
                            style: const TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant),
                          ),
                          if (res.explanationTags.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              res.explanationTags.join(' • '),
                              style: const TextStyle(fontSize: 10, color: AppColors.primary, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ],
                      ),
                    );
                  }).toList(),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildDemandForecastModelCard(_AnalyticsSnapshot data) {
    final fs = data.forecastSummary;
    final mae = ((fs['mae'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2);
    final rmse = ((fs['rmse'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2);
    final hasEval = ((fs['mae'] as num?)?.toDouble() ?? 0.0) > 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.radiusXl,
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
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer,
                        borderRadius: AppRadius.radiusMd,
                      ),
                      child: const Icon(Icons.timeline_outlined, size: 16, color: AppColors.primary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Demand Forecasting',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.titleMd.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary),
                          ),
                          Text(
                            'Administrative Planning • Model demand_forecast_v1',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer,
                  borderRadius: AppRadius.radiusSm,
                ),
                child: Text('ADVISORY ONLY', style: AppTypography.labelSm.copyWith(color: AppColors.primary, fontSize: 9, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Holt-Winters Additive Exponential Smoothing over realized DB bookings (evaluated strictly without synthetic data fallback).',
            style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, fontSize: 11),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildFactorChip('Real Bookings', '${data.bookings.length}'),
              _buildFactorChip('Horizon', '${fs['defaultHorizonDays'] ?? 7} Days'),
              _buildFactorChip('MAE', hasEval ? mae : 'Awaiting History'),
              _buildFactorChip('RMSE', hasEval ? rmse : 'Awaiting History'),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.shield_outlined, size: 12, color: AppColors.outline),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Strict boundary: Zero synthetic chart fabrication or automatic wage/price modification',
                  style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 9),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMonthlyBookingsCard(List<JobRequest> bookings) {
    final now = DateTime.now();
    final List<({String label, int count})> buckets = [];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    for (int i = 5; i >= 0; i--) {
      final mDate = DateTime(now.year, now.month - i, 1);
      final count = bookings.where((b) {
        final dt = DateTime.tryParse(b.createdAt);
        if (dt == null) return false;
        return dt.year == mDate.year && dt.month == mDate.month;
      }).length;
      buckets.add((label: months[mDate.month - 1], count: count));
    }
    final maxCount = buckets.fold<int>(1, (m, b) => b.count > m ? b.count : m);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.radiusXl,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Monthly Bookings',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleMd.copyWith(color: AppColors.primary),
                ),
              ),
              const SizedBox(width: 8),
              Text('Total DB: ${bookings.length}', style: AppTypography.labelSm.copyWith(color: AppColors.outline)),
            ],
          ),
          const SizedBox(height: 16),
          if (bookings.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'No bookings recorded in database yet.',
                  style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                ),
              ),
            )
          else
            SizedBox(
              height: 140,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: buckets.map((b) {
                  final barH = (b.count / maxCount) * 86.0;
                  return Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text('${b.count}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primary)),
                      const SizedBox(height: 4),
                      Container(
                        width: 28,
                        height: barH.clamp(4.0, 86.0),
                        decoration: BoxDecoration(
                          color: b.count > 0 ? AppColors.primary : AppColors.outlineVariant,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(b.label, style: const TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant)),
                    ],
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRevenueEscrowCard(List<PaymentRecord> payments) {
    final totalVol = payments.fold<double>(0, (s, p) => s + p.amount);
    final releasedVol = payments
        .where((p) => p.escrowStatus == EscrowStatus.released || p.payoutStatus == 'RELEASED')
        .fold<double>(0, (s, p) => s + p.amount);
    final heldVol = payments
        .where((p) => p.escrowStatus == EscrowStatus.held)
        .fold<double>(0, (s, p) => s + p.amount);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadius.radiusXl,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Escrow Volume (Real DB)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.titleMd.copyWith(color: AppColors.primary),
                ),
              ),
              const SizedBox(width: 8),
              Text('${payments.length} txns', style: AppTypography.labelSm.copyWith(color: AppColors.outline)),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _buildMetricPill('Total Volume', '₹${totalVol.toStringAsFixed(0)}', AppColors.primary),
              _buildMetricPill('Escrow Held', '₹${heldVol.toStringAsFixed(0)}', const Color(0xFFB45309)),
              _buildMetricPill('Payouts Released', '₹${releasedVol.toStringAsFixed(0)}', const Color(0xFF16803B)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricPill(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: AppRadius.radiusMd,
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppColors.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }

  Widget _buildFactorChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: AppRadius.radiusSm,
        border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label: ', style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 10)),
          Text(value, style: AppTypography.labelSm.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold, fontSize: 10)),
        ],
      ),
    );
  }
}
