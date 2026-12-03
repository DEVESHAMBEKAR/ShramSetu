import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../data/models/worker_models.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/utils/order_id_formatter.dart';
import 'worker_job_detail_screen.dart';
import '../widgets/worker_bank_update_dialog.dart';

class WorkerJobRequestsScreen extends StatefulWidget {
  const WorkerJobRequestsScreen({super.key});

  @override
  State<WorkerJobRequestsScreen> createState() => _WorkerJobRequestsScreenState();
}

class _WorkerJobRequestsScreenState extends State<WorkerJobRequestsScreen> {
  late Future<List<JobRequest>> _jobsFuture;
  WorkerProfile? _workerProfile;
  StreamSubscription<List<JobRequest>>? _jobsSub;
  Timer? _pollingTimer;

  @override
  void initState() {
    super.initState();
    _jobsFuture = DI.workerRepo.getWorkerBookings();
    _loadWorkerProfile();
    _jobsSub = DI.workerRepo.watchWorkerBookings().listen(
      (jobs) {
        if (mounted) {
          setState(() {
            _jobsFuture = Future.value(jobs);
          });
        }
      },
      onError: (_) {},
    );
    _pollingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _refresh();
    });
  }

  Future<void> _loadWorkerProfile() async {
    try {
      final user = await DI.authRepo.getCurrentUser();
      final profile = await DI.workerRepo.getWorkerProfile(user?.id ?? 'mock-worker-id');
      if (mounted) setState(() => _workerProfile = profile);
    } catch (_) {}
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _jobsSub?.cancel();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _jobsFuture = DI.workerRepo.getWorkerBookings();
    });
    _loadWorkerProfile();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white.withValues(alpha: 0.95),
        elevation: 0,
        scrolledUnderElevation: 1,
        titleSpacing: AppSpacing.marginMobile,
        title: const Text(
          'Active & Queued Jobs',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppColors.primary,
            letterSpacing: -0.4,
          ),
        ),
      ),
      body: FutureBuilder<List<JobRequest>>(
        future: _jobsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: AppColors.primary));
          }
          final jobs = snapshot.data ?? [];
          final bankLocked = _workerProfile?.requiresBankVerificationForWork == true;

          return Column(
            children: [
              if (bankLocked && _workerProfile != null) _buildBankLockBanner(_workerProfile!),
              Expanded(
                child: jobs.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: AppColors.outlineVariant.withValues(alpha: 0.5),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.assignment_outlined, size: 36, color: AppColors.onSurfaceVariant),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'No active job requests',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'New customer bookings will appear here instantly',
                              style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        color: AppColors.primary,
                        onRefresh: () async => _refresh(),
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.marginMobile,
                            vertical: AppSpacing.spacingSm,
                          ),
                          itemCount: jobs.length,
                          itemBuilder: (context, index) {
                            final job = jobs[index];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _buildJobCard(job),
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBankLockBanner(WorkerProfile worker) {
    final missing = !worker.hasBankDetails;
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.marginMobile,
        AppSpacing.spacingSm,
        AppSpacing.marginMobile,
        4,
      ),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFFB74D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance_outlined, color: Color(0xFFE65100), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  missing
                      ? 'Bank Account Missing — New Jobs Blocked'
                      : 'Bank Verification Pending — New Jobs Blocked',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: Color(0xFFBF360C),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            missing
                ? 'As a verified worker, please add your payout bank account & passbook. You cannot accept new jobs until Federation Admin verifies it.'
                : 'Your bank details are under Federation Admin review. You cannot accept new jobs until approved.',
            style: const TextStyle(fontSize: 12, color: Color(0xFF5D4037), height: 1.35),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => showWorkerBankUpdatePopup(
                context,
                worker: worker,
                onSaved: _refresh,
              ),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: Text(missing ? 'Add Bank Account Now' : 'View / Update Bank Details'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE65100),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJobCard(JobRequest job) {
    final bankLocked = (_workerProfile?.requiresBankVerificationForWork ?? false) &&
        job.status == BookingStatus.pending;
    return GestureDetector(
      onTap: () {
        if (bankLocked && _workerProfile != null) {
          showWorkerBankUpdatePopup(
            context,
            worker: _workerProfile!,
            onSaved: _refresh,
          );
          return;
        }
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => WorkerJobDetailScreen(jobId: job.id)),
        ).then((_) => _refresh());
      },
      child: Container(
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
                Flexible(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.bookingStatusContainer(job.status),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          job.status.name.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppColors.bookingStatusTextColor(job.status),
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          OrderIdFormatter.display(job.id),
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '₹${job.totalAmount.toInt()}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              job.customerName,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              job.serviceName,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.near_me, size: 14, color: AppColors.onSurfaceVariant),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    job.customerLocation,
                    style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      const Icon(Icons.schedule, size: 13, color: AppColors.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '${job.date} • ${job.time}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Row(
                  children: [
                    Text(
                      'Open Job',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 16, color: AppColors.primary),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
