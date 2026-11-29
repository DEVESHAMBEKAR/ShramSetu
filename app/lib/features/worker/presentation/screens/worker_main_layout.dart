import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/config/dependency_injection.dart';
import 'worker_dashboard_screen.dart';
import 'worker_job_requests_screen.dart';
import 'worker_earnings_screen.dart';
import 'worker_profile_settings_screen.dart';
import 'worker_under_verification_screen.dart';
import '../../data/models/worker_models.dart';
import '../../../../core/localization/locale_controller.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/services/live_location_tracking_service.dart';
import '../../../../core/services/local_storage_service.dart';

class WorkerMainLayout extends StatefulWidget {
  const WorkerMainLayout({super.key});

  @override
  State<WorkerMainLayout> createState() => _WorkerMainLayoutState();
}

class _WorkerMainLayoutState extends State<WorkerMainLayout> {
  int _currentIndex = 0;
  WorkerProfile? _profile;
  bool _isLoadingProfile = true;
  String _workerName = 'Artisan Partner';
  String _workerPhone = '';
  String? _workerAvatar;

  @override
  void initState() {
    super.initState();
    _loadWorkerInfo();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      DI.notificationService.requestPermissions();
    });
  }

  @override
  void dispose() {
    LiveLocationTrackingService.instance.stopWorkerTracking();
    super.dispose();
  }

  Future<void> _syncPortalLiveTracking(WorkerProfile profile) async {
    if (profile.verificationStatus != VerificationStatus.approved) return;
    try {
      final jobs = await DI.workerRepo.getWorkerBookings();
      final activeTrips = jobs.where(
        (j) =>
            j.status == BookingStatus.onTheWay ||
            j.status == BookingStatus.arrived ||
            j.status == BookingStatus.inProgress,
      );
      if (activeTrips.isNotEmpty) {
        final trip = activeTrips.first;
        await LiveLocationTrackingService.instance.startWorkerTracking(
          workerId: (trip.workerId != null && trip.workerId!.isNotEmpty)
              ? trip.workerId!
              : profile.id,
          bookingId: trip.id,
        );
      }
    } catch (_) {}
  }

  Future<void> _loadWorkerInfo() async {
    try {
      final user = await DI.authRepo.getCurrentUser();
      final userId = user?.id ?? 'mock-worker-id';
      final profile = await DI.workerRepo.getWorkerProfile(userId);
      LocalStorageService.setString('active_worker_id', profile.id);
      LocalStorageService.setString('worker_user_id', profile.id);
      if (profile.phone.isNotEmpty) {
        LocalStorageService.setString('active_session_phone', profile.phone);
      }
      if (mounted) {
        setState(() {
          _profile = profile;
          _workerName = profile.name;
          _workerPhone = profile.phone;
          _workerAvatar = profile.profileImage;
          _isLoadingProfile = false;
        });
        _syncPortalLiveTracking(profile);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingProfile = false);
      }
    }
  }

  final List<Widget> _screens = [
    const WorkerDashboardScreen(),
    const WorkerJobRequestsScreen(),
    const WorkerEarningsScreen(),
    const WorkerProfileSettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    if (_isLoadingProfile) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    // Strict verification barrier:
    // Only approved workers get access to dashboard, bookings, jobs, and earnings.
    // Unverified/pending workers see WorkerUnderVerificationScreen!
    if (_profile?.verificationStatus != VerificationStatus.approved) {
      return WorkerUnderVerificationScreen(
        onVerified: () => _loadWorkerInfo(),
      );
    }

    final isWide = MediaQuery.of(context).size.width >= 800;

    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) {
        if (isWide) {
          return Scaffold(
            backgroundColor: AppColors.background,
            body: Row(
              children: [
                _buildDesktopSidebar(),
                Expanded(child: _screens[_currentIndex]),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: AppColors.background,
          body: _screens[_currentIndex],
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.98),
              border: const Border(
                top: BorderSide(color: AppColors.outlineVariant, width: 1),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SafeArea(
              child: SizedBox(
                height: 60,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildNavItem(0, Icons.home_outlined, Icons.home, 'Home'.tr()),
                    _buildNavItem(1, Icons.assignment_outlined, Icons.assignment, 'Jobs'.tr()),
                    _buildNavItem(2, Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Earnings'.tr()),
                    _buildNavItem(3, Icons.person_outline, Icons.person, 'Profile'.tr()),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDesktopSidebar() {
    return Container(
      width: 260,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: AppColors.outlineVariant, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.handyman, color: AppColors.primary, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ShramSetu',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                      const Text(
                        'Artisan Partner Portal',
                        style: TextStyle(color: AppColors.outline, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.outlineVariant),
          const SizedBox(height: 16),
          _buildDesktopNavItem(0, Icons.home_outlined, Icons.home, 'Dashboard'.tr()),
          _buildDesktopNavItem(1, Icons.assignment_outlined, Icons.assignment, 'Job Requests'.tr()),
          _buildDesktopNavItem(2, Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, 'Earnings & Payouts'.tr()),
          _buildDesktopNavItem(3, Icons.person_outline, Icons.person, 'Profile & Guild'.tr()),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: AppRadius.radiusLg,
                border: Border.all(color: AppColors.outlineVariant),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: AppColors.primaryContainer,
                    backgroundImage: (_workerAvatar != null && _workerAvatar!.isNotEmpty)
                        ? NetworkImage(_workerAvatar!)
                        : null,
                    child: (_workerAvatar == null || _workerAvatar!.isEmpty)
                        ? Text(
                            _workerName.isNotEmpty ? _workerName[0].toUpperCase() : 'W',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary),
                          )
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _workerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primary),
                        ),
                        Text(
                          _workerPhone.isNotEmpty ? _workerPhone : 'Verified Partner',
                          style: const TextStyle(fontSize: 11, color: AppColors.outline),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.outlineVariant),
                ),
                onPressed: () async {
                  await DI.authRepo.logout();
                  if (mounted) Navigator.of(context).pushReplacementNamed('/onboarding');
                },
                icon: const Icon(Icons.logout, size: 18),
                label: const Text('Sign Out'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopNavItem(int index, IconData inactiveIcon, IconData activeIcon, String label) {
    final isSelected = _currentIndex == index;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        tileColor: isSelected ? AppColors.primary.withValues(alpha: 0.08) : Colors.transparent,
        leading: Icon(
          isSelected ? activeIcon : inactiveIcon,
          color: isSelected ? AppColors.primary : AppColors.onSurfaceVariant,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: isSelected ? AppColors.primary : AppColors.onSurfaceVariant,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        onTap: () => setState(() => _currentIndex = index),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData inactiveIcon, IconData activeIcon, String label) {
    final isSelected = _currentIndex == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _currentIndex = index),
      child: Container(
        width: 72,
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                isSelected ? activeIcon : inactiveIcon,
                color: isSelected ? Colors.white : AppColors.onSurfaceVariant,
                size: 20,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: isSelected ? AppColors.primary : AppColors.onSurfaceVariant,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
