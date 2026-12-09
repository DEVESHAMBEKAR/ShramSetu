import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../data/models/worker_models.dart';
import '../../../../core/config/dependency_injection.dart';
import 'worker_job_detail_screen.dart';
import '../widgets/worker_bank_update_dialog.dart';
import '../widgets/worker_id_card_widget.dart';
import '../widgets/worker_top_app_bar_actions.dart';
import '../../../../core/localization/locale_controller.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/services/live_location_tracking_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/state_views.dart';

class WorkerDashboardScreen extends StatefulWidget {
  const WorkerDashboardScreen({super.key});

  @override
  State<WorkerDashboardScreen> createState() => _WorkerDashboardScreenState();
}

class _WorkerDashboardScreenState extends State<WorkerDashboardScreen> {
  late Future<List<dynamic>> _dataFuture;
  StreamSubscription<List<JobRequest>>? _jobsSub;
  bool _initialStreamHandled = false;

  @override
  void initState() {
    super.initState();
    _refreshData();
    _jobsSub = DI.workerRepo.watchWorkerBookings().listen(
      (_) {
        if (!_initialStreamHandled) {
          _initialStreamHandled = true;
          return;
        }
        if (mounted) _refreshData();
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _jobsSub?.cancel();
    super.dispose();
  }

  void _refreshData() {
    setState(() {
      _dataFuture = () async {
        final currentUser = await DI.authRepo.getCurrentUser();
        final userId = currentUser?.id ?? 'mock-worker-id';
        return Future.wait([
          DI.workerRepo.getWorkerProfile(userId),
          DI.workerRepo.getWorkerBookings(),
        ]);
      }();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) {
        return FutureBuilder<List<dynamic>>(
      future: _dataFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: AppColors.background,
            body: AppLoadingView(message: 'Loading partner dashboard...'),
          );
        }
        if (snapshot.hasError) {
          return Scaffold(
            backgroundColor: AppColors.background,
            body: AppErrorView(
              title: 'Unable to Load Dashboard',
              message: snapshot.error.toString(),
              onRetry: _refreshData,
            ),
          );
        }

        final worker = snapshot.data![0] as WorkerProfile;
        final allBookings = snapshot.data![1] as List<JobRequest>;
        final bankLocked = worker.requiresBankVerificationForWork;

        final activeRequests = allBookings
            .where((j) => j.status == BookingStatus.pending)
            .toList();
        final completedJobs = allBookings
            .where((j) => j.status == BookingStatus.completed)
            .toList();

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: _buildAppBar(worker),
          body: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async {
              _refreshData();
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.marginMobile,
                vertical: AppSpacing.spacingSm,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (bankLocked) ...[
                        _buildBankVerificationLockBanner(worker),
                        const SizedBox(height: AppSpacing.spacingMd),
                      ],
                      _buildIdentityAndDutyCard(worker),
                      const SizedBox(height: AppSpacing.spacingMd),
                      if (activeRequests.isNotEmpty && worker.isAvailable && !bankLocked) ...[
                        _buildUrgentJobAlertCard(activeRequests.first),
                        const SizedBox(height: AppSpacing.spacingMd),
                      ],
                      _buildPerformanceGrid(
                        worker,
                        completedJobsCount: worker.completedJobs > completedJobs.length
                            ? worker.completedJobs
                            : completedJobs.length,
                        activeQueueCount: activeRequests.length,
                      ),
                      const SizedBox(height: AppSpacing.spacingMd),
                      _buildCompletedSchedule(completedJobs),
                      const SizedBox(height: AppSpacing.spacingMd),
                      _buildWelfareBanner(),
                      const SizedBox(height: 90),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(WorkerProfile worker) {
    return AppBar(
      backgroundColor: Colors.white.withValues(alpha: 0.96),
      elevation: 0,
      scrolledUnderElevation: 1,
      shadowColor: Colors.black.withValues(alpha: 0.06),
      titleSpacing: AppSpacing.marginMobile,
      title: Row(
        children: [
          Image.asset(
            'assets/images/logo.jpg',
            height: 32,
            width: 32,
            fit: BoxFit.contain,
          ),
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
                    Flexible(
                      child: Text(
                        '${worker.guildName.toUpperCase()} • ${worker.formattedWorkerId}',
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
                  'Partner Hub'.tr(),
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
          showAvatar: true,
        ),
      ],
    );
  }

  Widget _buildBankVerificationLockBanner(WorkerProfile worker) {
    final missingBank = !worker.hasBankDetails;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: missingBank ? const Color(0xFFFFEBEE) : const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: missingBank ? AppColors.error.withValues(alpha: 0.45) : const Color(0xFFFFB74D),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.account_balance_outlined,
                color: missingBank ? AppColors.error : const Color(0xFFE65100),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  missingBank
                      ? 'Bank Account Missing — Work Paused'
                      : 'Bank & Passbook Verification Pending',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: missingBank ? AppColors.error : const Color(0xFFBF360C),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            missingBank
                ? 'Please update your payout Bank Account details and Passbook copy. You cannot go online or accept work until verified by your Federation Admin.'
                : 'Your bank details are submitted for inspection. Work & job dispatch unlock automatically once your Federation Admin verifies your passbook.',
            style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant, height: 1.3),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: missingBank ? AppColors.error : const Color(0xFFE65100),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () async {
                final saved = await showWorkerBankUpdatePopup(
                  context,
                  worker: worker,
                  onSaved: _refreshData,
                );
                if (saved && mounted) _refreshData();
              },
              icon: const Icon(Icons.edit_note, size: 18),
              label: Text(missingBank ? 'Update Bank Details & Passbook' : 'View / Update Bank Details'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIdentityAndDutyCard(WorkerProfile worker) {
    final bankLocked = worker.requiresBankVerificationForWork;
    final isOnline = !bankLocked && worker.isAvailable;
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
            children: [
              Stack(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.surfaceContainerLow,
                      border: Border.all(color: AppColors.background, width: 2),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: worker.profileImage.isNotEmpty
                        ? Image.network(
                            worker.profileImage,
                            fit: BoxFit.cover,
                            errorBuilder: (ctx, err, stack) => const Icon(Icons.person, color: AppColors.onSurfaceVariant, size: 28),
                          )
                        : const Icon(Icons.person, color: AppColors.onSurfaceVariant, size: 28),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: AppColors.onTertiaryContainer,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(Icons.check, size: 11, color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: AppSpacing.spacingSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            worker.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                              letterSpacing: -0.3,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.tertiaryContainer,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'PRO',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: AppColors.onTertiaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${worker.skills.isNotEmpty ? worker.skills.join(', ') : 'Master Artisan'} • Pipe Specialist',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            border: Border.all(color: AppColors.outlineVariant),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.verified, size: 13, color: AppColors.onTertiaryContainer),
                              SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  'ITI Certified',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            border: Border.all(color: AppColors.outlineVariant),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'ID ${worker.formattedWorkerId}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: 'Digital Worker ID Card',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => showWorkerIdCardModal(context, worker),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      border: Border.all(color: AppColors.outlineVariant),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.badge_outlined, color: AppColors.primary, size: 20),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.spacingSm),
          GestureDetector(
            onTap: bankLocked
                ? () async {
                    final saved = await showWorkerBankUpdatePopup(
                      context,
                      worker: worker,
                      onSaved: _refreshData,
                    );
                    if (saved && mounted) _refreshData();
                  }
                : null,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.background,
                border: Border.all(color: AppColors.outlineVariant),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: isOnline ? AppColors.onTertiaryContainer : AppColors.onSurfaceVariant,
                            shape: BoxShape.circle,
                            boxShadow: isOnline
                                ? [
                                    BoxShadow(
                                      color: AppColors.onTertiaryContainer.withValues(alpha: 0.4),
                                      blurRadius: 6,
                                      spreadRadius: 2,
                                    )
                                  ]
                                : null,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    bankLocked ? 'BANK LOCKED' : (isOnline ? 'ONLINE' : 'OFFLINE').tr(),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: bankLocked
                                          ? AppColors.error
                                          : (isOnline ? AppColors.onTertiaryContainer : AppColors.onSurfaceVariant),
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      bankLocked
                                          ? ' • Verify bank account'
                                          : (isOnline ? ' • Receiving Jobs in ${worker.serviceLocation}' : ' • On Break'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.onSurfaceVariant,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 1),
                              Text(
                                bankLocked
                                    ? 'Update & verify Bank Passbook to enable duty mode'
                                    : (isOnline ? '3.5 km priority radius • Instant alerts' : 'Tap switch to resume shifts'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () async {
                      if (bankLocked) {
                        final saved = await showWorkerBankUpdatePopup(
                          context,
                          worker: worker,
                          onSaved: _refreshData,
                        );
                        if (saved && mounted) _refreshData();
                        return;
                      }
                      await DI.workerRepo.updateWorkerAvailability(worker.id, !worker.isAvailable);
                      _refreshData();
                    },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 52,
                    height: 28,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: isOnline ? AppColors.primary : AppColors.outlineVariant,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    alignment: isOnline ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isOnline ? Icons.check : Icons.close,
                        size: 14,
                        color: isOnline ? AppColors.onTertiaryContainer : AppColors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        ],
      ),
    );
  }

  Widget _buildUrgentJobAlertCard(JobRequest request) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.warningContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.bolt, size: 14, color: AppColors.onWarningContainer),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'URGENT DISPATCH • ${request.distanceKm}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.onWarningContainer,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.schedule, size: 13, color: AppColors.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text(
                    request.createdAt,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.customerName,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(Icons.near_me, size: 14, color: AppColors.primary),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            request.customerLocation,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  border: Border.all(color: AppColors.outlineVariant),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '₹${request.totalAmount.toInt()}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const Text(
                      '100% PAYOUT',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: AppColors.onTertiaryContainer,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              border: Border.all(color: AppColors.surfaceContainerLow),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: AppColors.outlineVariant),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(Icons.plumbing, size: 15, color: AppColors.primary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        request.serviceName,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_today, size: 13, color: AppColors.onSurfaceVariant),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              '${request.date} • ${request.time}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Fixed Price',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.tertiaryContainer.withValues(alpha: 0.7),
              border: Border.all(color: AppColors.onTertiaryContainer.withValues(alpha: 0.2)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.verified, size: 16, color: AppColors.onTertiaryContainer),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Zero platform commission. Direct UPI settlement in 10 mins.',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: () async {
                try {
                  final acceptedWorkerId = request.workerId ??
                      LocalStorageService.getString('active_worker_id') ??
                      LocalStorageService.getString('worker_user_id') ??
                      (await DI.authRepo.getCurrentUser())?.id;
                  await DI.workerRepo.updateBookingStatus(request.id, BookingStatus.accepted);
                  if (acceptedWorkerId != null && acceptedWorkerId.isNotEmpty) {
                    await LiveLocationTrackingService.instance.captureAcceptOrigin(
                      workerId: acceptedWorkerId,
                      bookingId: request.id,
                    );
                  }
                  if (!context.mounted) return;
                  _refreshData();
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => WorkerJobDetailScreen(jobId: request.id)),
                  );
                  if (mounted) _refreshData();
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Failed to accept job: $e')),
                    );
                  }
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.onPrimary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Accept Job'.tr(),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        await DI.workerRepo.updateBookingStatus(request.id, BookingStatus.rejected);
                        if (mounted) _refreshData();
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Failed to update status: $e')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.redo, size: 15, color: AppColors.onSurfaceVariant),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Pass to Guild'.tr(),
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      side: const BorderSide(color: AppColors.outlineVariant),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: OutlinedButton.icon(
                    onPressed: () {},
                    icon: const Icon(Icons.call, size: 15, color: AppColors.onSurfaceVariant),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Call Society',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      side: const BorderSide(color: AppColors.outlineVariant),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPerformanceGrid(
    WorkerProfile worker, {
    int completedJobsCount = 0,
    int activeQueueCount = 0,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'TODAY\'S PERFORMANCE',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Worker ID: ${worker.formattedWorkerId}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: MediaQuery.of(context).size.width >= 960 ? 4 : 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: 146.0 * MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.35),
          ),
          children: [
            _buildMetricCard(
              title: "Today's Earnings".tr(),
              icon: Icons.payments_outlined,
              iconColor: AppColors.onTertiaryContainer,
              mainValue: '₹${worker.earnings.toInt()}',
              badgeText: worker.earnings > 0 ? '+6% vs y\'day' : null,
              badgeColor: AppColors.onTertiaryContainer,
              badgeBg: AppColors.tertiaryContainer,
              footer: 'Direct Escrow Payout',
            ),
            _buildMetricCard(
              title: 'Jobs Completed'.tr(),
              icon: Icons.engineering_outlined,
              iconColor: AppColors.primary,
              mainValue: activeQueueCount > 0
                  ? '$completedJobsCount / ${completedJobsCount + activeQueueCount}'
                  : '$completedJobsCount',
              showProgress: activeQueueCount > 0,
              footer: activeQueueCount > 0
                  ? '$activeQueueCount in queue for today'.tr()
                  : 'All shifts clear'.tr(),
            ),
            _buildMetricCard(
              title: 'Partner Rating'.tr(),
              icon: Icons.star,
              iconColor: AppColors.starRating,
              mainValue: worker.rating > 0 ? worker.rating.toStringAsFixed(1) : 'New',
              subValue: worker.rating > 0 ? '/ 5.0' : '',
              badgeText: '100% On-Time',
              badgeColor: AppColors.onTertiaryContainer,
              footer: worker.reviewCount > 0 ? '${worker.reviewCount} verified reviews' : 'No reviews yet',
            ),
            _buildMetricCard(
              title: 'Guild Standing'.tr(),
              icon: Icons.military_tech_outlined,
              iconColor: AppColors.primary,
              mainValue: 'Top 5%',
              badgeText: 'Gold Badge Tier',
              badgeColor: AppColors.primary,
              footer: worker.serviceLocation.isNotEmpty ? '${worker.serviceLocation} Cluster' : 'Service Cluster',
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMetricCard({
    required String title,
    required IconData icon,
    required Color iconColor,
    required String mainValue,
    String? subValue,
    String? badgeText,
    Color? badgeColor,
    Color? badgeBg,
    bool showProgress = false,
    required String footer,
  }) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(icon, size: 16, color: iconColor),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      mainValue,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    if (subValue != null) ...[
                      const SizedBox(width: 3),
                      Text(
                        subValue,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (showProgress)
                Container(
                  margin: const EdgeInsets.only(top: 6, bottom: 2),
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 0.75,
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                )
              else if (badgeText != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: badgeBg ?? AppColors.background,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: badgeColor ?? AppColors.primary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Text(
            footer,
            style: const TextStyle(
              fontSize: 10,
              color: AppColors.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildCompletedSchedule(List<JobRequest> completedJobs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      'COMPLETED TODAY'.tr(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 20,
                    height: 20,
                    decoration: const BoxDecoration(
                      color: AppColors.outlineVariant,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      completedJobs.length.toString(),
                      style: const TextStyle(
                        fontSize: 11,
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
              'Full History →'.tr(),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (completedJobs.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.outlineVariant),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Column(
              children: [
                Icon(
                  Icons.assignment_turned_in_outlined,
                  size: 32,
                  color: AppColors.onSurfaceVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 8),
                Text(
                  'No completed jobs yet today'.tr(),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Completed customer bookings will appear here'.tr(),
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          )
        else
          ...completedJobs.map(
            (job) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _buildCompletedRow(
                customerName: job.customerName,
                time: job.time,
                service: '${job.serviceName} • ${job.customerLocation.split(',').first}',
                amount: job.totalAmount.toInt().toString(),
                settlementLabel: job.paymentMethod.trim().toUpperCase() == 'CASH'
                    ? 'Cash Settled • Verified Job'
                    : 'Escrow Payout • Verified Job',
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCompletedRow({
    required String customerName,
    required String time,
    required String service,
    required String amount,
    String settlementLabel = 'Verified Job Settlement',
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: AppColors.tertiaryContainer,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check, color: AppColors.onTertiaryContainer, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        customerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      time,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  service,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.bolt, size: 12, color: AppColors.onTertiaryContainer),
                    const SizedBox(width: 2),
                    Text(
                      settlementLabel,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: AppColors.onTertiaryContainer,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '₹$amount',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.tertiaryContainer,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'Settled',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onTertiaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWelfareBanner() {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.spacingMd),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E5EA)),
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
                        color: const Color(0xFFF8F9FA),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE5E5EA)),
                      ),
                      child: const Icon(
                        Icons.health_and_safety,
                        color: AppColors.primary,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cooperative Safety Net',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                          Text(
                            'Pune District Trade Union Trust',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.tertiaryContainer,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'ACTIVE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: AppColors.onTertiaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Insurance cover up to ₹50,000 active for today\'s shifts covering workplace injury, transit, and tool damages.',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F9FA),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE5E5EA)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Row(
                    children: [
                      Icon(Icons.call, size: 16, color: AppColors.onSurfaceVariant),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Union Helpline: 1800-209-4092',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Call Now',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
