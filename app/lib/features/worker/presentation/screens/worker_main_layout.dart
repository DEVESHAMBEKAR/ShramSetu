import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/config/dependency_injection.dart';
import 'worker_dashboard_screen.dart';
import 'worker_job_requests_screen.dart';
import 'worker_earnings_screen.dart';
import 'worker_profile_settings_screen.dart';
import 'worker_under_verification_screen.dart';
import '../widgets/worker_active_order_overlay_widget.dart';
import '../widgets/worker_bank_update_dialog.dart';
import '../../data/models/worker_models.dart';
import '../../../../core/localization/locale_controller.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/models/communication_models.dart';
import '../../../../core/services/in_app_voice_call_service.dart';
import '../../../../core/services/lifecycle_notification_service.dart';
import '../../../../core/services/live_location_tracking_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../core/services/worker_active_order_overlay_service.dart';
import '../../../../shared/widgets/responsive_web_shell.dart';
import '../../../../shared/widgets/state_views.dart';

class WorkerMainLayout extends StatefulWidget {
  const WorkerMainLayout({super.key});

  @override
  State<WorkerMainLayout> createState() => _WorkerMainLayoutState();
}

class _WorkerMainLayoutState extends State<WorkerMainLayout> {
  int _currentIndex = 0;
  WorkerProfile? _profile;
  bool _isLoadingProfile = true;
  bool _bankPopupShownThisSession = false;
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
    InAppVoiceCallService.instance.stopListeningForIncomingCalls();
    WorkerActiveOrderOverlayService.instance.stopMonitoring();
    LiveLocationTrackingService.instance.stopWorkerTracking();
    super.dispose();
  }

  Future<void> _openBankPopup(WorkerProfile profile) async {
    if (!mounted) return;
    final saved = await showWorkerBankUpdatePopup(
      context,
      worker: profile,
      onSaved: _loadWorkerInfo,
    );
    if (saved && mounted) {
      await _loadWorkerInfo();
    }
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
        LifecycleNotificationService.instance
            .startRealtimePhoneNotificationListener(profile.id);
        InAppVoiceCallService.instance.startListeningForIncomingCalls(
          identityIds: [userId, profile.id],
          currentUserRole: CommunicationRole.worker,
        );
        if (profile.verificationStatus == VerificationStatus.approved) {
          WorkerActiveOrderOverlayService.instance.startMonitoring(profile.id);
        }
        if (profile.requiresBankVerificationForWork && !_bankPopupShownThisSession) {
          _bankPopupShownThisSession = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => _openBankPopup(profile));
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingProfile = false);
      }
    }
  }

  final List<Widget> _baseScreens = [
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

    final needsBankSetup = _profile?.requiresBankVerificationForWork == true;
    final screens = <Widget>[
      ..._baseScreens,
      if (needsBankSetup && _profile != null)
        WorkerBankSetupTab(
          worker: _profile!,
          onUpdated: _loadWorkerInfo,
          onOpenPopup: () => _openBankPopup(_profile!),
        ),
    ];
    final effectiveIndex = _currentIndex.clamp(0, screens.length - 1);

    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 800;

            if (isWide) {
              return Scaffold(
                backgroundColor: AppColors.background,
                body: Row(
                  children: [
                    _buildDesktopSidebar(needsBankSetup: needsBankSetup),
                    Expanded(
                      child: Column(
                        children: [
                          WebPortalTopBar(
                            portalLabel: 'ARTISAN PARTNER PORTAL',
                            statusText: _profile?.guildName.isNotEmpty == true
                                ? _profile!.guildName
                                : 'Verified Cooperative Partner',
                            statusIcon: Icons.verified_outlined,
                            userName: _workerName,
                            onProfileTap: () => setState(() => _currentIndex = 3),
                          ),
                          Expanded(
                            child: WebResponsiveContentFrame(
                              child: screens[effectiveIndex],
                            ),
                          ),
                          const WorkerActiveOrderOverlayWidget(),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            return Scaffold(
              backgroundColor: AppColors.background,
              body: Column(
                children: [
                  Expanded(child: screens[effectiveIndex]),
                  const WorkerActiveOrderOverlayWidget(),
                ],
              ),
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
                        if (needsBankSetup)
                          _buildNavItem(
                            4,
                            Icons.account_balance_outlined,
                            Icons.account_balance,
                            'Bank',
                            isAlert: true,
                          ),
                      ],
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

  Widget _buildDesktopSidebar({bool needsBankSetup = false}) {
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
          if (needsBankSetup)
            _buildDesktopNavItem(
              4,
              Icons.account_balance_outlined,
              Icons.account_balance,
              'Bank Setup (Required)',
              isAlert: true,
            ),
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
                  final confirmed = await showAppConfirmationDialog(
                    context,
                    title: 'Sign Out',
                    message: 'Sign out of your ShramSetu Artisan Partner portal?',
                    confirmLabel: 'Sign Out',
                    isDestructive: true,
                    icon: Icons.logout_rounded,
                  );
                  if (!confirmed) return;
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

  Widget _buildDesktopNavItem(
    int index,
    IconData inactiveIcon,
    IconData activeIcon,
    String label, {
    bool isAlert = false,
  }) {
    final isSelected = _currentIndex == index;
    final activeTint = isAlert ? const Color(0xFFE65100) : AppColors.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        color: Colors.transparent,
        child: Semantics(
          button: true,
          selected: isSelected,
          label: label,
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            hoverColor: activeTint.withValues(alpha: 0.05),
            tileColor: isSelected
                ? activeTint.withValues(alpha: 0.1)
                : (isAlert ? const Color(0xFFFFF8E1) : Colors.transparent),
            leading: Icon(
              isSelected ? activeIcon : inactiveIcon,
              color: isSelected ? activeTint : (isAlert ? const Color(0xFFE65100) : AppColors.onSurfaceVariant),
            ),
            title: Text(
              label,
              style: TextStyle(
                color: isSelected ? activeTint : (isAlert ? const Color(0xFFBF360C) : AppColors.onSurfaceVariant),
                fontWeight: isSelected || isAlert ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            trailing: isSelected
                ? Container(
                    width: 4,
                    height: 18,
                    decoration: BoxDecoration(
                      color: isAlert ? activeTint : AppColors.secondary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  )
                : null,
            onTap: () => setState(() => _currentIndex = index),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(
    int index,
    IconData inactiveIcon,
    IconData activeIcon,
    String label, {
    bool isAlert = false,
  }) {
    final isSelected = _currentIndex == index;
    final tint = isAlert ? const Color(0xFFE65100) : AppColors.primary;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _currentIndex = index),
        child: Container(
          alignment: Alignment.center,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                decoration: BoxDecoration(
                  color: isSelected ? tint : (isAlert ? const Color(0xFFFFF3E0) : Colors.transparent),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  isSelected ? activeIcon : inactiveIcon,
                  color: isSelected ? Colors.white : (isAlert ? const Color(0xFFE65100) : AppColors.onSurfaceVariant),
                  size: 20,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: isSelected ? tint : (isAlert ? const Color(0xFFE65100) : AppColors.onSurfaceVariant),
                  fontWeight: isSelected || isAlert ? FontWeight.w800 : FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
